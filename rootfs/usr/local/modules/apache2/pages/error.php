<?php
// The only error page of the modules. Apache2 is about to answer an error (ErrorDocument): first checks that it isn't because the
// module sleeps: its image missing or not mounted (403, 404, or 500: its FallbackResource is missing too), its services or container stopped (503). Then wakes it and shows the
// starting page, which opens the module once it is ready. Else the error is the module's own: shown.
// Also included by the pages of some modules (reset/<name>.sh) which found their server stopped, and /_app_/starting.php (setup)
$module = $_GET["m"] ?? "";
if (!preg_match("/^[0-9a-z_]+$/", $module))
	$module = "";
$error = (int) ($_SERVER["REDIRECT_STATUS"] ?? $_GET["e"] ?? 0);

// Module not set up (its reset never run): Apache2 rewrites all its requests here after checking its permissions, APP_SETUP set
// by that rewrite only. better-auth runs its reset, the page waits until Apache2 sends the requests to the module
$setup = $module != "" && ($_SERVER["APP_SETUP"] ?? $_SERVER["REDIRECT_APP_SETUP"] ?? "") === $module;

// APP_GRANTED is set by Apache2 (SetEnv) once a request passed the permissions of the module: nobody else can wake it. REDIRECT_:
// that of the refused request, not of this page. Not for /_app_/, open to everybody
$included = get_included_files()[0] !== __FILE__;
$granted = $module != "" && ($setup || $included || (($_SERVER["REDIRECT_APP_GRANTED"] ?? "") === $module && !str_starts_with($_SERVER["REDIRECT_URL"] ?? "", "/_app_/")));
if ($error == 403 && !$granted) {
	include __DIR__ . "/unauthorized.php";
	exit;
}

$modulesDefault = json_decode(@file_get_contents("/usr/local/modules/_core_/web/assets/modulesdefault.json"), true) ?? [];
$modulesMeta = json_decode(@file_get_contents("/usr/local/modules/_core_/web/assets/modulesmeta.json"), true) ?? [];

function folderEmpty($m) {
	return count(@scandir("/usr/local/modules/" . $m) ?: []) <= 2;
}

// separateSquashfs module whose image is not on this disk (as with maxi-arm64-<version>.img): this page downloads it through
// better-auth (/_app_/auth/img), then reloads. On the disk but not mounted: mounted by the wake or the reset. No image file but
// a folder with its files: gVisor _os_ of a server
function imgMissing($modulesDefault, $modulesMeta, $m) {
	if (($modulesDefault[$m]["separateSquashfs"] ?? false) !== true || is_file("/disk/fs/img/" . $m . "-" . ($modulesMeta[$m]["version"] ?? "") . ".img"))
		return false;
	return folderEmpty($m);
}

// Its dependencies and theirs, each once (as suspendClosure of better-auth)
function closure($modulesDefault, $m, &$out) {
	foreach ($modulesDefault[$m]["dependencies"] ?? [] as $dep)
		if (is_string($dep) && isset($modulesDefault[$dep]) && !in_array($dep, $out)) {
			$out[] = $dep;
			closure($modulesDefault, $dep, $out);
		}
}

// Stopped when idle (as suspendable of better-auth)
function suspendable($el) {
	return !($el["suspendNever"] ?? false) && (isset($el["container"]) || !empty($el["services"]));
}

// All its units (services, or container) active for this many seconds, 0 if one is not. systemd makes this link at each start
function upSeconds($units) {
	$up = PHP_INT_MAX;
	foreach ($units as $unit) {
		$stat = @lstat("/run/systemd/units/invocation:" . $unit . ".service");
		if ($stat === false)
			return 0;
		$up = min($up, time() - $stat["mtime"]);
	}
	return $up;
}

