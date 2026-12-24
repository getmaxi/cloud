<?php
global $provider;

foreach ([ "aiBackend-device.inc", "aiBackend-server.inc" ] as $inc)
	if (file_exists(__DIR__ . "/" . $inc))
		include __DIR__ . "/" . $inc;
include __DIR__ . "/aiEngine.inc";

while (ob_get_level())
	ob_end_clean();
ini_set("output_buffering", "off");
ini_set("zlib.output_compression", false);

$CHATTYPES = [ "_chat_", "_codechat_", "_mcp_" ];

function proxyTypes() {
	global $CHATTYPES, $provider;
	$types = [];
	foreach (array_merge($CHATTYPES, [ "_codecompletion_", "_codeembedding_" ]) as $type)
		if (aiModel($provider, $type) !== "")
			$types[] = $type;
	return $types;
}

// Fill in the middle and embeddings: request forwarded to the OpenAI-compatible API of CURRENT, answer returned as it is
function proxyRaw($endpoint, $body) {
	global $provider;
	$key = aiKeys()[$provider] ?? "";
	$url = apiUrl($provider);
	if ($key === "" || $url === "")
		return [ 503, json_encode([ "error" => [ "message" => "Endpoint not available on mAxI.cloud", "type" => "api_error" ] ]) ];
	$curl = curl_init($url . $endpoint);
	curl_setopt_array($curl, [
		CURLOPT_POST => true,
		CURLOPT_HTTPHEADER => [ "Authorization: Bearer " . $key, "Content-Type: application/json", "Accept: application/json" ],
		CURLOPT_POSTFIELDS => json_encode($body, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES),
		CURLOPT_RETURNTRANSFER => true,
		CURLOPT_ENCODING => "",
		CURLOPT_CONNECTTIMEOUT => 10,
		CURLOPT_TIMEOUT => 90
	]);
	$answer = curl_exec($curl);
	if ($answer === false)
		return [ 502, json_encode([ "error" => [ "message" => "mAxI.cloud AI provider failed", "type" => "api_error" ] ]) ];
	return [ curl_getinfo($curl, CURLINFO_HTTP_CODE), $answer ];
}

$headers = array_change_key_case(getallheaders(), CASE_LOWER);
$bearer = trim(preg_replace("/^bearer /i", "", $headers["authorization"] ?? ""));
preparation($bearer);

// Server: path after aiRouting.php (PATH_INFO), device: all /v1/* aliased to this file (REQUEST_URI)
$path = $_SERVER["PATH_INFO"] ?? "";
if ($path == "")
	$path = parse_url($_SERVER["REQUEST_URI"] ?? "", PHP_URL_PATH) ?? "";
if ($_SERVER["REQUEST_METHOD"] == "GET" && $path == "/v1/usage")
	usage();
if ($_SERVER["REQUEST_METHOD"] == "GET" && $path == "/v1/models")
	reply(200, [ "object" => "list", "data" => array_map(fn($id) => [ "id" => $id, "object" => "model", "created" => 0, "owned_by" => "maxi" ], proxyTypes()) ]);
if ($_SERVER["REQUEST_METHOD"] != "POST" || !in_array($path, [ "/v1/chat/completions", "/v1/fim/completions", "/v1/embeddings" ]))
	error(404, "invalid_request_error", "Unknown endpoint " . $path);

mylog(file_get_contents("php://input"));
$body = json_decode(file_get_contents("php://input"), true);
if (!is_array($body))
	error(400, "invalid_request_error", "Invalid JSON request");
$modelType = $body["model"] ?? aiModelTypeFromUrl($path);
$isChat = $path == "/v1/chat/completions";
// Device: maxi for what the routed provider doesn't serve (e.g. code completion of tabby routed to claude)
if (is_string($modelType) && aiModel($provider, $modelType) === "" && (aiKeys()["maxi"] ?? "") != "")
	$provider = "maxi";

if (!is_string($modelType) || !in_array($modelType, proxyTypes(), true) || $isChat !== in_array($modelType, $CHATTYPES, true))
	error(400, "invalid_request_error", "Unknown model " . (is_string($modelType) ? $modelType : "") . ", available: " . implode(" ", proxyTypes()));
set_time_limit(0);

