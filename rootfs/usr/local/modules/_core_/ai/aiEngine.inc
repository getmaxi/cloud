<?php
/*
################################
Common
################################
*/
// JSON answer, then exit
function reply($code, $data) {
	http_response_code($code);
	header("Content-Type: application/json");
	echo json_encode($data, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES) . "\n";
	exit;
}

// OpenAI-style error answer, then exit
function error($code, $type, $message) {
	reply($code, ["error" => ["message" => $message, "type" => $type]]);
}

// Model type of an OpenAI endpoint, used when a request names none
function aiModelTypeFromUrl($path) {
	return [
		"/v1/chat/completions" => "_chat_",
		"/v1/fim/completions" => "_codecompletion_",
		"/v1/embeddings" => "_codeembedding_"
	][$path] ?? "";
}

function headers($stream) {
	if (PHP_SAPI === "cli")
		return;
	header("Content-Type: " . ($stream ? "application/x-ndjson" : "application/json") . "; charset=utf-8");
	header("Cache-Control: no-store, no-transform");
	header("Vary: Origin");
	header("Access-Control-Allow-Headers: Authorization, Content-Type");
	header("Access-Control-Allow-Methods: POST, OPTIONS");
	if ($stream) {
		ini_set("zlib.output_compression", "0");
		while (ob_get_level() > 0)
			ob_end_flush();
	}
}

function rpc($pipe, $message) {
	$data = json_encode($message, JSON_UNESCAPED_SLASHES | JSON_INVALID_UTF8_SUBSTITUTE) . "\n";
	while ($data !== "") {
		$n = fwrite($pipe, $data);
		if ($n === false || $n === 0)
			throw new RuntimeException("Codex RPC write failed");
		$data = substr($data, $n);
	}
	fflush($pipe);
}

function emit($event) {
	echo json_encode($event, JSON_UNESCAPED_SLASHES | JSON_INVALID_UTF8_SUBSTITUTE) . "\n";
	flush();
}

function aiModel($backend, $modelType) {
	return [
		"anthropic" => [
			"_chat_" => "claude-opus-5-5",
			"_codechat_" => "claude-opus-5-5",
			"_codecompletion_" => "",
			"_codeembedding_" => "",
			"_mcp_" => "claude-opus-5-5"
		],
		"claude" => [
			"_chat_" => "claude-opus-5-5",
			"_codechat_" => "claude-opus-5-5",
			"_codecompletion_" => "",
			"_codeembedding_" => "",
			"_mcp_" => "claude-opus-5-5"
		],
		"codex" => [
			"_chat_" => "gpt-6-luna",
			"_codechat_" => "gpt-6-luna",
			"_codecompletion_" => "",
			"_codeembedding_" => "text-embedding-3-small",
			"_mcp_" => "gpt-6-luna"
		],
		"deepseek" => [
			"_chat_" => "deepseek-chat",
			"_codechat_" => "deepseek-chat",
			"_codecompletion_" => "",
			"_codeembedding_" => "",
			"_mcp_" => "deepseek-chat"
		],
		"gemini" => [
			"_chat_" => "gemini-2.5-pro",
			"_codechat_" => "gemini-2.5-pro",
			"_codecompletion_" => "",
			"_codeembedding_" => "gemini-embedding-001",
			"_mcp_" => "gemini-2.5-pro"
		],
		"maxi" => [
			"_chat_" => "_chat_",
			"_codechat_" => "_codechat_",
			"_codecompletion_" => "_codecompletion_",
			"_codeembedding_" => "_codeembedding_",
			"_mcp_" => "_mcp_"
		],
		"maxi" => [
			"_chat_" => "_chat_",
			"_codechat_" => "_codechat_",
			"_codecompletion_" => "_codecompletion_",
			"_codeembedding_" => "_codeembedding_",
			"_mcp_" => "_mcp_"
		],
		"mistral" => [
			"_chat_" => "mistral-medium-latest",
			"_codechat_" => "codestral-latest",
			"_codecompletion_" => "codestral-latest",
			"_codeembedding_" => "codestral-embed",
			"_mcp_" => "mistral-large-latest"
		],
		"openai" => [
			"_chat_" => "gpt-6-luna",
			"_codechat_" => "gpt-6-luna",
			"_codecompletion_" => "",
			"_codeembedding_" => "text-embedding-3-small",
			"_mcp_" => "gpt-6-luna"
		],
		"xai" => [
			"_chat_" => "grok-4",
			"_codechat_" => "grok-code-fast-1",
			"_codecompletion_" => "",
			"_codeembedding_" => "",
			"_mcp_" => "grok-4"
		]
	][$backend][$modelType] ?? "";
}

