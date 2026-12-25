<?php
//Public variables
$provider = "";
// Not /tmp: Apache2 has PrivateTmp, wiped at each restart (Codex login would be lost). Created by aiWrite() of better-auth
const CWD = "/disk/admin/modules/_core_/tmp-ai";

//Private variable
const AISETTINGS = "/disk/admin/modules/_config_/_ai_.json";

//Private function
function aiSettings() {
	$ai = json_decode(@file_get_contents(AISETTINGS) ?: "", true);
	return [
		"keys" => is_array($ai["keys"] ?? null) ? $ai["keys"] : [],
		"routing" => is_array($ai["routing"] ?? null) ? $ai["routing"] : []
	];
}

//Public functions
// Through Apache2 (www-data can't write in /var/log): ErrorLog of the vhost 127.0.0.1:8093, module-_core_-internal.log
function mylog($st) {
	error_log("ai: " . $st);
}

function aiKeys() {
	return aiSettings()["keys"];
}

function preparation($bearer) {
	global $provider;
	if (preg_match("/^([a-z0-9_-]+)\.[A-Za-z0-9]{16,}$/", $bearer, $m)) {
		$aiToken = json_decode(@file_get_contents("/disk/admin/modules/_config_/" . $m[1] . ".json") ?: "", true)["aiToken"] ?? "";
		if (!is_string($aiToken) || !hash_equals($aiToken, $bearer))
			error(401, "authentication_error", "Invalid AI token");
		$module = $m[1];
		$settings = aiSettings();
		$provider = $settings["routing"][$module] ?? "maxi";
		if (!is_string($provider) || $provider == "" || ($provider != "maxi" && ($settings["keys"][$provider] ?? "") == ""))
			$provider = "maxi";
	} else
		error(401, "authentication_error", "Missing or invalid AI token");
}

// Messages used and remaining of the cloud, asked to maxi.cloud
function usage() {
	$curl = curl_init(apiUrl("maxi") . "/usage");
	curl_setopt_array($curl, [
		CURLOPT_HTTPHEADER => [ "Authorization: Bearer " . (aiKeys()["maxi"] ?? "") ],
		CURLOPT_RETURNTRANSFER => true,
		CURLOPT_CONNECTTIMEOUT => 5,
		CURLOPT_TIMEOUT => 10
	]);
	$answer = curl_exec($curl);
	if ($answer === false)
		error(502, "api_error", "mAxI.cloud not reachable");
	http_response_code(curl_getinfo($curl, CURLINFO_HTTP_CODE));
	header("Content-Type: application/json");
	echo $answer;
	exit;
}

function account($modelType, $path, $status, $input, $output, $failure) {}
?>
