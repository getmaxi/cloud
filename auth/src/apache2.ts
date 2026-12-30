import { mkdirSync, renameSync, writeFileSync } from "fs";
import { adminPath, has, num, children, printArray, dependencies, suspendable, suspendClosure, osContainerized, resetExists } from "./common";

//Variables
const apache2Path = adminPath + "apache2/";

// Write then rename: a reload of Apache2 during a write would read a truncated file (a cut "Use" line), fail and stop it
function confWrite(name: string, content: string) {
	writeFileSync(apache2Path + name + ".tmp", content, "utf-8");
	renameSync(apache2Path + name + ".tmp", apache2Path + name);
}

//Functions
function writePermissions(elPermissions, grantLocal: boolean, elLocalRanges, ipExtern: string): string {
//Permissions: [ "public", "hardware", "local", "admin", "user", "superadmin" ] (superadmin: only the first registered user, not every admin)
	let st = "\t\t<RequireAny>\n";
	if (grantLocal) {
		for (const range of children(elLocalRanges))
			st += "\t\t\tRequire ip " + range + "\n";
		if (ipExtern.length > 0)
			st += "\t\t\tRequire ip " + ipExtern + "\n";
	}
	let hasUser = false;
	let superAdmin = false;
	for (const permission of children(elPermissions)) {
		if (permission === "public") {
			st += "\t\t\tRequire all granted\n";
			break;
		} else if (permission === "hardware")
			st += "\t\t\tRequire local\n";
		else if (permission === "user") {
			hasUser = true;
			st += "\t\t\tRequire AppModulePermission user\n";
		} else if (permission === "superadmin")
			superAdmin = true;
	}
	if (!hasUser)
		st += "\t\t\tRequire AppModulePermission " + (superAdmin ? "superadmin" : "admin") + "\n";
	return st + "\t\t</RequireAny>\n";
}

function writeOption(option: string, b: boolean): string {
	return "\t\tOptions " + (b ? "+" : "-") + option + "\n";
}

function fillServer(tabN: number, name: string, elModule, elModule2, fqdn: string[]): string {
	let st = printArray(tabN, "ServerName ", "ServerAlias ", name === "_core_" ? "" : name, fqdn, "\n");
	for (const alias of children(elModule?.alias))
		st += printArray(tabN, "ServerAlias ", "ServerAlias ", alias, fqdn, "\n");
	for (const alias of children(elModule2?.alias))
		st += printArray(tabN, "ServerAlias ", "ServerAlias ", alias, fqdn, "\n");
	return st;
}

function rewrite_(st: string, port: number): string {
	const port_ = port > 0 ? ":" + port : "";
	// The vhost of the module's own port is plain http, even when asked from https://<ip>
	return "\tRewriteCond %{HTTP_HOST} ^(\\d{1,3}\\.\\d{1,3}\\.\\d{1,3}\\.\\d{1,3})(:\\d+)?$\n" +
		"\tRewriteRule ^/m/" + st + "(/.*)? " + (port > 0 ? "http" : "%{REQUEST_SCHEME}") + "://%1" + port_ + "$1 [NC,L]\n";
}

function rewrite(name: string, elModule, elModule2, port: number): string {
	let st = rewrite_(name, port);
	for (const alias of children(elModule?.alias))
		st += rewrite_(alias, port);
	for (const alias of children(elModule2?.alias))
		st += rewrite_(alias, port);
	return st;
}