// Shared by every public provider so results and errors have the exact same format.
// $run($onEvent) returns the final text; returns that text (a JSON string when a schema is given).
// $stream:
// - false: returns the text; throws on failure.
// - true: also emits NDJSON events (started, delta, reset, done, error) while generating; on failure emits error and returns "".
// - a callable: receives the delta/reset events of the backend, nothing is output (e.g. aiRouting.php); throws on failure.
function respond($name, $run, $stream) {
	$callback = is_callable($stream);
	if (!$callback)
		headers($stream);
	try {
		if ($stream === true)
			emit(["type" => "started"]);
		$answer = $run($callback ? $stream : ($stream ? "emit" : null));
		if ($stream === true)
			emit(["type" => "done", "text" => $answer]);
		return $answer;
	} catch (Throwable $e) {
		error_log($name . " error: " . $e->getMessage());
		if ($stream !== true)
			throw $e;
		if (!connection_aborted())
			emit(["type" => "error", "message" => "AI generation failed"]);
	}
	return "";
}

/*
################################
Prompt
################################
*/
// $prompt of the backends: a text, or the messages of an OpenAI chat request ([["role" => ..., "content" => ...], ...]).
// Returns [system texts, messages user/assistant with text content and "images" (data: or https: urls) when there are some]
function promptMessages($prompt) {
	if (!is_array($prompt))
		return [[], [["role" => "user", "content" => (string)$prompt]]];
	$system = [];
	$messages = [];
	foreach ($prompt as $message) {
		$content = $message["content"] ?? "";
		// Content parts: the texts together, the pictures apart
		$images = [];
		if (is_array($content)) {
			foreach ($content as $part) {
				$url = is_array($part) && ($part["type"] ?? "") === "image_url" ? ($part["image_url"]["url"] ?? $part["image_url"] ?? "") : "";
				if (is_string($url) && $url !== "")
					$images[] = $url;
			}
			$content = implode("\n", array_filter(array_map(fn($part) => is_array($part) ? (string)($part["text"] ?? "") : (string)$part, $content), "strlen"));
		}
		$role = $message["role"] ?? "user";
		if ($role == "system" || $role == "developer")
			$system[] = (string)$content;
		else
			$messages[] = ["role" => $role == "assistant" ? "assistant" : "user", "content" => (string)$content] + ($images ? ["images" => $images] : []);
	}
	if (!$messages)
		$messages[] = ["role" => "user", "content" => ""];
	return [$system, $messages];
}

// Prompt of the CLIs (one text): a single user message as it is, a conversation as a transcript
function promptText($messages) {
	if (count($messages) == 1 && $messages[0]["role"] == "user")
		return $messages[0]["content"];
	return implode("\n\n", array_map(fn($message) => ($message["role"] == "assistant" ? "Assistant: " : "User: ") . $message["content"], $messages));
}

// Content of a message in the format of the API of $backend: its text, or a list of parts when it has pictures
function promptContent($text, $images, $backend) {
	if (!$images)
		return $text;
	$parts = [];
	foreach ($images as $url) {
		if ($backend === "openai")
			$parts[] = ["type" => "input_image", "image_url" => $url];
		else if ($backend !== "anthropic")
			$parts[] = ["type" => "image_url", "image_url" => ["url" => $url]];
		else if (preg_match("#^data:(image/[a-z+.-]+);base64,#", $url, $match))
			$parts[] = ["type" => "image", "source" => ["type" => "base64", "media_type" => $match[1], "data" => substr($url, strlen($match[0]))]];
		else
			$parts[] = ["type" => "image", "source" => ["type" => "url", "url" => $url]];
	}
	if ($text !== "")
		$parts[] = ["type" => $backend === "openai" ? "input_text" : "text", "text" => $text];
	return $parts;
}

// Pictures of a conversation, for the CLIs
function promptImages($messages) {
	return array_merge(...array_map(fn($message) => $message["images"] ?? [], $messages));
}

/*
################################
Sandbox of the CLIs
################################
*/
// claude and codex run in bubblewrap: the system read-only, CWD the only folder seen and writable. Nothing else of the
// disk is visible: keys (ai-maxi.inc, _config_), databases, sites, the folders of the other clouds on the server
function sandbox($command) {
	if (!is_executable("/usr/bin/bwrap"))
		throw new RuntimeException("bubblewrap missing (apt-get install bubblewrap)");
	$sandbox = ["/usr/bin/bwrap", "--die-with-parent", "--new-session", "--unshare-all", "--share-net", "--ro-bind", "/usr", "/usr"];
	// Merged /usr: /bin, /lib... are links to usr/
	foreach (["/bin", "/sbin", "/lib", "/lib64"] as $dir)
		if (is_link($dir))
			array_push($sandbox, "--symlink", readlink($dir), $dir);
		else if (is_dir($dir))
			array_push($sandbox, "--ro-bind", $dir, $dir);
	// From /etc only what DNS, TLS, users and the dynamic linker need
	foreach (["resolv.conf", "hosts", "host.conf", "nsswitch.conf", "gai.conf", "ssl", "ca-certificates", "ca-certificates.conf", "passwd", "group", "localtime", "alternatives", "ld.so.cache", "ld.so.conf", "ld.so.conf.d"] as $file)
		array_push($sandbox, "--ro-bind-try", "/etc/" . $file, "/etc/" . $file);
	array_push($sandbox, "--proc", "/proc", "--dev", "/dev", "--tmpfs", "/tmp", "--bind", CWD, CWD, "--chdir", CWD, "--setenv", "HOME", CWD, "--");
	return array_merge($sandbox, $command);
}

