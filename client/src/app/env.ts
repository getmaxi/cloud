import { Injectable } from '@angular/core';
import { CanActivate, ActivatedRouteSnapshot, RouterStateSnapshot, Router } from '@angular/router';
import { HttpClient } from '@angular/common/http';
import { Platform } from '@ionic/angular';
import { NavController, AlertController, MenuController } from '@ionic/angular';
import { PopoverController } from '@ionic/angular';
import { App } from '@capacitor/app';
import { Device } from '@capacitor/device';
import { Preferences } from '@capacitor/preferences';
import { InAppReview } from '@capacitor-community/in-app-review';
import { TranslateService } from '@ngx-translate/core';
import { Subject } from 'rxjs';
import { ToastrService } from 'ngx-toastr';
import { environment } from '../environments/environment';
import FingerprintJS from '@fingerprintjs/fingerprintjs';
import { Settings, CategoriesEx, CategoriesOrg } from './myinterface';

declare var appConnectToggle: any;
declare var appLanguage: any;
declare var appDeveloper;
declare var appServerReceiveHtml: any;
declare var thisglobal: any;

@Injectable({
	providedIn: "root"
})

export class Global implements CanActivate {
languages = [
	{ code:"en", name:"English" },
	{ code:"fr", name:"Français" },
	{ code:"it", name:"Italiano" },
	{ code:"de", name:"Deutsch" },
	{ code:"es", name:"Español" },
	{ code:"pt", name:"Português" },
	{ code:"ja", name:"日本語" },
	{ code:"ko", name:"한국어" },
	{ code:"zh", name:"简体中文" }
];
modulesDefault;
modulesMeta;
developer: boolean = false;
demo: boolean = false;
splashDone = false;
version = "";
SERVERURL: string = "https://maxi.cloud";
activateUrl: string;
settings: Settings = { lang:"en", powerUser:false, tags:[], dontShowAgain:[], welcomeTourShown:false } as Settings;
refreshUI:Subject<any> = new Subject();
previousToastID;
session;
modulesData = [];
sidebarFilterType = "";
sidebarSearchTerm = "";
statsIntervalId;
statsPeriod = 30;
statsData;
// Banner of modernbar: percentage of the first-time setup (0: not running) and modules being reset
setupUIProgress = 0;
resetUIModules: string[] = [];
showTerminal: boolean = true;
// Websocket (appWrapper.js) 0:off 1:connecting 2:connected
connectedWS: number = 0;
// connection (websocket or BLE) and communication (received messages) events
communicationEvent:Subject<any> = new Subject();

constructor(public plt: Platform, private toastr: ToastrService, private router: Router, private navCtrl: NavController, private alertCtrl: AlertController, private menu: MenuController, private translate: TranslateService, public popoverController: PopoverController, private httpClient: HttpClient) {
	if (!this.splashDone) {
		const params = new URLSearchParams(window.location.search);
		if (params.get("dev") != null)
			this.developerSet(true);
	}
	this.httpClient.get("/assets/modulesmeta.json").toPromise().then(data => {
		this.modulesMeta = data;
		this.version = this.modulesMeta["_core_"]["version"];
		this.consolelog(0, "%cVersion: " + this.version, "background-color:#646464; border-radius:5px; padding:5px;");
	});
	this.httpClient.get("/assets/modulesdefault.json").toPromise().then(data => { this.modulesDefault = data; });
	this.developer = this.developerGet();
	appDeveloper = this.developer;
	thisglobal = this;
	this.consolelog(0, "%c⛅ mAxI.cloud: your cloud, your AI, your sovereignty 🚀", "font-weight:bold; font-size:x-large;");
	this.consolelog(0, "%cDocs: https://docs.maxi.cloud", "font-weight:bold; font-size:large;");
	this.consolelog(0, "%cPlease give a ⭐ at:", "color:black; background-color:#fef9c2; border-radius:5px; padding:5px;");
	this.consolelog(0, "%chttps://github.com/maxi-cloud-labs/free", "border:1px solid white; border-radius:5px; padding:5px; font-weight:bold;");
	this.consolelog(1, "Platform: " + this.plt.platforms());
	navCtrl.setDirection("forward");
	translate.setDefaultLang("en");
	this.consolelog(1, "Default browser language: " + translate.getBrowserLang());
	this.changeLanguage(this.translate.getBrowserLang());
	this.AuthStatus();
	this.getSession();
	this.getVisitorHash();
}

consolelog(level, ...st) {
	if (level == 0 || this.developer)
		console.log(...st);
}

async getVisitorHash() {
	const fp = await FingerprintJS.load();
	const result = await fp.get();
	const visitorId = result.visitorId;
	this.consolelog(1, "Fingerprint: " + visitorId);
	return visitorId;
}

getCookie(name) {
	const allCookies = document.cookie;
	const nameEQ = name + "=";
	const ca = document.cookie.split(';');
	for(let i=0; i < ca.length; i++) {
		let c = ca[i];
		while (c.charAt(0) === ' ') c = c.substring(1, c.length);
		if (c.indexOf(nameEQ) === 0)
			return decodeURIComponent(c.substring(nameEQ.length, c.length));
	}
	return null;
}

async getExternalIP() {
	try {
		let response = await fetch(this.SERVERURL + "/master/ip.json");
		if (!response.ok)
			response = await fetch("https://api.ipify.org?format=json");
		if (response.ok) {
			const data = await response.json();
			return data["ip"];
		}
    } catch (error) {
        console.error("Cannot get external IP address", error);
    }
	return "";
}

async AuthStatus() {
	const ret = await this.httpClient.get("/_app_/auth/status", {headers:{"content-type": "application/json"}}).toPromise();
	if (ret["demo"] === true) {
		this.demo = true;
	}
	this.consolelog(2, "Auth Status: ", ret);
}

developerSet(a = null) {
	if (a === null)
		this.developer = !this.developer;
	else
		this.developer = a;
	sessionStorage.setItem("developer", String(this.developer));
}

developerGet() {
	if (sessionStorage.getItem("developer") === null) {
		const val = window.location.hostname == "localhost" && window.location.port == "8100";
		sessionStorage.setItem("developer", String(val));
		return val;
	} else
		return sessionStorage.getItem("developer") === "true";
}

async getSession() {
	this.session = await this.httpClient.get("/_app_/auth/get-session", {headers:{"content-type": "application/json"}}).toPromise();
	this.consolelog(2, "Auth get-session: ", this.session);
	if (this.session != null) {
		const jwt = await this.httpClient.get("/_app_/auth/token", {headers:{"content-type": "application/json"}}).toPromise();
		this.settings = JSON.parse(this.session.user.settings);
		await this.translate.use(this.settings.lang);
		await this.modulesDataPrepare();
		this.statsStartPolling();
		// Always connected: status of the resets, screen of the hardware, Wi-Fi. Not on /setup, which connects over BLE or by itself
		if ((!this.demo || this.developer) && this.session.user.role == "admin" && window.location.pathname != "/setup")
			appConnectToggle(true);
	}
}

async logout() {
	const data = { token:this.session?.session?.token };
	try {
		const ret = await this.httpClient.post("/_app_/auth/revoke-session", JSON.stringify(data), {headers:{"content-type": "application/json"}}).toPromise();
		this.consolelog(2, "Auth revoke-session: ", ret);
	} catch(e) {}
	appConnectToggle(false);
	this.session = null;
}

async logoutRedirect() {
	await this.logout();
	this.consolelog(1, "logout");
	await this.router.navigate(["/login"]);
}

async settingsSave() {
	try {
		const ret = await this.httpClient.post("/_app_/auth/profile/save", JSON.stringify(this.settings), {headers:{"content-type": "application/json"}}).toPromise();
		this.consolelog(2, "Auth settings-user/save: ", ret);
	} catch(e) {}
}

async backButtonAlert() {
	const alert = await this.alertCtrl.create({
		message: this.mytranslateP("splash", "Do you want to leave this application?"),
		buttons: [{
			text: "cancel",
			role: "cancel"
		},{
			text: "Close App",
			handler: () => {
				App.exitApp();
			}
		}]
	});
	await alert.present();
}

async presentQuestion(hd, st, msg, key:string = "") {
	if (key != "" && this.settings.dontShowAgain.includes(key))
		return false;
	let checked = false;
	let yesClicked = false;
	const question = await this.alertCtrl.create({
		cssClass: "modern-alert white-space-pre-wrap",
		header: hd,
		subHeader: st,
		message: msg,
		buttons: [{
			text: "Yes", handler: (data) => { yesClicked = true; if (data !== undefined && data.length > 0 && data[0]) checked = true; }
		}, {
			text: "No", cssClass: "secondary", handler: (data) => { yesClicked = false; if (data !== undefined && data.length > 0 && data[0]) checked = true; }
		}],
		inputs: key != "" ? [{ label:"Don't show again", type:"checkbox", checked:false, value:true }] : []
	});
	await question.present();
	await question.onDidDismiss();
	if (checked) {
		this.settings.dontShowAgain.push(key);
		this.settingsSave();
	}
	return yesClicked;
}

async changeLanguage(st) {
	if (st != this.settings.lang) {
		this.settings.lang = st;
		await this.translate.use(this.settings.lang);
		this.settingsSave();
	}
}

mytranslateP(page, st) {
	const inp = page + "." + st;
	const ret = this.translate.instant(page + "." + st);
	return ret == "" ? (this.developer && this.settings.lang != "en" ? ("##" + st + "##") : st) : ret == inp ? (this.developer ? ("##" + st + "##") : st) : ret;
}

mytranslate(st) {
	return this.mytranslateP(this.router.url.replace(/^\/|(\?).*$/g, "") || "modern", st);
}

mytranslateG(st) {
	return this.mytranslateP("global", st);
}

mytranslateK(st) {
	return this.mytranslateP("keywords", st);
}

mytranslateMT(st) {
	return this.mytranslateP("title", st);
}

mytranslateMD(st) {
	return this.mytranslateP("description", st);
}

async sleepms(ms) {
	return new Promise(resolve => setTimeout(resolve, ms));
}

async openModuleClick(event, identifier:number|string) {
	let id = identifier;
	if (typeof identifier == "string")
		id = this.modulesDataFindId(identifier);
	if (this.demo) {
		event.preventDefault();
		const module = this.modulesData[id].module;
		const subdomain = this.modulesData[id].alias[0] ?? module;
		const page = this.modulesData[id].homepage ?? "";
		this.router.navigate(["/launch"], { queryParams: { module, subdomain, page } });
	} else if (this.modulesData[id].state != "ready") {
		// Not an admin: error.php does the setup, or waits for its end
		if (this.session.user.role != "admin")
			return;
		event.preventDefault();
		this.moduleSetup(id);
	}
}

// First setup of a module, or again after a failure
async moduleSetup(id) {
	const card = this.modulesData[id];
	if (card.state == "resetting")
		this.presentToast("The module is being set up. Please wait...", "warning");
	else if (this.setupUIProgress != 0)
		this.presentToast("The setup of this module is under progress. It should be ready shortly...");
	else {
		if (!await this.imgDownload(id))
			return;
		this.presentToast("The setup for the module '" + card.name + "' has started. You will be notified of completion.", "info", {}, true);
		this.moduleReset_(id);
	}
}

// The end of the reset comes from the websocket (statusRefresh), the answer is only used if it is not connected
async moduleReset_(id) {
	const module = this.modulesData[id].module;
	this.statusRefresh({ module, state:"start" });
	let ret;
	try {
		ret = await this.httpClient.post("/_app_/auth/module/reset", JSON.stringify({ module }), { headers:{ "content-type": "application/json" } }).toPromise();
	} catch (e) {
		// A long reset exceeds the timeout of the proxies, it still runs
		this.consolelog(1, "Auth module-reset: no answer", e);
		return;
	}
	this.consolelog(2, "Auth module-reset: ", ret);
	if (this.resetUIModules.includes(module))
		this.statusRefresh({ module, state:ret?.["status"] == "success" ? "finish" : "error" });
}

async moduleReset(id) {
	if (await this.presentQuestion("Reset " + this.modulesData[id].name + " (" + this.modulesData[id].title + ")", "WARNING! All data will be lost", "Are you sure to reset this app?"))
		if (await this.presentQuestion("Reset \"" + this.modulesData[id].title + "\" (" + this.modulesData[id].name + ")", "WARNING! All data will be lost", "This is your last chance. All data of this app will be erased and won't be recoverable. Are you absolutely sure to reset this module?")) {
			if (!await this.imgDownload(id))
				return;
			this.presentToast("The module '" + this.modulesData[id].name + "' is being resetted. You will be notified of completion.", "info", {}, true);
			this.moduleReset_(id);
		}
}

// Disk (separateSquashfs image) of the app or of an app it needs not on the box: asks to download it and follows the download
// like error.php (/_app_/auth/img). false: refused, cancelled or failed, the reset doesn't run (reset.sh refuses it anyway)
async imgDownload(id): Promise<boolean> {
	const ret = await this.httpClient.post("/_app_/auth/module/img", JSON.stringify({ module:this.modulesData[id].module }), { headers:{ "content-type": "application/json" } }).toPromise();
	this.consolelog(2, "Auth module-img: ", ret);
	const missing = ret?.["missing"] ?? [];
	if (missing.length == 0)
		return true;
	const size = missing.reduce((total, el) => total + el.size, 0);
	const names = missing.map((el) => el.module).join(", ");
	if (!await this.presentQuestion("Download " + this.modulesData[id].name, "Disk of " + names + " not present", "The disk of " + names + " is not on this box" + (size > 0 ? " (" + Math.ceil(size / 1048576) + " MB)" : "") + ". It must be downloaded before the setup of the app.\nDownload it now?"))
		return false;
	for (const el of missing)
		if (!await this.imgFollow(el))
			return false;
	return true;
}

// Progress of the download of one image: done once mounted. Cancel stops it a few seconds later, the next one resumes it
async imgFollow(el): Promise<boolean> {
	let ok = false;
	const alert = await this.alertCtrl.create({
		cssClass: "modern-alert white-space-pre-wrap",
		header: "Downloading " + el.module,
		message: "Starting...",
		backdropDismiss: false,
		buttons: [{ text:"Cancel", role:"cancel" }]
	});
	const source = new EventSource("/_app_/auth/img?t=" + el.t);
	const fail = (message) => {
		source.close();
		alert.message = "Download failed: " + message;
		alert.buttons = [{ text:"Close", role:"cancel" }];
	};
	source.addEventListener("progress", (e) => {
		const d = JSON.parse((e as MessageEvent).data);
		const p = d.size > 0 ? Math.min(100, Math.floor(d.done * 100 / d.size)) : 0;
		alert.message = p + "%" + (d.size > 0 ? " (" + Math.floor(d.done / 1048576) + " / " + Math.floor(d.size / 1048576) + " MB)" : "");
	});
	source.addEventListener("done", () => {
		ok = true;
		alert.dismiss();
	});
	source.addEventListener("fail", (e) => fail(JSON.parse((e as MessageEvent).data).message));
	// Refused (token expired, better-auth restarted); a network loss reconnects by itself
	source.onerror = () => {
		if (source.readyState === EventSource.CLOSED)
			fail("connection lost, try again");
	};
	await alert.present();
	await alert.onDidDismiss();
	source.close();
	return ok;
}

async moduleRefresh(id) {
	const data = { services:this.modulesData[id].services };
	const ret = await this.httpClient.post("/_app_/auth/module/refresh", JSON.stringify(data), { headers:{ "content-type": "application/json" } }).toPromise();
	this.consolelog(2, "Auth module-refresh: ", ret);
	this.presentToast("The service associated to the app '" + this.modulesData[id].name + "' has been restarted!", "success");
}

async presentAlert(hd, st, msg, key:string = "") {
	if (key != "" && this.settings.dontShowAgain.includes(key))
		return;
	let checked = false;
	const alert = await this.alertCtrl.create({
		cssClass: "modern-alert basic-alert",
		header: hd,
		subHeader: st,
		message: msg,
		buttons: [{ text:"OK", handler: data => { if (data !== undefined && data.length > 0 && data[0]) checked = true; } }],
		inputs: key != "" ? [{label:"Don't show again", type:"checkbox", checked:false, value:true}] : []
	});
	await alert.present();
	await alert.onDidDismiss();
	if (checked) {
		this.settings.dontShowAgain.push(key);
		this.settingsSave();
	}
}

dismissToast() {
	if (this.previousToastID)
		this.toastr.remove(this.previousToastID);	
}

presentToast(message:string);
presentToast(message:string, type:string);
presentToast(message:string, type:string, options:object);
presentToast(message:string, type:string, options:object, toberemoved:boolean);
presentToast(message, type:string = "info", options: object = {}, toberemoved: boolean = false) {
	const o = { progressBar:true, closeButton:true, ...options };
	if (this.previousToastID)
		this.toastr.remove(this.previousToastID);
	const t = this.toastr[type](message, "", o);
	if (toberemoved)
		this.previousToastID = t.toastId;
}

async platform() {
	if (this.plt.is("ios") && this.plt.is("cordova"))
		return "ios";
	else if (this.plt.is("android") && this.plt.is("cordova"))
		return "android";
	else
		return "web";
}

isPlatform(a) {
	if (a == "androidios")
		return (this.plt.is("android") || this.plt.is("ios")) && this.plt.is("cordova");
	else if (a == "android")
		return this.plt.is("android") && this.plt.is("cordova");
	else if (a == "ios")
		return this.plt.is("ios") && this.plt.is("cordova");
	else if (a == "web")
		return !((this.plt.is("android") && this.plt.is("cordova")) || (this.plt.is("ios") && this.plt.is("cordova")));
	else
		return false;
}

getMonth(a) {
	if (typeof a == "undefined")
		return "";
	else if (a.indexOf("0101") != -1)
		return "January";
	else if (a.indexOf("0202") != -1)
		return "February";
	else if (a.indexOf("0303") != -1)
		return "March";
	else if (a.indexOf("0404") != -1)
		return "April";
	else if (a.indexOf("0505") != -1)
		return "May";
	else if (a.indexOf("0606") != -1)
		return "June";
	else if (a.indexOf("0707") != -1)
		return "July";
	else if (a.indexOf("0808") != -1)
		return "August";
	else if (a.indexOf("0909") != -1)
		return "September";
	else if (a.indexOf("1010") != -1)
		return "October";
	else if (a.indexOf("1111") != -1)
		return "November";
	else if (a.indexOf("1212") != -1)
		return "December";
	return "";
}

permissions(st) {
	if (st == "public")
		return "Public";
	else if (st == "local")
		return "Local Network";
	else if (st == "hardware")
		return "Hardware";
	else if (st == "admin")
		return "Admin";
	else if (st == "user")
		return "User";
	else if (st == "superadmin")
		return "Super admin";
	else
		return null;
}

colorWord(st, bckgd = true) {
	if (st == "disabled")
		return (bckgd ? "bg-red-100 " : "") + "text-red-800";

	if (st == "public")
		return (bckgd ? "bg-green-100 " : "") + "text-green-800";
	if (st == "local")
		return (bckgd ? "bg-yellow-100 " : "") + "text-yellow-800";
	if (st == "admin" || st == "superadmin")
		return (bckgd ? "bg-yellow-100 " : "") + "text-yellow-800";
	if (st == "user")
		return (bckgd ? "bg-purple-100 " : "") + "text-purple-800";

	if (CategoriesEx[st])
		return (bckgd ? "bg-" + CategoriesEx[st].color + "-100 " : "") + "text-" + CategoriesEx[st].color + "-600";
	if (CategoriesOrg[st])
		return (bckgd ? "bg-" + CategoriesOrg[st].color + "-100 " : "") + "text-" + CategoriesOrg[st].color + "-600";
	if (st == "")
		return (bckgd ? "bg-white " : "") + "text-white";
/*
bg-yellow-100 text-yellow-600
bg-purple-100 text-purple-600
bg-blue-100 text-blue-600
bg-teal-100 text-teal-600
bg-cyan-100 text-cyan-600
bg-orange-100 text-orange-600
bg-lime-100 text-lime-600
bg-white text-white
*/
	return (bckgd ? "bg-gray-100 " : "") + "text-gray-600";
}
 
colorWord3(st) {
	if (CategoriesEx[st])
		return "bg-" + CategoriesEx[st].color + "-600";
	if (CategoriesOrg[st])
		return "bg-" + CategoriesOrg[st].color + "-600";
/*
bg-yellow-600
bg-purple-600
bg-blue-600
bg-teal-600
bg-cyan-600
bg-orange-600
bg-lime-600
*/
	return "bg-white/75";
}

colorPercent(p, limits = [ 80, 50 ]) {
	if (p >= limits[0])
		return "bg-red-600";
	else if (p >= limits[1])
		return "bg-yellow-600";
	else
		return "bg-green-600";
}

formatCount(count) {
	if (count >= 1_000_000) {
		const rounded = (count / 1_000_000).toFixed(2);
		return rounded + "M";
	} else if (count >= 1000) {
		const rounded = (count / 1000).toFixed(1);
		return rounded + "k";
	} else
		return "" + count;
}

torrentDisabled() {
	return this.session?._core_?.security?.includeTorrent === false;
}

async modulesDataPrepare() {
	this.modulesData.length = 0;
	const modules = await this.httpClient.get("/_app_/auth/modules/data").toPromise();
	Object.entries(this.modulesMeta).forEach(([key, value]) => {
		if (this.modulesDefault[key] === undefined)
			this.consolelog(1, "Error: " + key + " not in modulesdefault");
		else if ((this.modulesDefault[key]["web"] === true && this.modulesMeta[key]["web"] !== true) || (this.modulesDefault[key]["web"] !== true && this.modulesMeta[key]["web"] === true))
			this.consolelog(1, "Error: " + key + " discrepancy web flag");
	});
	Object.entries(this.modulesDefault).forEach(([key, value]) => {
		if (this.modulesMeta[key] === undefined) {
			this.consolelog(1, "Error: " + key + " not in modulesmeta");
			return;
		}
		if (value["reservedToFirstUser"] === true && this.session.user.username != this.session._core_.info.name)
			return;
		if (this.session.user.role == "user" && !value["web"])
			return;
		if (this.torrentDisabled() && this.modulesMeta[key]["category"] == "Torrent")
			return;
		value["enabled"] = modules[key]?.enabled ?? value["enabled"] ?? true;
		// ready, setup (never set up, or failed: a click sets it up) or resetting
		value["state"] = this.resetUIModules.includes(key) ? "resetting" : value["resetAllowed"] === true && modules[key]?.["setupDone"] !== true && !this.demo ? "setup" : "ready";
		value["permissions"] = modules[key]?.permissions ?? value["permissions"];
		value["noSuspend"] = modules[key]?.noSuspend === true;
		if (this.session.user.role == "user" && !(value["permissions"].includes("public") || value["permissions"].includes("user")))
			return;
		// Apache2 only lets the first registered user (username is the cloud name) in, not the other admins
		if (value["web"] === true && value["permissions"].includes("superadmin") && this.session.user["username"] != this.session?.["_core_"]?.["info"]?.["name"])
			return;
		if (value["web"] !== true) {
			value["permissions"] = ["admin"];
			value["web"] = false;
			value["enabled"] = true;
		}
		value["alias"] = [...(value["alias"] ?? []), ...(modules[key]?.alias ?? [])];
		if (value["web"]) {
			const ll = value["alias"].length > 0 ? value["alias"][0] : key;
			value["link"] = location.protocol + "//" + location.host + "/m/" + ll;
			value["link2"] = "https://" + ll + "." + (this.session?.["_core_"]?.["info"]?.["name"] ?? "") + ".maxi.cloud";
			if (value["homepage"]) {
				value["link"] += value["homepage"];
				value["link2"] += value["homepage"];
			}
			value["link"] = value["link"].toLowerCase();
			value["link2"] = value["link2"].toLowerCase();
		}
		Object.entries(this.modulesMeta[key]).forEach(([key2, value2]) => {
			value[key2] = value2;
		});
		value["tag"] = this.settings.tags.includes(key) ?? false;
		const items = [
			value["module"],
			value["name"],
			value["title"],
			value["category"],
			...value["keywords"],
			...value["proprietary"],
			...value["alias"],
		].filter(item => item !== "").map(v => v.toLowerCase());
		value["hayStack"] = [...new Set(items)];
		this.modulesData.push(value);
	});
	this.refreshUI.next("modules");
}

async setup2Start() {
	this.session._core_.info.setup = "progress2";
	this.presentToast("First-time setup is under progress...", "warning");
	// Until the first module starts
	this.setupUIProgress = 1;
	this.refreshUI.next("refresh");
	const ret = await this.httpClient.get("/_app_/auth/modules/setup2", {headers:{"content-type": "application/json"}}).toPromise();
	this.consolelog(2, "Auth setup2: ", ret);
}

// Display names of the modules being reset, for the banner
resetUINames() {
	return this.resetUIModules.map(m => this.modulesData.find(data => data.module == m)?.name ?? m).join(", ");
}

modulesDataFindId(m) {
	let ret = 0;
	this.modulesData.forEach((data, index) => {
		if (data["module"] == m)
			ret = index;
	});
	return ret;
}

// Messages from the websocket and from BLE (setup page only)
communicationReceive(st) {
	const data = JSON.parse(st);
	if (data.a === "state")
		appServerReceiveHtml(st, 0);
	else if (data.a === "status")
		this.statusRefresh(data);
	else
		this.communicationEvent.next({ msg:"communication", data:data });
}

// Status of the resets, from reset.sh or from the first-time setup (with its progress), through better-auth
async statusRefresh(data) {
	if (data.state === "running") {
		// Sent at each connection: what runs now. A reset ended while disconnected: its result is in modules/data
		const ended = this.resetUIModules.some(m => !data.modules.includes(m)) || (this.setupUIProgress != 0 && !data.progress);
		this.resetUIModules = data.modules;
		this.setupUIProgress = data.progress;
		this.modulesData.forEach(card => { if (data.modules.includes(card.module)) card.state = "resetting"; });
		if (ended)
			await this.modulesDataPrepare();
	} else if (data.module === "_setup_") {
		this.setupUIProgress = 0;
		if (data.state === "finish") {
			this.session._core_.info.setup = "done2";
			this.presentToast("First-time setup is now complete!", "success", { timeOut:0 });
		} else
			this.presentToast("The first-time setup failed.", "error");
		await this.modulesDataPrepare();
	} else if ([ "start", "finish", "error" ].includes(data.state)) {
		// Not in the list: hidden to this user
		const card = this.modulesData.find(card => card.module == data.module);
		this.resetUIModules = this.resetUIModules.filter(m => m !== data.module);
		if (data.state === "start")
			this.resetUIModules.push(data.module);
		if (data.progress)
			this.setupUIProgress = data.progress;
		if (card) {
			const wasResetting = card.state === "resetting";
			card.state = data.state === "start" ? "resetting" : data.state === "finish" ? "ready" : "setup";
			// Told once: the end can come from the websocket and from the answer of the request
			if (data.state === "finish" && wasResetting && this.setupUIProgress == 0)
				this.presentToast("The module '" + card.name + "' is now ready.", "success");
			else if (data.state === "error" && wasResetting)
				this.presentToast("The setup of the module '" + card.name + "' failed.", "error");
		}
	}
	this.refreshUI.next("refresh");
}

async statsPolling() {
	this.statsData = await this.httpClient.get("/_app_/auth/stats", {headers:{"content-type": "application/json"}}).toPromise();
	this.refreshUI.next("onlySidebar");
}

async statsRss() {
	try {
		return await this.httpClient.get("/_app_/auth/stats-rss", {headers:{"content-type": "application/json"}}).toPromise();
	} catch (e) {
		return [];
	}
}

statsPeriodChange(incDir) {
	if (incDir > 0) {
		if (this.statsPeriod >= 10)
			this.statsPeriod = 30;
		else if (this.statsPeriod >= 5)
			this.statsPeriod = 10;
		else if (this.statsPeriod >= 1)
			this.statsPeriod = 5;
		else
			this.statsPeriod = 1;
	} else {
		if (this.statsPeriod >= 30)
			this.statsPeriod = 10;
		else if (this.statsPeriod >= 10)
			this.statsPeriod = 5;
		else if (this.statsPeriod >= 5)
			this.statsPeriod = 1;
	}
	this.statsStopPolling();
	this.statsStartPolling();
}

statsStartPolling() {
	this.statsPolling();
	this.statsIntervalId = setInterval(async () => { this.statsPolling(); }, 1000 * this.statsPeriod);
}

statsStopPolling() {
	if (this.statsIntervalId)
		clearInterval(this.statsIntervalId);
}

canActivate(route: ActivatedRouteSnapshot, state: RouterStateSnapshot) {
	this.activateUrl = state.url;
	return this.splashDone ? true : this.router.createUrlTree(["/splash"]);
}











// Lowercase words of a text, also split on camel case: "WebSSH2" gives web, ssh2
private searchWords(st): string[] {
	return (st ?? "").replace(/(\p{Ll})(\p{Lu})/gu, "$1 $2").replace(/(\p{Lu})(\p{Lu}\p{Ll})/gu, "$1 $2").toLowerCase().split(/[^\p{L}\p{M}\p{N}]+/u).filter(Boolean);
}

// Score of a token against some texts: exact for a full text or a full word, partial for the beginning of one
private searchField(token, quoted, texts, exact, partial) {
	let score = 0;
	for (const text of texts) {
		const words = this.searchWords(text);
		// Without separators, "home-assistant" and "homeassistant" both find "Home Assistant"
		const full = words.join("");
		if (full === token || words.includes(token))
			return exact;
		if (!quoted && (full.startsWith(token) || words.some(word => word.startsWith(token))))
			score = partial;
	}
	return score;
}

// Relevance of a card, 0 if one of the tokens is not found. Each token counts for its best field: name, title, then keywords
validation(tokens, card, extended) {
	const names = [card.name, card.module, ...(card.alias ?? [])];
	const query = tokens.map(({ token }) => token).join("");
	// The whole search is the name of the app: always first, even before an app with this alias
	let total = [card.name, card.module].some(name => this.searchWords(name).join("") === query) ? 1000 : 0;
	for (const { token, quoted } of tokens) {
		const score = Math.max(
			this.searchField(token, quoted, names, 100, 80),
			this.searchField(token, quoted, [card.title, this.mytranslateMT(card.title)], 60, 50),
			extended ? this.searchField(token, quoted, [...(card.keywords ?? []), ...(card.proprietary ?? [])], 30, 20) : 0,
			extended ? this.searchField(token, quoted, [card.category], 10, 10) : 0,
			// Middle of a name, last because of accidental matches: "ssh" is in "RSSHub"
			!quoted && token.length > 2 && names.some(name => this.searchWords(name).join("").includes(token)) ? 5 : 0
		);
		if (score == 0)
			return 0;
		total += score;
	}
	return total;
}

searchCards(cards, searchTerm, extended) {
	// "quoted text" must match full words
	const tokens = [...searchTerm.matchAll(/"([^"]+)"|(\S+)/g)].map(m => ({
		token: (m[1] ?? m[2]).toLowerCase().replace(/[^\p{L}\p{M}\p{N}]+/gu, ""),
		quoted: m[1] !== undefined
	})).filter(({ token }) => token != "");
	if (!tokens.length)
		return cards;
	else {
		return cards.map(card => ({ card, score: this.validation(tokens, card, extended) }))
			.filter(({ score }) => score > 0)
			.sort((a, b) => b.score - a.score || (b.card.githubStars ?? 0) - (a.card.githubStars ?? 0))
			.map(({ card }) => card);
	}
}

}