function header(_core_): string {
	return [
		"#",
		"#Relation between /usr/local/modules/_core_/web/assets/modulesdefault.json [1] and /disk/admin/_config_/_modules_.json [2]",
		"#Overwritten values by [2] on [1]: enabled, permissions, DirectoryIndex, FollowSymLink, Indexes",
		"#Values added up by [2] after [1]: addConfigBegin, addConfigEnd, addLineInDirectory",
		"#",
		"LoadModule app_module /usr/local/modules/apache2/mod_app.so",
		"AppCloudName " + _core_.info?.name,
		"AppJwkPem /disk/admin/modules/betterauth/jwk-pub.pem",
		"LoadModule app_ip_module /usr/local/modules/apache2/mod_app_ip.so",
		"",
		"GlobalLog /var/log/apache2/_all_.log vhost_combined",
		"AppIPEnabled " + (_core_.security?.updateRemoteIP === true ? "on" : "off"),
		"AppALEnabled " + (_core_.security?.autoLogin === true ? "on" : "off"),
		"",
		"<Macro Macro_Redirect $1>",
		"\tRewriteEngine On",
		"\tProxyRequests Off",
		"\tProxyPreserveHost on",
		"\tProxyAddHeaders on",
		"\tRequestHeader set \"X-Forwarded-Proto\" expr=%{REQUEST_SCHEME}",
		"\tProxyVia On",
		"\tProxyPass /_app_/auth/ http://localhost:8091/auth/",
		// Chrome keeps 180 cookies for a domain, all its modules together: above, ours were removed and the user signed out
		"\t<Location /_app_/auth/>",
		"\t\tHeader edit Set-Cookie \"$\" \"; Priority=High\"",
		"\t</Location>",
		"\tAliasMatch /_app_/disabled.php /usr/local/modules/apache2/pages/disabled.php",
		"\tAliasMatch /_app_/error.php /usr/local/modules/apache2/pages/error.php",
		"\tAliasMatch /_app_/starting.php /usr/local/modules/apache2/pages/error.php",
		"\tAliasMatch /_app_/unauthorized.php /usr/local/modules/apache2/pages/unauthorized.php",
		"\t<Directory /usr/local/modules/apache2/pages>",
		"\t\tRequire all granted",
		"\t</Directory>",
		"\tAlias /_app_ /usr/local/modules/apache2/web",
		"\t<Directory /usr/local/modules/apache2/web>",
		"\t\tRewriteBase /",
		"\t\tRewriteRule ^index\\.html$ - [L]",
		"\t\tRewriteCond %{REQUEST_FILENAME} !-f",
		"\t\tRewriteCond %{REQUEST_FILENAME} !-d",
		"\t\tRewriteRule . /_app_/index.html [L]",
		"\t\tRequire all granted",
		"\t</Directory>",
		"\tErrorDocument 400 /_app_/error.php?e=400",
		"\tErrorDocument 401 /_app_/unauthorized.php?m=$1",
		"\tErrorDocument 403 /_app_/error.php?m=$1&e=403",
		"\tErrorDocument 404 /_app_/error.php?m=$1&e=404",
		"\tErrorDocument 429 /_app_/error.php?e=429",
		"\tErrorDocument 500 /_app_/error.php?m=$1&e=500",
		"\tErrorDocument 501 /_app_/error.php?e=501",
		"\tErrorDocument 502 /_app_/error.php?e=502",
		"\tErrorDocument 503 /_app_/error.php?m=$1&e=503",
		"\tErrorDocument 504 /_app_/error.php?e=504",
		"\tProxyPass /_app_/ !",
		"</Macro>",
		"<Macro Macro_SSL>",
		"\tInclude /usr/local/modules/apache2/options-ssl-apache.conf",
		"\tSSLCertificateFile /disk/admin/modules/letsencrypt/fullchain.pem",
		"\tSSLCertificateKeyFile /disk/admin/modules/letsencrypt/privkey.pem",
		"</Macro>",
		""
	].join("\n");
}