/*
################################
Claude backend
################################
*/
// $schema: optional output JSON schema (null = free text).
// $onEvent: optional callback receiving ["type" => "delta"|"reset", "text" => ...].
function claudeRun($prompt, $modelType, $schema = null, $onEvent = null) {
	set_time_limit(0);
	$env = getenv();
	$env["CLAUDE_CONFIG_DIR"] = CWD . "/claude";
	if (!is_dir($env["CLAUDE_CONFIG_DIR"]))
		mkdir($env["CLAUDE_CONFIG_DIR"], 0755, true);
	$env["DISABLE_AUTOUPDATER"] = "1";
	$env["CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC"] = "1";
	unset($env["ANTHROPIC_API_KEY"], $env["ANTHROPIC_AUTH_TOKEN"]);
	$env["CLAUDE_CODE_OAUTH_TOKEN"] = aiKeys()["claude"];
	$process = null;
	$pipes = [];
	$answer = "";
	$buffer = "";
	$stderr = "";
	$result = null;
	$start = microtime(true);
	try {
		// No tools, no MCP, no settings/skills, no session files.
		// Same model and effort as the anthropic backend, so the two can be compared directly.
		$command = ["/usr/bin/claude", "-p", "--output-format", "stream-json", "--verbose", "--include-partial-messages", "--model", aiModel("anthropic", $modelType), "--effort", "medium", "--tools", "", "--strict-mcp-config", "--setting-sources", "", "--disable-slash-commands", "--no-session-persistence"];
		// With a schema the answer arrives as StructuredOutput tool input (input_json_delta), else as text_delta
		if ($schema !== null)
			array_push($command, "--json-schema", json_encode($schema, JSON_UNESCAPED_SLASHES));
		// System messages added to the default system prompt (kept: the subscription login expects it)
		[$system, $messages] = promptMessages($prompt);
		if ($system)
			array_push($command, "--append-system-prompt", implode("\n\n", $system));
		// Pictures: only the JSON input takes them
		$data = promptText($messages);
		$images = promptImages($messages);
		if ($images) {
			array_push($command, "--input-format", "stream-json");
			$data = json_encode(["type" => "user", "message" => ["role" => "user", "content" => promptContent($data, $images, "anthropic")]], JSON_UNESCAPED_SLASHES | JSON_INVALID_UTF8_SUBSTITUTE) . "\n";
		}
		$deltaType = $schema !== null ? "input_json_delta" : "text_delta";
		$deltaKey = $schema !== null ? "partial_json" : "text";
		$descriptors = [0 => ["pipe", "r"], 1 => ["pipe", "w"], 2 => ["pipe", "w"]];
		$process = proc_open(sandbox($command), $descriptors, $pipes, CWD, $env);
		if (!is_resource($process))
			throw new RuntimeException("Failed to start Claude");
		// Claude reads the whole prompt before writing anything, so a blocking write cannot deadlock
		while ($data !== "") {
			$n = fwrite($pipes[0], $data);
			if ($n === false || $n === 0)
				throw new RuntimeException("Failed to send prompt to Claude");
			$data = substr($data, $n);
		}
		fclose($pipes[0]);
		stream_set_blocking($pipes[1], false);
		stream_set_blocking($pipes[2], false);
		$got = true;
		while ($result === null) {
			if ($onEvent && connection_aborted())
				throw new RuntimeException("Client disconnected");
			if (microtime(true) - $start > 90)
				throw new RuntimeException("Claude request timed out");
			$read = [];
			if (!feof($pipes[1]))
				$read[] = $pipes[1];
			if (!feof($pipes[2]))
				$read[] = $pipes[2];
			if (!$read)
				throw new RuntimeException("Claude exited early");
			// No stream_select(): an Apache2 child has more than FD_SETSIZE (1024) descriptors open (logs of all the
			// vhosts), select() fails on the pipes numbered above it. Non-blocking reads, a short sleep when nothing came
			if (!$got)
				usleep(20000);
			$got = false;
			foreach ($read as $pipe) {
				$chunk = stream_get_contents($pipe);
				if ($chunk === false)
					throw new RuntimeException("Claude stream read failed");
				if ($chunk === "")
					continue;
				$got = true;
				if ($pipe === $pipes[2]) {
					$stderr = substr($stderr . $chunk, -262144);
					continue;
				}
				$buffer .= $chunk;
				if (strlen($buffer) > 1048576)
					throw new RuntimeException("Claude event too large");
				while (($pos = strpos($buffer, "\n")) !== false) {
					$line = substr($buffer, 0, $pos);
					$buffer = substr($buffer, $pos + 1);
					$event = json_decode($line, true);
					if (!is_array($event))
						continue;
					$type = $event["type"] ?? "";
					if ($type === "stream_event") {
						$delta = $event["event"]["delta"] ?? [];
						if (($event["event"]["type"] ?? "") !== "content_block_delta" || ($delta["type"] ?? "") !== $deltaType)
							continue;
						$delta = $delta[$deltaKey] ?? "";
						if (!is_string($delta))
							continue;
						$answer .= $delta;
						if (strlen($answer) > 1048576)
							throw new RuntimeException("Claude answer too large");
						if ($onEvent && $delta !== "")
							$onEvent(["type" => "delta", "text" => $delta]);
					} else if ($type === "result") {
						if (($event["subtype"] ?? "") !== "success" || ($event["is_error"] ?? true))
							throw new RuntimeException("Claude turn failed: " . ($event["subtype"] ?? ""));
						if ($schema !== null) {
							if (!is_array($event["structured_output"] ?? null))
								throw new RuntimeException("Claude returned no structured output");
							$result = json_encode($event["structured_output"], JSON_UNESCAPED_SLASHES | JSON_INVALID_UTF8_SUBSTITUTE);
							// Streamed JSON is spaced differently; only reset when the content differs (e.g. a retried tool call)
							$same = json_decode($answer, true) === $event["structured_output"];
						} else {
							$result = $event["result"] ?? null;
							if (!is_string($result))
								throw new RuntimeException("Claude returned no text");
							$same = $result === $answer;
						}
						if ($onEvent && !$same) {
							if ($schema === null && strncmp($result, $answer, strlen($answer)) === 0)
								$onEvent(["type" => "delta", "text" => substr($result, strlen($answer))]);
							else
								$onEvent(["type" => "reset", "text" => $result]);
						}
						break;
					}
				}
				if ($result !== null)
					break;
			}
		}
		$result = trim($result);
		if ($result === "")
			throw new RuntimeException("Claude returned an empty answer");
		return $result;
	} catch (Throwable $e) {
		// Attach stderr for the log, keep the original exception as previous
		throw new RuntimeException($e->getMessage() . "; stderr: " . substr($stderr, 0, 3000), 0, $e);
	} finally {
		if (is_resource($process))
			proc_terminate($process);
		foreach ($pipes as $pipe) {
			if (is_resource($pipe))
				fclose($pipe);
		}
		if (is_resource($process))
			proc_close($process);
	}
}