// Fill in the middle and embeddings: the answer of the provider as it is
if (!$isChat) {
	$body["model"] = aiModel($provider, $modelType);
	[ $status, $answer ] = proxyRaw(substr($path, 3), $body);
	$usage = json_decode($answer, true)["usage"] ?? [];
	account($modelType, $path, $status, (int)($usage["prompt_tokens"] ?? 0), (int)($usage["completion_tokens"] ?? 0), $status == 200 ? "" : substr($answer, 0, 500));
	http_response_code($status);
	header("Content-Type: application/json");
	echo $answer;
	exit;
}

// Chat completion: the conversation is given to ai.inc as one JSON prompt
$messages = $body["messages"] ?? null;
if (!is_array($messages) || count($messages) < 1)
	error(400, "invalid_request_error", "Invalid messages");
$conversation = [];
foreach ($messages as $message)
	if (is_array($message) && is_string($message["role"] ?? null))
		$conversation[] = [ "role" => $message["role"], "content" => $message["content"] ?? "" ];
$prompt = json_encode([ "messages" => $conversation ], JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES);
// OpenAI structured output: response_format json_schema becomes the schema of ai.inc
$schema = null;
if (($body["response_format"]["type"] ?? "") === "json_schema" && is_array($body["response_format"]["json_schema"]["schema"] ?? null))
	$schema = $body["response_format"]["json_schema"]["schema"];

// Streamed as OpenAI chunks when asked
$stream = ($body["stream"] ?? false) === true;
$id = "chatcmpl-" . bin2hex(random_bytes(12));
$started = false;
$send = function ($delta, $finish, $usage) use ($id, $modelType, &$started) {
	if (!$started) {
		header("Content-Type: text/event-stream");
		header("Cache-Control: no-store, no-transform");
		header("X-Accel-Buffering: no");
		$started = true;
	}
	$chunk = [ "id" => $id, "object" => "chat.completion.chunk", "created" => time(), "model" => $modelType, "choices" => [ [ "index" => 0, "delta" => $delta === null ? new stdClass() : [ "content" => $delta ], "finish_reason" => $finish ] ] ];
	if ($usage !== null)
		$chunk["usage"] = $usage;
	echo "data: " . json_encode($chunk, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES) . "\n\n";
	flush();
};
// Events of ai.inc to chunks; a chunk cannot take text back, so a reset only sends what extends the text already sent
$sent = "";
$onEvent = function ($event) use ($send, &$sent) {
	$text = $event["text"] ?? "";
	if (($event["type"] ?? "") === "reset") {
		if (strncmp($text, $sent, strlen($sent)) !== 0) {
			error_log("aiproxy: reset ignored, text already streamed");
			return;
		}
		$text = substr($text, strlen($sent));
	}
	if (!is_string($text) || $text === "")
		return;
	$sent .= $text;
	$send($text, null, null);
};
try {
	// With a callable, ai() outputs nothing itself and throws on failure
	$answer = ai($provider, $prompt, $modelType, $schema, $stream ? $onEvent : false);
} catch (Throwable $e) {
	$status = $e->getCode() >= 400 && $e->getCode() < 600 ? $e->getCode() : 502;
	account($modelType, $path, $status, 0, 0, $e->getMessage());
	if (!$started)
		error($status, $status == 429 ? "rate_limit_error" : "api_error", "mAxI.cloud AI provider failed (HTTP " . $status . ")");
	echo "data: " . json_encode([ "error" => [ "message" => "mAxI.cloud AI provider failed", "type" => "api_error" ] ]) . "\n\n";
	exit;
}
account($modelType, $path, 200, 0, 0, "");
$usage = [ "prompt_tokens" => 0, "completion_tokens" => 0, "total_tokens" => 0 ];
if (!$stream)
	reply(200, [ "id" => $id, "object" => "chat.completion", "created" => time(), "model" => $modelType, "choices" => [ [ "index" => 0, "message" => [ "role" => "assistant", "content" => $answer ], "finish_reason" => "stop" ] ], "usage" => $usage ]);
// Text never streamed (e.g. a reset that could not be applied) is sent before the end
if ($sent === "" && $answer !== "")
	$send($answer, null, null);
$send(null, "stop", $usage);
echo "data: [DONE]\n\n";
flush();
?>