function macroModule(name: string, _core_, elModule, elModule2, grantLocal: boolean, elLocalRanges, fqdn: string[], wakeable: boolean, units: string[]): string {
	const path = has(elModule, "path") ? elModule.path : "/usr/local/modules/" + name;
	let m = "<Macro Macro_" + name + ">\n\tAppModuleName " + name + "\n\tUse Macro_Redirect " + name + "\n";
	const elEnabled = has(elModule2, "enabled") ? elModule2.enabled : elModule.enabled;
	const ready = !resetExists(name) || has(elModule2, "setupDone");
	// security.includeTorrent == false: torrent modules are redirected to disabled.php as if disabled
	const torrentBlocked = _core_.security?.includeTorrent === false && elModule.category === "Torrent";
	if (elEnabled === true && ready && !torrentBlocked) {
		const elPermissions = has(elModule2, "permissions") ? elModule2.permissions : elModule.permissions;
		if (has(elModule, "addConfigBegin"))
			m += "\t" + elModule.addConfigBegin + "\n";
		if (has(elModule2, "addConfigBegin"))
			m += "\t" + elModule2.addConfigBegin + "\n";

		// A stopped module (or a stopped dependency behind its proxy, minio for minios3) answers 503 quickly (no 60 s connect,
		// no 60 s retry delay), error.php wakes it up with its dependencies
		// Its own IP only for a container of scenario server (osContainerized)
		const containerized = has(elModule, "container") && osContainerized();
		// Set by Apache2 only once a request passed the permissions of the module: error.php wakes nothing without it
		m += "\tSetEnv APP_GRANTED " + name + "\n";
		let doDirectory = true;
		if (has(elModule, "reverseProxy")) {
			for (const elReverseProxy of children(elModule.reverseProxy)) {
				const type_ = elReverseProxy?.type;
				const path_ = elReverseProxy?.path;
				const path2_ = typeof elReverseProxy?.path2 === "string" ? elReverseProxy.path2 : path_;
				const reversePort = num(elReverseProxy?.port);
				//IP: 10.<cloudID / 256>.<cloudID % 256>.<container.id>
				const localhost = containerized ? "10." + Math.floor(num(_core_.info.cloudID) / 256) + "." + (num(_core_.info.cloudID) % 256) + "." + num(elModule.container.id) : "localhost";
				if (type_ === "http") {
					m += "\tProxyPass " + path_ + " http://" + localhost + ":" + reversePort + path2_ + (wakeable ? " connectiontimeout=2 retry=0 disablereuse=On" : "") + "\n";
					m += "\tProxyPassReverse " + path_ + " http://" + localhost + ":" + reversePort + path2_ + "\n";
					if (path_ === "/")
						doDirectory = false;
				} else if (type_ === "ws") {
					m += "\tRewriteCond %{HTTP:Upgrade} websocket [NC]\n\tRewriteCond %{HTTP:Connection} upgrade [NC]\n";
					m += "\tRewriteRule ^" + path_ + "(.*) ws://" + localhost + ":" + reversePort + path_ + "$1 [P,L]\n";
				}
			}
			m += "\t<Proxy *>\n" + writePermissions(elPermissions, grantLocal, elLocalRanges, _core_.ipExtern) + "\t</Proxy>\n";
		}
		if (doDirectory) {
			// Its files are served from its image, mounted by its wake: 403 or 404 before, error.php wakes it. The permissions on its
			// folder too: its path (public/...) doesn't exist yet
			const root = "/usr/local/modules/" + name;
			if (elModule.separateSquashfs === true && path !== root)
				m += "\t<Directory " + root + ">\n" + writePermissions(elPermissions, grantLocal, elLocalRanges, _core_.ipExtern) + "\t</Directory>\n";
			// A page kept by the browser would be shown while the module sleeps, without asking Apache2
			m += "\tHeader setifempty Cache-Control no-store \"expr=%{CONTENT_TYPE} =~ m#^text/html#\"\n";
			m += "\tDocumentRoot " + path + "\n\t<Directory " + path + ">\n";
			// Files outside of the image of the module (gone while it sleeps): the page would come at once and its first requests fail. The
			// 503 of a stopped server instead, error.php wakes it and waits. This link of systemd exists while the unit runs
			if (units.length > 0 && !(elModule.separateSquashfs === true && (path + "/").startsWith(root + "/"))) {
				m += "\t\tRewriteEngine On\n";
				m += units.map((unit) => "\t\tRewriteCond /run/systemd/units/invocation:" + unit + ".service !-l").join(" [OR]\n") + "\n";
				m += "\t\tRewriteRule ^ - [E=APP_GRANTED:" + name + ",R=503,L]\n";
			}
			if (has(elModule, "addLineInDirectory"))
				m += "\t\t" + elModule.addLineInDirectory + "\n";
			if (has(elModule2, "addLineInDirectory"))
				m += "\t\t" + elModule2.addLineInDirectory + "\n";
			m += writePermissions(elPermissions, grantLocal, elLocalRanges, _core_.ipExtern);
			if (has(elModule2, "directoryIndex"))
				m += "\t\tDirectoryIndex " + elModule2.directoryIndex + "\n";
			else if (has(elModule, "directoryIndex"))
				m += "\t\tDirectoryIndex " + elModule.directoryIndex + "\n";
			for (const [key, option] of [["followSymLinks", "FollowSymLinks"], ["multiViews", "MultiViews"], ["indexes", "Indexes"]]) {
				if (has(elModule2, key))
					m += writeOption(option, elModule2[key] === true);
				else if (has(elModule, key))
					m += writeOption(option, elModule[key] === true);
			}
			m += "\t</Directory>\n";
		}

		if (has(elModule, "addConfigEnd"))
			m += "\t" + elModule.addConfigEnd + "\n";
		if (has(elModule2, "addConfigEnd"))
			m += "\t" + elModule2.addConfigEnd + "\n";

		// Module shown in an iframe of the client site: replace the backend's framing headers
		// X-Frame-Options can't allow another origin, so only CSP frame-ancestors is kept. Any backend value is replaced
		// ('none', helmet's 'self' in wetty), 'self' kept for the module's own iframes (wetty's xterm_config)
		if (elModule?.frameable === true) {
			const ancestors = "'self' " + fqdn.map((f) => `https://${f}`).join(" ") + " http://" + _core_.ipLocal + " https://" + _core_.ipLocal + " http://" + _core_.ipExtern;
			m += "\tHeader always unset X-Frame-Options\n\tHeader unset X-Frame-Options\n";
			m += "\tHeader edit Content-Security-Policy-Report-Only \"frame-ancestors [^;]*\" \"frame-ancestors " + ancestors + "\"\n";
			m += "\tHeader edit Content-Security-Policy \"frame-ancestors [^;]*\" \"frame-ancestors " + ancestors + "\"\n";
			m += "\tHeader setifempty Content-Security-Policy \"frame-ancestors " + ancestors + "\"\n";
		}
		if (name === "_core_" || name === "apache2")
			m += "\tUse Macro_Rewrite\n";
		if (has(elModule, "autoLoginNoGzip")) {
			for (const al of children(elModule.autoLoginNoGzip))
				m += "\tSetEnvIf Request_URI " + al + " no_gzip\n";
			m += "\tRequestHeader unset Accept-Encoding env=no_gzip\n";
		}
	} else if (elEnabled === true && !torrentBlocked) {
		// Not set up (reset/<name>.sh never run): error.php (/_app_/starting.php), behind the permissions of the module, runs its reset and reloads
		// APP_SETUP, set only by this rewrite: a request of starting.php itself (not rewritten) can't ask for a reset
		// Nothing of /_app_/: the login, the download of a missing image followed by the page (its token checked by better-auth), and
		// unauthorized.php, the internal redirect of a refused request: Apache2 doesn't check its permissions again
		const elPermissions = has(elModule2, "permissions") ? elModule2.permissions : elModule.permissions;
		m += "\tRewriteCond %{REQUEST_URI} !^/_app_/\n";
		m += "\tRewriteRule ^/.*$ /_app_/starting.php?m=" + name + " [PT,L,E=APP_SETUP:" + name + "]\n";
		m += "\t<Location /_app_/starting.php>\n" + writePermissions(elPermissions, grantLocal, elLocalRanges, _core_.ipExtern) + "\t</Location>\n";
	} else {
		m += "\tRewriteCond %{REQUEST_URI} !^/_app_/disabled.php$\n";
		m += "\tRewriteRule ^/.*$ /_app_/disabled.php?m=" + name + (torrentBlocked ? "&torrent" : "") + " [PT,L]\n";
	}
	m += "\tCustomLog /var/log/apache2/module-" + name + ".log combined\n";
	return m + "</Macro>\n";
}