/*
################################
Codex backend
################################
*/
// $schema: optional output JSON schema (null = free text).
// $onEvent: optional callback receiving ["type" => "delta"|"reset", "text" => ...].
function codexRun($prompt, $modelType, $schema = null, $onEvent = null) {
	set_time_limit(0);
	$model = aiModel("codex", $modelType);
	[$system, $messages] = promptMessages($prompt);
	$env = getenv();
	$env["CODEX_HOME"] = CWD . "/codex";
	if (!is_dir($env["CODEX_HOME"])) {
		mkdir($env["CODEX_HOME"], 0700, true);
		// Group: better-auth (admin) removes the login at disconnection, codexForget() of codex.ts
		chmod($env["CODEX_HOME"], 02770);
	}
	// Key "codex": base64 of auth.json of a ChatGPT login (button of the AI page, codex.ts of better-auth). Codex
	// refreshes the tokens and rewrites auth.json, so it is copied again only when the key changes (seed = hash of the key)
	$auth = aiKeys()["codex"] ?? "";
	if ($auth !== "") {
		$seed = hash("sha256", $auth);
		if (@file_get_contents($env["CODEX_HOME"] . "/auth.seed") !== $seed) {
			$json = base64_decode($auth, true);
			if ($json === false || !is_array(json_decode($json, true)))
				throw new RuntimeException("Codex key is not auth.json in base64");
			file_put_contents($env["CODEX_HOME"] . "/auth.json", $json);
			chmod($env["CODEX_HOME"] . "/auth.json", 0600);
			file_put_contents($env["CODEX_HOME"] . "/auth.seed", $seed);
		}
	}
	unset($env["OPENAI_API_KEY"], $env["CODEX_API_KEY"]);
	$process = null;
	$pipes = [];
	$answer = "";
	$buffer = "";
	$stderr = "";
	$phases = [];
	$completed = false;
	$start = microtime(true);
	try {
		// No shell for the model (like --tools "" of claude): in the sandbox it would only see CWD, its own login included.
		// Its read-only sandbox can't start inside bubblewrap anyway (no nested namespace), so a command would fail
		$command = ["/usr/local/bin/codex", "app-server", "--disable", "shell_tool", "--disable", "unified_exec"];
		$descriptors = [0 => ["pipe", "r"], 1 => ["pipe", "w"], 2 => ["pipe", "w"]];
		$process = proc_open(sandbox($command), $descriptors, $pipes, CWD, $env);
		if (!is_resource($process))
			throw new RuntimeException("Failed to start Codex app-server");
		stream_set_blocking($pipes[1], false);
		stream_set_blocking($pipes[2], false);
		$got = true;
		rpc($pipes[0], [
			"id" => 0,
			"method" => "initialize",
			"params" => [
				"clientInfo" => [
					"name" => "helper",
					"title" => "Helper",
					"version" => "1.0"
				]
			]
		]);
		while (!$completed) {
			if ($onEvent && connection_aborted())
				throw new RuntimeException("Client disconnected");
			if (microtime(true) - $start > 90)
				throw new RuntimeException("Codex request timed out");
			$read = [];
			if (!feof($pipes[1]))
				$read[] = $pipes[1];
			if (!feof($pipes[2]))
				$read[] = $pipes[2];
			if (!$read)
				throw new RuntimeException("Codex app-server exited early");
			// No stream_select(): an Apache2 child has more than FD_SETSIZE (1024) descriptors open (logs of all the
			// vhosts), select() fails on the pipes numbered above it. Non-blocking reads, a short sleep when nothing came
			if (!$got)
				usleep(20000);
			$got = false;
			foreach ($read as $pipe) {
				$chunk = stream_get_contents($pipe);
				if ($chunk === false)
					throw new RuntimeException("Codex stream read failed");
				if ($chunk === "")
					continue;
				$got = true;
				if ($pipe === $pipes[2]) {
					$stderr = substr($stderr . $chunk, -262144);
					continue;
				}
				$buffer .= $chunk;
				if (strlen($buffer) > 1048576)
					throw new RuntimeException("Codex event too large");
				while (($pos = strpos($buffer, "\n")) !== false) {
					$line = substr($buffer, 0, $pos);
					$buffer = substr($buffer, $pos + 1);
					$event = json_decode($line, true);
					if (!is_array($event))
						continue;
					if (isset($event["error"]) && isset($event["id"]))
						throw new RuntimeException("Codex RPC error: " . json_encode($event["error"]));
					$id = $event["id"] ?? null;
					$method = $event["method"] ?? "";
					$params = $event["params"] ?? [];
					if ($id === 0) {
						rpc($pipes[0], [
							"method" => "initialized",
							"params" => new stdClass()
						]);
						$thread = [
							"cwd" => CWD,
							"approvalPolicy" => "never",
							"sandbox" => "read-only"
						];
						// Model of the thread; none = the model of config.toml in CODEX_HOME
						if ($model !== "")
							$thread["model"] = $model;
						if ($system)
							$thread["developerInstructions"] = implode("\n\n", $system);
						rpc($pipes[0], [
							"id" => 1,
							"method" => "thread/start",
							"params" => $thread
						]);
					} else if ($id === 1) {
						$threadId = $event["result"]["thread"]["id"] ?? null;
						if (!is_string($threadId) || $threadId === "")
							throw new RuntimeException("Missing Codex thread ID");
						$turn = [
							"threadId" => $threadId,
							"input" => [
								["type" => "text", "text" => promptText($messages)]
							]
						];
						foreach (promptImages($messages) as $url)
							$turn["input"][] = ["type" => "image", "url" => $url];
						if ($schema !== null)
							$turn["outputSchema"] = $schema;
						rpc($pipes[0], [
							"id" => 2,
							"method" => "turn/start",
							"params" => $turn
						]);
					} else if ($method === "item/started") {
						$item = $params["item"] ?? [];
						if (($item["type"] ?? "") === "agentMessage")
							$phases[$item["id"] ?? ""] = $item["phase"] ?? "";
					} else if ($method === "item/agentMessage/delta") {
						if (($phases[$params["itemId"] ?? ""] ?? "") === "commentary")
							continue;
						$delta = $params["delta"] ?? "";
						if (!is_string($delta))
							continue;
						$answer .= $delta;
						if (strlen($answer) > 1048576)
							throw new RuntimeException("Codex answer too large");
						if ($onEvent && $delta !== "")
							$onEvent(["type" => "delta", "text" => $delta]);
					} else if ($method === "item/completed") {
						$item = $params["item"] ?? [];
						if (($item["type"] ?? "") !== "agentMessage")
							continue;
						$phase = $item["phase"] ?? ($phases[$item["id"] ?? ""] ?? "");
						if ($phase === "commentary")
							continue;
						$text = $item["text"] ?? "";
						if (!is_string($text))
							continue;
						if ($text !== $answer) {
							if ($onEvent) {
								if (strncmp($text, $answer, strlen($answer)) === 0)
									$onEvent(["type" => "delta", "text" => substr($text, strlen($answer))]);
								else
									$onEvent(["type" => "reset", "text" => $text]);
							}
							$answer = $text;
						}
						if (strlen($answer) > 1048576)
							throw new RuntimeException("Codex answer too large");
					} else if ($method === "turn/completed") {
						if (($params["turn"]["status"] ?? "") !== "completed")
							throw new RuntimeException("Codex turn failed");
						$completed = true;
						break;
					} else if ($method === "turn/failed") {
						throw new RuntimeException("Codex turn failed");
					}
				}
				if ($completed)
					break;
			}
		}
		$answer = trim($answer);
		if ($answer === "")
			throw new RuntimeException("Codex returned an empty answer");
		return $answer;
	} catch (Throwable $e) {
		// Attach stderr for the log, keep the original exception as previous
		throw new RuntimeException($e->getMessage() . "; stderr: " . substr($stderr, 0, 3000), 0, $e);
	} finally {
		if (is_resource($process))
			proc_terminate($process);
		foreach ($pipes as $pipe) {
			if (is_resource($pipe))
				fclose($pipe);
		}
		if (is_resource($process))
			proc_close($process);
	}
}

