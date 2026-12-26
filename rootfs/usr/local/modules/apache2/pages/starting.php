<?php
$module = $_GET["m"] ?? "";
if (!preg_match("/^[0-9a-z_]+$/", $module))
	$module = "";

// Module not set up (its reset never run): Apache2 rewrites all its requests here after checking its permissions, APP_SETUP set
// by that rewrite only. better-auth runs its reset, the page reloads until Apache2 sends the requests to the module
$setup = $module != "" && ($_SERVER["APP_SETUP"] ?? $_SERVER["REDIRECT_APP_SETUP"] ?? "") === $module;

// Module whose files are served by Apache2 itself, its image not mounted yet: no proxy to answer 503, a rewrite as for the setup
$wake = $module != "" && ($_SERVER["APP_WAKE"] ?? $_SERVER["REDIRECT_APP_WAKE"] ?? "") === $module;

// separateSquashfs module whose image is not on this disk (as with maxi-arm64-<version>.img): this page downloads it through
// better-auth (/_app_/auth/img), then reloads. On the disk but not mounted: mounted by the wake or the reset. No image file but
// a folder with its files: gVisor _os_ of a server
function imgMissing($modulesDefault, $modulesMeta, $m) {
	if (($modulesDefault[$m]["separateSquashfs"] ?? false) !== true || is_file("/disk/fs/img/" . $m . "-" . ($modulesMeta[$m]["version"] ?? "") . ".img"))
		return false;
	return count(@scandir("/usr/local/modules/" . $m) ?: []) <= 2;
}

// Its dependencies and theirs, each once (as suspendClosure of better-auth)
function closure($modulesDefault, $m, &$out) {
	foreach ($modulesDefault[$m]["dependencies"] ?? [] as $dep)
		if (is_string($dep) && isset($modulesDefault[$dep]) && !in_array($dep, $out)) {
			$out[] = $dep;
			closure($modulesDefault, $dep, $out);
		}
}

// The image to download: of the module to wake, of the module to set up or of one of its dependencies (reset.sh refuses without them)
$download = "";
if ($module != "") {
	$modulesDefault = json_decode(@file_get_contents("/usr/local/modules/_core_/web/assets/modulesdefault.json"), true);
	$modulesMeta = json_decode(@file_get_contents("/usr/local/modules/_core_/web/assets/modulesmeta.json"), true);
	$list = [$module];
	if ($setup)
		closure($modulesDefault, $module, $list);
	foreach ($list as $m)
		if (imgMissing($modulesDefault, $modulesMeta, $m)) {
			$download = $m;
			break;
		}
}

// Setup failed twice (setupAttempts): not tried again. During the first-time setup of all the modules: set up by it
$failed = false;
$busy = false;
if ($setup) {
	$modules = json_decode(@file_get_contents("/disk/admin/modules/_config_/_modules_.json"), true);
	$failed = ($modules[$module]["setupAttempts"] ?? 0) >= 2;
	$core = json_decode(@file_get_contents("/disk/admin/modules/_config_/_core_.json"), true);
	$busy = str_starts_with($core["info"]["setup"] ?? "", "progress");
}

// Only the internal redirect of Apache2 sets REDIRECT_STATUS, and its rewrites $wake and $setup, all behind the permissions of the module
// The token of the wake (or of the setup) lets the EventSource of this page start and follow the download
$token = "";
if ($module != "" && (($_SERVER["REDIRECT_STATUS"] ?? "") == "503" || $wake || ($setup && !$failed && !$busy))) {
	$message = ["a" => $setup ? "setup-module" : "wake", "module" => $module];
	if ($download != "") {
		$token = bin2hex(random_bytes(16));
		$message["t"] = $token;
		if ($setup)
			$message["img"] = $download;
	}
	exec("echo " . escapeshellarg(json_encode($message)) . " | timeout 3 websocat -1 ws://localhost:8094 > /dev/null 2>&1");
}
http_response_code(503);
header("Retry-After: " . ($setup ? "5" : "3"));
header("Cache-Control: no-store");
?>
<html>
<head>
<?php if ($token == "" && !$failed) { ?>
<meta http-equiv="refresh" content="<?=$setup ? "5" : "3";?>">
<?php } ?>
</head>
<body style="background-color:#090e1e; color:white">
<div style="font-weight:bold; padding:10px;">m<span style="color:#e60013">A</span>x<span style="color:#e60013">I</span>.<span style="color:#e60013">Cloud</span></div>
<?php if ($failed) { ?>
<p>The setup of the app <?=htmlspecialchars($module);?> failed. Contact the administrator.</p>
<?php } else if ($download != "") { ?>
<p>The disk of the app <?=htmlspecialchars($download);?> is not present. Downloading now. Please wait...</p>
<progress id="progress" value="0" max="100" style="width:300px"></progress> <span id="percent">0%</span>
<p id="error"></p>
<button id="retry" style="display:none" onclick="location.reload();">Retry</button>
<?php if ($token != "") { ?>
<script>
// Closing this page stops the download 10 s later, reopening it resumes the download
const source = new EventSource("/_app_/auth/img?t=<?=$token;?>");
source.addEventListener("progress", (e) => {
	const d = JSON.parse(e.data);
	const p = d.size > 0 ? Math.min(100, Math.floor(d.done * 100 / d.size)) : 0;
	document.getElementById("progress").value = p;
	document.getElementById("percent").textContent = p + "%" + (d.size > 0 ? " (" + Math.floor(d.done / 1048576) + " / " + Math.floor(d.size / 1048576) + " MB)" : "");
});
// Image mounted: the reload wakes (or sets up) the module
source.addEventListener("done", () => {
	source.close();
	location.reload();
});
source.addEventListener("fail", (e) => {
	source.close();
	document.getElementById("error").textContent = JSON.parse(e.data).message;
	document.getElementById("retry").style.display = "";
});
// Refused (token expired, better-auth restarted): a reload gets a new token. A network loss reconnects by itself
source.onerror = () => {
	if (source.readyState === EventSource.CLOSED)
		setTimeout(() => location.reload(), 3000);
};
</script>
<?php } ?>
<?php } else if ($busy) { ?>
<p>The first-time setup of all the apps is in progress. The app <?=htmlspecialchars($module);?> opens once it is set up. This page reloads automatically. Please wait...</p>
<?php } else if ($setup) { ?>
<p>The app <?=htmlspecialchars($module);?> is being set up for its first use. This page reloads automatically and opens the app once it is ready. Please wait...</p>
<?php } else { ?>
The app <?=htmlspecialchars($module);?> is starting. This page reloads automatically. Please wait...
<?php } ?>
</body>
</html>