export function buildApache2Conf(_core_, modulesDefault, modules, fqdn: string[]) {
	const ap = modulesDefault?.apache2;
	const grantLocal = _core_.security?.grantLocalPermission === true;
	const elLocalRanges = ap?.localRanges;
	let p = "<IfModule ssl_module>\n\tListen 443\n</IfModule>\n";
	let m = header(_core_);
	m += "<Macro Macro_Rewrite>\n";
	for (const [name, elModule] of Object.entries<any>(modulesDefault ?? {}))
		if (has(elModule, "web"))
			m += rewrite(name, elModule, modules?.[name], num(elModule.localPort));
	// www. and apache2. are both names of the apache2 site: strip them to get the bare domain
	m += "\tRewriteCond %{HTTP_HOST} ^(www\\.|apache2\\.)?(.*)\n\tRewriteRule ^/m/?$ %{REQUEST_SCHEME}://%2/ [L]\n";
	m += "\tRewriteCond %{HTTP_HOST} ^(www\\.|apache2\\.)?(.*)\n\tRewriteRule ^/m/([^/]+)(.*)? %{REQUEST_SCHEME}://$1.%2$2 [NC,L]\n</Macro>\n\n\n";

	for (const [name, elModule] of Object.entries<any>(modulesDefault ?? {})) {
		if (!has(elModule, "web"))
			continue;
		const elModule2 = modules?.[name];
		const wakeable = suspendable(elModule) || suspendClosure(modulesDefault, name).some((dep) => suspendable(modulesDefault[dep]));
		// What a static page needs behind it: its servers, or those of its dependencies (elementweb: tuwunel)
		const servers = children(elModule.reverseProxy).length == 0 || elModule.suspendNever === true ? [] : suspendable(elModule) ? [name] : dependencies(elModule).filter((dep) => suspendable(modulesDefault[dep]));
		const units = servers.flatMap((n) => has(modulesDefault[n], "container") ? ["fc-" + n] : children(modulesDefault[n].services));
		m += macroModule(name, _core_, elModule, elModule2, grantLocal, elLocalRanges, fqdn, wakeable, units);

		const localPort = num(elModule.localPort);
		p += "Listen " + localPort + "\n";
		m += "<VirtualHost *:" + localPort + ">\n\tUse Macro_" + name + "\n</VirtualHost>\n";
		m += "<VirtualHost *:80>\n" + fillServer(1, name, elModule, elModule2, fqdn) + "\tUse Macro_" + name + "\n</VirtualHost>\n";
		m += "<IfModule mod_ssl.c>\n\t<VirtualHost *:443>\n" + fillServer(2, name, elModule, elModule2, fqdn);
		m += "\t\tUse Macro_" + name + "\n\t\tUse Macro_SSL\n\t</VirtualHost>\n</IfModule>\n";
		// internalPort: {port, path, addConfig}, plain site on 127.0.0.1 (PHP by mod_php), for the box's own processes
		// AppModuleName is required: mod_app (autologin filter) crashes the child on a vhost without a name
		const internal = elModule.internalPort;
		if (has(internal, "port") && has(internal, "path")) {
			const internalPort = num(internal.port);
			// And on the address of docker0, for the apps in Docker (agentzero); freebind: Docker may start after Apache2, or never
			p += "Listen 127.0.0.1:" + internalPort + "\nListen 172.17.0.1:" + internalPort + " options=freebind\n";
			m += "<VirtualHost 127.0.0.1:" + internalPort + " 172.17.0.1:" + internalPort + ">\n\tAppModuleName " + name + "\n\tDocumentRoot " + internal.path + "\n\t<Directory " + internal.path + ">\n";
			m += "\t\tOptions -Indexes\n\t\tRequire local\n\t\tRequire ip 172.17.0.0/16\n\t</Directory>\n";
			if (has(internal, "addConfig"))
				m += "\t" + internal.addConfig + "\n";
			// error_log() of its PHP pages (mylog of the AI proxy) goes to the ErrorLog, kept in the same file as the requests
			m += "\tErrorLog /var/log/apache2/module-" + name + "-internal.log\n";
			m += "\tCustomLog /var/log/apache2/module-" + name + "-internal.log combined\n</VirtualHost>\n";
		}
		m += "\n\n";
	}
	mkdirSync(apache2Path, { recursive:true });
	confWrite("ports.conf", p);
	confWrite("main.conf", m);
}