/*
################################
api backend
################################
*/
function apiUrl($backend) {
	return [
		"anthropic" => "https://api.anthropic.com/v1",
		"deepseek" => "https://api.deepseek.com/v1",
		"gemini" => "https://generativelanguage.googleapis.com/v1beta/openai",
		"maxi" => "https://maxi.cloud/master/aiRouting.php/v1",
		"mistral" =>"https://api.mistral.ai/v1",
		"openai" => "https://api.openai.com/v1",
		"xai" =>"https://api.x.ai/v1"
	][$backend] ?? "";
}

// $schema: optional output JSON schema (null = free text).
// $onEvent: optional callback receiving ["type" => "delta", "text" => ...]; set = streamed request.
function apiRun($backend, $prompt, $modelType, $schema = null, $onEvent = null) {
	set_time_limit(0);
	$key = aiKeys()[$backend] ?? "";
	$url = apiUrl($backend);
	$model = aiModel($backend, $modelType);
	if ($key === "" || $url === "" || $model === "")
		throw new RuntimeException("Backend " . $backend . " not configured", 503);
	// Messages as given (a text = one user message), system messages apart; default token limit.
	// Effort pinned to one level for every backend (defaults differ per provider); set Codex's in its config.toml
	$stream = $onEvent !== null;
	$maxTokens = null;
	$effort = "medium";
	[$system, $messages] = promptMessages($prompt);
	$messages = array_map(fn($message) => ["role" => $message["role"], "content" => promptContent($message["content"], $message["images"] ?? [], $backend)], $messages);
	if ($backend === "anthropic") {
		$url .= "/messages";
		$headers = ["x-api-key: " . $key, "anthropic-version: 2026-10-21"];
		// Anthropic takes system prompts as a top-level field, not as a message role
		$request = [
			"model" => $model,
			"max_tokens" => (int)($maxTokens ?? 16000),
			"messages" => $messages,
			"stream" => (bool)$stream
		];
		if ($system)
			$request["system"] = implode("\n\n", $system);
		if ($schema !== null)
			$request["output_config"]["format"] = ["type" => "json_schema", "schema" => $schema];
		// Thinking is always on for current models; effort is the only depth control
		$request["output_config"]["effort"] = $effort;
		// On a safety refusal, let the API retry on a fallback model chosen by refusal category
		if (in_array($model, ["claude-fable-5-2", "claude-fable-5-1","claude-opus-5-5", "claude-opus-5", "claude-sonnet-5-5"], true)) {
			$headers[] = "anthropic-beta: server-side-fallback-2026-07-01";
			$request["fallbacks"] = "default";
		}
	} else if ($backend === "openai") {
		$url .= "/responses";
		$headers = ["Authorization: Bearer " . $key];
		$input = [];
		foreach ($system as $text)
			$input[] = ["role" => "system", "content" => $text];
		$request = [
			"model" => $model,
			"input" => array_merge($input, $messages),
			"stream" => (bool)$stream
		];
		if ($maxTokens !== null)
			$request["max_output_tokens"] = (int)$maxTokens;
		if ($schema !== null)
			$request["text"] = ["format" => ["type" => "json_schema", "name" => "answer", "schema" => $schema, "strict" => true]];
		$request["reasoning"] = ["effort" => $effort];
	} else {
		$url .= "/chat/completions";
		$headers = ["Authorization: Bearer " . $key];
		$input = [];
		foreach ($system as $text)
			$input[] = ["role" => "system", "content" => $text];
		$request = [
			"model" => $model,
			"messages" => array_merge($input, $messages),
			"stream" => (bool)$stream
		];
		// Usage in the last chunk of a stream (Mistral sends it anyway and refuses stream_options)
		if ($stream && $backend !== "mistral")
			$request["stream_options"] = ["include_usage" => true];
		if ($maxTokens !== null)
			$request["max_tokens"] = (int)$maxTokens;
		if ($schema !== null)
			$request["response_format"] = ["type" => "json_schema", "json_schema" => ["name" => "answer", "schema" => $schema, "strict" => true]];
	}
	$headers[] = "Content-Type: application/json";
	$headers[] = "Accept: " . ($stream ? "text/event-stream" : "application/json");
	$body = json_encode($request, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES | JSON_THROW_ON_ERROR);

	$text = "";
	$stop = "";
	$input = 0;
	$output = 0;
	// One event of the stream, or the whole answer when not streamed
	$handleEvent = function ($event) use ($backend, $stream, $onEvent, &$text, &$stop, &$input, &$output) {
		$type = $event["type"] ?? "";
		$delta = null;
		if ($backend === "anthropic") {
			// After a mid-stream fallback the next model continues the same text, so deltas simply keep appending
			if ($type === "message_start")
				$input = $event["message"]["usage"]["input_tokens"] ?? 0;
			else if ($type === "content_block_delta" && ($event["delta"]["type"] ?? "") === "text_delta")
				$delta = $event["delta"]["text"] ?? false;
			else if ($type === "message_delta") {
				$stop = $event["delta"]["stop_reason"] ?? $stop;
				$output = $event["usage"]["output_tokens"] ?? $output;
			} else if ($type === "message") {
				foreach ($event["content"] ?? [] as $content)
					if (($content["type"] ?? "") === "text" && is_string($content["text"] ?? null))
						$text .= $content["text"];
				$stop = $event["stop_reason"] ?? "";
				$input = $event["usage"]["input_tokens"] ?? 0;
				$output = $event["usage"]["output_tokens"] ?? 0;
			} else if ($type === "error")
				throw new RuntimeException("Anthropic response failed: " . ($event["error"]["type"] ?? ""), 502);
			$stop = ["end_turn" => "stop", "stop_sequence" => "stop", "max_tokens" => "length"][$stop] ?? $stop;
		} else if ($backend === "openai") {
			if ($type === "response.output_text.delta")
				$delta = $event["delta"] ?? false;
			else if ($type === "response.refusal.delta")
				$stop = "refusal";
			else if (in_array($type, ["error", "response.failed"], true))
				throw new RuntimeException("OpenAI response failed: " . $type, 502);
			$response = in_array($type, ["response.completed", "response.incomplete"], true) ? ($event["response"] ?? []) : ($stream ? null : $event);
			if (is_array($response)) {
				foreach ($response["output"] ?? [] as $item) {
					if (($item["type"] ?? "") !== "message")
						continue;
					foreach ($item["content"] ?? [] as $content) {
						if (($content["type"] ?? "") === "refusal")
							$stop = "refusal";
						else if (!$stream && ($content["type"] ?? "") === "output_text" && is_string($content["text"] ?? null))
							$text .= $content["text"];
					}
				}
				if ($stop !== "refusal")
					$stop = ($response["status"] ?? "") === "completed" ? "stop" : "length";
				$input = $response["usage"]["input_tokens"] ?? 0;
				$output = $response["usage"]["output_tokens"] ?? 0;
			}
		} else {
			$choice = $event["choices"][0] ?? [];
			if ($stream)
				$delta = $choice["delta"]["content"] ?? null;
			else
				$text .= $choice["message"]["content"] ?? "";
			if (($choice["finish_reason"] ?? null) !== null)
				$stop = $choice["finish_reason"] === "content_filter" ? "refusal" : $choice["finish_reason"];
			if (is_array($event["usage"] ?? null)) {
				$input = $event["usage"]["prompt_tokens"] ?? 0;
				$output = $event["usage"]["completion_tokens"] ?? 0;
			}
		}
		if ($delta === null || $delta === "")
			return;
		if (!is_string($delta))
			throw new RuntimeException("Invalid " . $backend . " delta", 502);
		$text .= $delta;
		if (strlen($text) > 1048576)
			throw new RuntimeException($backend . " answer too large", 502);
		if ($onEvent !== null)
			$onEvent(["type" => "delta", "text" => $delta]);
	};

	$buffer = "";
	$eventData = "";
	$errorBody = "";
	$curl = curl_init($url);
	if ($curl === false)
		throw new RuntimeException("Failed to initialize " . $backend . " request", 502);
	curl_setopt_array($curl, [
		CURLOPT_POST => true,
		CURLOPT_HTTPHEADER => $headers,
		CURLOPT_POSTFIELDS => $body,
		CURLOPT_ENCODING => "",
		CURLOPT_CONNECTTIMEOUT => 10,
		CURLOPT_TIMEOUT => 90, // same limit as codexRun()
		CURLOPT_WRITEFUNCTION => function ($curl, $chunk) use ($stream, $backend, &$buffer, &$eventData, &$errorBody, $handleEvent) {
			if ($stream && connection_aborted())
				return 0;
			// Error of the provider kept for the log
			$status = curl_getinfo($curl, CURLINFO_HTTP_CODE);
			if ($status < 200 || $status >= 300) {
				$errorBody = substr($errorBody . $chunk, 0, 2000);
				return strlen($chunk);
			}
			$buffer .= $chunk;
			if (strlen($buffer) + strlen($eventData) > 2097152)
				throw new RuntimeException($backend . " response too large", 502);
			if (!$stream)
				return strlen($chunk);
			// SSE lines and events can span multiple cURL chunks
			while (($pos = strpos($buffer, "\n")) !== false) {
				$line = rtrim(substr($buffer, 0, $pos), "\r");
				$buffer = substr($buffer, $pos + 1);
				if ($line === "") {
					if ($eventData !== "" && $eventData !== "[DONE]")
						$handleEvent(json_decode($eventData, true, 512, JSON_THROW_ON_ERROR));
					$eventData = "";
				} else if (strncmp($line, "data:", 5) === 0) {
					$value = substr($line, 5);
					if (substr($value, 0, 1) === " ")
						$value = substr($value, 1);
					$eventData .= ($eventData === "" ? "" : "\n") . $value;
				}
			}
			return strlen($chunk);
		}
	]);
	$success = curl_exec($curl);
	$status = curl_getinfo($curl, CURLINFO_HTTP_CODE);
	if ($status < 200 || $status >= 300)
		throw new RuntimeException($backend . " returned HTTP " . $status . ": " . $errorBody, $status >= 400 ? $status : 502);
	if ($success === false)
		throw new RuntimeException($backend . " request failed: " . curl_error($curl), 502);
	if ($stream && $eventData !== "" && $eventData !== "[DONE]")
		$handleEvent(json_decode($eventData, true, 512, JSON_THROW_ON_ERROR));
	if (!$stream)
		$handleEvent(json_decode($buffer, true, 512, JSON_THROW_ON_ERROR));
	// Like a failed Codex turn: no partial or refused answer is returned
	if ($stop === "refusal" || $stop === "length")
		throw new RuntimeException($backend . " stopped: " . $stop . " (tokens in " . (int)$input . ", out " . (int)$output . ")", 502);
	$text = trim($text);
	if ($text === "")
		throw new RuntimeException($backend . " returned an empty answer", 502);
	return $text;
}