// Does it sleep? Its image not mounted, or no answer from its server. Services active for 5 minutes without an answer: they don't
// start, no use waiting
function asleep($modulesDefault, $list, $module, $error) {
	if ($error != 503)
		return ($modulesDefault[$module]["separateSquashfs"] ?? false) === true && folderEmpty($module);
	foreach ($list as $m) {
		$el = $modulesDefault[$m] ?? [];
		if (suspendable($el) && max(upSeconds(($el["services"] ?? []) ?: ["-"]), isset($el["container"]) ? upSeconds(["fc-" . $m]) : 0) < 300)
			return true;
	}
	return false;
}

$list = [$module];
closure($modulesDefault, $module, $list);
if (!$setup && !($granted && in_array($error, [403, 404, 500, 503]) && asleep($modulesDefault, $list, $module, $error))) {
?>
<html>
<body>
An error has occured in this page (error <?=$error;?>).
</body>
</html>
<?php
	exit;
}

// The image to download: of the module or of one of its dependencies (not woken, reset.sh refuses, without them)
$download = "";
foreach ($list as $m)
	if (imgMissing($modulesDefault, $modulesMeta, $m)) {
		$download = $m;
		break;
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

// The token of the wake (or of the setup) lets the EventSource of this page start and follow the download
$token = "";
if (!$setup || (!$failed && !$busy)) {
	$message = ["a" => $setup ? "setup-module" : "wake", "module" => $module];
	if ($download != "") {
		$token = bin2hex(random_bytes(16));
		$message["t"] = $token;
		$message["img"] = $download;
	}
	exec("echo " . escapeshellarg(json_encode($message)) . " | timeout 3 websocat -1 ws://localhost:8094 > /dev/null 2>&1");
}
$state = $failed ? "failed" : ($download != "" ? "download" : ($busy ? "busy" : ($setup ? "setup" : "wake")));

// What the page asks to know if the module is ready: its home and one path of each of its servers
$probes = ["/"];
$ports = [];
foreach ($modulesDefault[$module]["reverseProxy"] ?? [] as $proxy)
	if (($proxy["type"] ?? "") === "http" && !in_array($proxy["port"], $ports)) {
		$ports[] = $proxy["port"];
		if ($proxy["path"] !== "/")
			$probes[] = $proxy["path"];
	}
http_response_code(503);
header("Retry-After: " . ($setup ? "5" : "3"));
header("Cache-Control: no-store");
header("X-App-State: " . $state);
?>
<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<title>mAxI.Cloud</title>
<?php if ($state != "download" && $state != "failed") { ?>
<noscript><meta http-equiv="refresh" content="<?=$setup ? "5" : "3";?>"></noscript>
<?php } ?>
<style>
* {
	box-sizing: border-box;
	margin: 0;
	padding: 0;
}

body {
	font-family: system-ui, Roboto, sans-serif;
	background-color: #020617;
}

.page-wrapper {
	min-height: 100vh;
	min-height: 100dvh;
	display: flex;
	align-items: center;
	justify-content: center;
	color: #ffffff;
	padding: 1rem;
}

.card {
	width: 100%;
	max-width: 28rem;
	background-color: #14243c;
	border-radius: 1rem;
	border: 1px solid rgba(255, 255, 255, 0.25);
	padding: 1.25rem;
	display: flex;
	flex-direction: column;
	align-items: center;
	gap: 0.75rem;
	text-align: center;
}

.logo {
	margin-bottom: 1.25rem;
	display: flex;
	font-size: 2.25rem;
	line-height: 2.5rem;
	font-weight: 800;
}

.text-accent {
	color: #dc2626;
}

.font-mono {
	font-family: monospace;
}

.cog {
	width: 3rem;
	height: 3rem;
	fill: currentColor;
	animation: spin 2s linear infinite;
}

@keyframes spin {
	to {
		transform: rotate(360deg);
	}
}

.title {
	font-size: 1.25rem;
	line-height: 1.75rem;
	font-weight: 600;
}

.subtitle {
	max-width: 100%;
	color: rgba(255, 255, 255, 0.5);
	line-height: 1.5rem;
	overflow-wrap: break-word;
}

progress {
	appearance: none;
	width: 100%;
	height: 0.5rem;
	border: 0;
	border-radius: 0.25rem;
	overflow: hidden;
	background-color: rgba(255, 255, 255, 0.15);
}

progress::-webkit-progress-bar {
	background-color: transparent;
}

progress::-webkit-progress-value {
	background-color: #dc2626;
}

progress::-moz-progress-bar {
	background-color: #dc2626;
}

.error {
	max-width: 100%;
	color: #f87171;
	overflow-wrap: break-word;
}

.error:empty {
	display: none;
}

button {
	padding: 0.5rem 1.25rem;
	border: 0;
	border-radius: 0.5rem;
	background-color: #dc2626;
	color: #ffffff;
	font: inherit;
	font-weight: 600;
	cursor: pointer;
}

button:hover {
	background-color: #b91c1c;
}

/* The hidden iframe of waitDrawn: grows upwards, else it adds a scrollbar */
iframe {
	bottom: 0;
}
</style>
</head>
<body>
<div class="page-wrapper">
<div class="card">
<div class="logo"><span>m</span><span class="text-accent">A</span><span>x</span><span class="text-accent font-mono">I</span><span>.</span><span class="text-accent">cloud</span></div>
<?php if ($state != "download" && $state != "failed") { ?>
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 512 512" class="cog" aria-hidden="true"><path d="m456.7 242.27-26.08-4.2a8 8 0 0 1-6.6-6.82c-.5-3.2-1-6.41-1.7-9.51a8.08 8.08 0 0 1 3.9-8.62l23.09-12.82a8.05 8.05 0 0 0 3.9-9.92l-4-11a7.94 7.94 0 0 0-9.4-5l-25.89 5a8 8 0 0 1-8.59-4.11q-2.25-4.2-4.8-8.41a8.16 8.16 0 0 1 .7-9.52l17.29-19.94a8 8 0 0 0 .3-10.62l-7.49-9a7.88 7.88 0 0 0-10.5-1.51l-22.69 13.63a8 8 0 0 1-9.39-.9c-2.4-2.11-4.9-4.21-7.4-6.22a8 8 0 0 1-2.5-9.11l9.4-24.75A8 8 0 0 0 365 78.77l-10.2-5.91a8 8 0 0 0-10.39 2.21l-16.64 20.84a7.15 7.15 0 0 1-8.5 2.5s-5.6-2.3-9.8-3.71A8 8 0 0 1 304 87l.4-26.45a8.07 8.07 0 0 0-6.6-8.42l-11.59-2a8.07 8.07 0 0 0-9.1 5.61l-8.6 25.05a8 8 0 0 1-7.79 5.41h-9.8a8.07 8.07 0 0 1-7.79-5.41l-8.6-25.05a8.07 8.07 0 0 0-9.1-5.61l-11.59 2a8.07 8.07 0 0 0-6.6 8.42l.4 26.45a8 8 0 0 1-5.49 7.71c-2.3.9-7.3 2.81-9.7 3.71-2.8 1-6.1.2-8.8-2.91l-16.51-20.34A8 8 0 0 0 156.75 73l-10.2 5.91a7.94 7.94 0 0 0-3.3 10.09l9.4 24.75a8.06 8.06 0 0 1-2.5 9.11c-2.5 2-5 4.11-7.4 6.22a8 8 0 0 1-9.39.9L111 116.14a8 8 0 0 0-10.5 1.51l-7.49 9a8 8 0 0 0 .3 10.62l17.29 19.94a8 8 0 0 1 .7 9.52q-2.55 4-4.8 8.41a8.11 8.11 0 0 1-8.59 4.11l-25.89-5a8 8 0 0 0-9.4 5l-4 11a8.05 8.05 0 0 0 3.9 9.92L85.58 213a7.94 7.94 0 0 1 3.9 8.62c-.6 3.2-1.2 6.31-1.7 9.51a8.08 8.08 0 0 1-6.6 6.82l-26.08 4.2a8.09 8.09 0 0 0-7.1 7.92v11.72a7.86 7.86 0 0 0 7.1 7.92l26.08 4.2a8 8 0 0 1 6.6 6.82c.5 3.2 1 6.41 1.7 9.51a8.08 8.08 0 0 1-3.9 8.62L62.49 311.7a8.05 8.05 0 0 0-3.9 9.92l4 11a7.94 7.94 0 0 0 9.4 5l25.89-5a8 8 0 0 1 8.59 4.11q2.25 4.2 4.8 8.41a8.16 8.16 0 0 1-.7 9.52l-17.29 19.96a8 8 0 0 0-.3 10.62l7.49 9a7.88 7.88 0 0 0 10.5 1.51l22.69-13.63a8 8 0 0 1 9.39.9c2.4 2.11 4.9 4.21 7.4 6.22a8 8 0 0 1 2.5 9.11l-9.4 24.75a8 8 0 0 0 3.3 10.12l10.2 5.91a8 8 0 0 0 10.39-2.21l16.79-20.64c2.1-2.6 5.5-3.7 8.2-2.6 3.4 1.4 5.7 2.2 9.9 3.61a8 8 0 0 1 5.49 7.71l-.4 26.45a8.07 8.07 0 0 0 6.6 8.42l11.59 2a8.07 8.07 0 0 0 9.1-5.61l8.6-25a8 8 0 0 1 7.79-5.41h9.8a8.07 8.07 0 0 1 7.79 5.41l8.6 25a8.07 8.07 0 0 0 9.1 5.61l11.59-2a8.07 8.07 0 0 0 6.6-8.42l-.4-26.45a8 8 0 0 1 5.49-7.71c4.2-1.41 7-2.51 9.6-3.51s5.8-1 8.3 2.1l17 20.94A8 8 0 0 0 355 439l10.2-5.91a7.93 7.93 0 0 0 3.3-10.12l-9.4-24.75a8.08 8.08 0 0 1 2.5-9.12c2.5-2 5-4.1 7.4-6.21a8 8 0 0 1 9.39-.9L401 395.66a8 8 0 0 0 10.5-1.51l7.49-9a8 8 0 0 0-.3-10.62l-17.29-19.94a8 8 0 0 1-.7-9.52q2.55-4.05 4.8-8.41a8.11 8.11 0 0 1 8.59-4.11l25.89 5a8 8 0 0 0 9.4-5l4-11a8.05 8.05 0 0 0-3.9-9.92l-23.09-12.82a7.94 7.94 0 0 1-3.9-8.62c.6-3.2 1.2-6.31 1.7-9.51a8.08 8.08 0 0 1 6.6-6.82l26.08-4.2a8.09 8.09 0 0 0 7.1-7.92V250a8.25 8.25 0 0 0-7.27-7.73M256 112a143.82 143.82 0 0 1 139.38 108.12A16 16 0 0 1 379.85 240H274.61a16 16 0 0 1-13.91-8.09l-52.1-91.71a16 16 0 0 1 9.85-23.39A147 147 0 0 1 256 112M112 256a144 144 0 0 1 43.65-103.41 16 16 0 0 1 25.17 3.47L233.06 248a16 16 0 0 1 0 15.87l-52.67 91.7a16 16 0 0 1-25.18 3.36A143.94 143.94 0 0 1 112 256m144 144a147 147 0 0 1-38.19-4.95 16 16 0 0 1-9.76-23.44l52.58-91.55a16 16 0 0 1 13.88-8H379.9a16 16 0 0 1 15.52 19.88A143.84 143.84 0 0 1 256 400"/></svg>
<?php } ?>
<?php if ($failed) { ?>
<h1 class="title">Setup failed</h1>
<p class="subtitle">The setup of the app <?=htmlspecialchars($module);?> failed. Contact the administrator.</p>
<?php } else if ($download != "") { ?>
<h1 class="title">App download</h1>
<p class="subtitle">The disk of the app <?=htmlspecialchars($download);?> is not present. Downloading now. Please wait...</p>
<progress id="progress" value="0" max="100"></progress>
<span id="percent">0%</span>
<p id="error" class="error"></p>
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
<h1 class="title">Please wait...</h1>
<p id="msg" class="subtitle">The first-time setup of all the apps is in progress. The app <?=htmlspecialchars($module);?> opens once it is set up. This page reloads automatically.</p>
<?php } else if ($setup) { ?>
<h1 class="title">Please wait...</h1>
<p id="msg" class="subtitle">The app <?=htmlspecialchars($module);?> is being set up for its first use. This page reloads automatically and opens the app once it is ready.</p>
<?php } else { ?>
<h1 class="title">Please wait...</h1>
<p id="msg" class="subtitle">The app <?=htmlspecialchars($module);?> is starting. It opens automatically.</p>
<?php } ?>
</div>
</div>
<?php if ($state != "download" && $state != "failed") { ?>
<script>
const state = "<?=$state;?>";
const probes = <?=json_encode($probes, JSON_HEX_TAG);?>;
const started = Date.now();
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const say = (text) => document.getElementById("msg").textContent = text;

// Same address: a reload asks to send a form again after a POST, but only a reload leaves this page with a #hash
function openApp() {
	if (location.hash)
		location.reload();
	else
		location.replace(location.href);
}

// State of this page when still answered instead of the module, "error" for an error of its server, "" when it answers
async function probe(path) {
	try {
		const res = await fetch(path, { cache: "no-store", redirect: "manual" });
		return res.headers.get("X-App-State") ?? (res.status >= 500 ? "error" : "");
	} catch (e) {
		return "error";
	}
}

async function waitReady() {
	let errors = 0;
	for (let i = 0; i < probes.length;) {
		const st = await probe(probes[i]);
		// Other page to show: download of an image, setup done
		if (st != "" && st != "error" && st != state)
			return openApp();
		// Its own error, not for the time of its start only: shown
		if (st == "" || (st == "error" && ++errors > 15)) {
			i++;
			continue;
		}
		if (Date.now() - started > 180000)
			say("The app <?=htmlspecialchars($module);?> takes longer than usual to start. Still trying. If it doesn't open, contact the administrator.");
		await sleep(state == "wake" ? 1000 : 5000);
	}
	await waitDrawn();
	openApp();
}

// The server answers but the page of many apps is blank until its scripts are loaded: its home is loaded in a hidden iframe until
// something is visible (15 s at most), its files are then in the cache of the browser. Refused by the app (X-Frame-Options): no wait
// sandbox without allow-top-navigation: the app can't replace this page
async function waitDrawn() {
	say("The app <?=htmlspecialchars($module);?> is almost ready, just a little longer...");
	const frame = document.createElement("iframe");
	let loaded = false;
	frame.onload = () => loaded = true;
	frame.sandbox = "allow-scripts allow-same-origin allow-forms";
	frame.style = "position:absolute; left:-5000px; width:1200px; height:800px; border:0";
	frame.src = "/";
	document.body.appendChild(frame);
	for (let i = 0; i < 75; i++) {
		await sleep(200);
		let doc = null;
		try {
			doc = frame.contentDocument;
		} catch (e) {}
		// Refused, or loaded and without script: nothing more will appear (ente: its / is an empty 404)
		if (loaded && (doc == null || (doc.URL != "about:blank" && !doc.querySelector("script"))))
			return;
		if (doc?.body && doc.URL != "about:blank" && (doc.body.innerText.trim() != "" || doc.body.querySelector("input, button, img, svg, canvas")))
			return;
	}
}

waitReady();
</script>
<?php } ?>
</body>
</html>