export function buildApache2ConfBeforeSetup() {
	mkdirSync(apache2Path, { recursive:true });
	confWrite("ports.conf", "Listen 80\n<IfModule ssl_module>\n\tListen 443\n</IfModule>\n");
	const site = [
		"\tAlias /_app_ /usr/local/modules/apache2/web",
		"\tRewriteEngine On",
		"\tRewriteCond %{HTTP:Upgrade} websocket [NC]",
		"\tRewriteCond %{HTTP:Connection} upgrade [NC]",
		"\tRewriteRule ^/ws(.*) ws://localhost:8094/ws$1 [P,L]",
		"\tRewriteCond %{REQUEST_URI} !^/_app_ [NC]",
		"\tRewriteRule ^(.*)$ /_app_/setup [R=301,L]",
		"\tRewriteRule ^/_app_/login$ /_app_/setup [R=301,L]",
		"\t<Directory /usr/local/modules/apache2/web>",
		"\t\tRewriteEngine On",
		"\t\tRewriteBase /_app_",
		"\t\tRewriteRule ^assets/ - [L]",
		"\t\tRewriteCond %{REQUEST_FILENAME} !-f",
		"\t\tRewriteCond %{REQUEST_FILENAME} !-d",
		"\t\tRewriteRule . /_app_/index.html [L]",
		"\t\tRequire all granted",
		"\t</Directory>"
	];
	confWrite("main.conf", [
		"<VirtualHost *:80>",
		"\tRewriteEngine on",
		// By IP address, http and https both work: the user chooses between http (clear text) and https (certificate warning). Names go to https
		"\tRewriteCond %{HTTP_HOST} !^([0-9]{1,3}(\\.[0-9]{1,3}){3}|\\[[0-9a-f:.]+\\])(:[0-9]+)?$ [NC]",
		"\tRewriteRule ^(.*)$ https://%{HTTP_HOST}%{REQUEST_URI} [R=301,L]",
		...site,
		"</VirtualHost>",
		"<VirtualHost *:443>",
		...site,
		"\tInclude /usr/local/modules/apache2/options-ssl-apache.conf",
		"\tSSLCertificateFile /disk/admin/modules/letsencrypt/fullchain.pem",
		"\tSSLCertificateKeyFile /disk/admin/modules/letsencrypt/privkey.pem",
		"</VirtualHost>"
	].join("\n"));
}