/*
################################
Anthropic wrapper
################################
*/
function anthropic($prompt, $modelType = "_chat_", $schema = null, $stream = false) {
	return respond("anthropic", fn($onEvent) => apiRun("anthropic", $prompt, $modelType, $schema, $onEvent), $stream);
}

/*
################################
Claude wrapper
################################
*/
function claude($prompt, $modelType = "_chat_", $schema = null, $stream = false) {
	return respond("claude", fn($onEvent) => claudeRun($prompt, $modelType, $schema, $onEvent), $stream);
}

/*
################################
Codex wrapper
################################
*/
function codex($prompt, $modelType = "_chat_", $schema = null, $stream = false) {
	return respond("codex", fn($onEvent) => codexRun($prompt, $modelType, $schema, $onEvent), $stream);
}

/*
################################
OpenAI wrapper
################################
*/
function openai($prompt, $modelType = "_chat_", $schema = null, $stream = false) {
	return respond("openai", fn($onEvent) => apiRun("openai", $prompt, $modelType, $schema, $onEvent), $stream);
}

/*
################################
Provider wrapper
################################
*/
function ai($provider, $prompt, $modelType = "_chat_", $schema = null, $stream = false) {
	if ($provider == "claude")
		return respond("claude", fn($onEvent) => claudeRun($prompt, $modelType, $schema, $onEvent), $stream);
	else if ($provider == "codex")
		return respond("codex", fn($onEvent) => codexRun($prompt, $modelType, $schema, $onEvent), $stream);
	return respond($provider, fn($onEvent) => apiRun($provider, $prompt, $modelType, $schema, $onEvent), $stream);
}

/*
################################
Tests
################################
*/
function tests_($provider, $stream) {
	$question = "Capital of France?";
	$schema = [
		"type" => "object",
		"properties" => ["answer" => ["type" => "string"]],
		"required" => ["answer"],
		"additionalProperties" => false
	];
	// Without NDJSON streaming, failures are exceptions
	try {
		if ($stream == false) {
			printf("Provider: %s\n%s\n", $provider, $question);
			$answer = ai($provider, $question);
			printf("Free text: %s\n", $answer);
			$answer = ai($provider, $question, "_chat_", $schema, false);
			printf("With schema: %s\n", $answer);
			printf("With callback (like in aiRouting.php): ");
			$answer = ai($provider, $question, "_chat_", null, function ($event) {
				printf("[%s]%s", $event["type"], $event["text"]);
			});
			printf("\nWith callback (like in aiRouting.php) returned: %s\n", $answer);
			printf("################################\n");
		} else {
			$answer = ai($provider, $question, "_chat_", $schema, true);
			printf("###\nProvider: %s (stream = true)\n%s\n", $provider, $question);
			printf("With schema in streaming: %s\n", $answer);
			printf("################################\n");
		}
	} catch (Throwable $e) {
		printf("\nError: %s\n################################\n", $e->getMessage());
	}
}

function tests($provider) {
	tests_($provider, false);
	tests_($provider, true);
}

// Self-test: php aiEngine.inc [provider]; not when included by a CLI script (such as helper.json)
if (PHP_SAPI === "cli" && realpath($_SERVER["SCRIPT_FILENAME"]) === realpath(__FILE__)) {
	if (file_exists(dirname($_SERVER["SCRIPT_FILENAME"]) . "/aiBackend-server.inc"))
		include dirname($_SERVER["SCRIPT_FILENAME"]) . "/aiBackend-server.inc";
	else if (file_exists(__DIR__ . "/aiBackend-device.inc"))
		include __DIR__ . "/aiBackend-device.inc";
	if ($argc > 1)
		tests($argv[1]);
	else {
		tests("claude");
		tests("codex");
		//tests("openai");
		if ($provider == "") //Device
			tests("maxi");
	}
}
?>
