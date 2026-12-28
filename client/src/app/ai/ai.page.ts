import { Component, ChangeDetectorRef, HostListener, OnDestroy } from '@angular/core';
import { Global } from '../env';
import { HttpClient } from '@angular/common/http';

// A credential is identified by the id used in _ai_.json and _core_/ai/aiEngine.inc (e.g. "anthropic" for the API key, "claude" for the subscription, "codex" for ChatGPT)
interface AICredential {
	id: string;
	label: string;
	placeholder: string;
	// Subscription that the AI proxy can route to (aiEngine.inc runs it on the box)
	routed?: boolean;
	// Sign-in with a button (device code) instead of a key to paste
	login?: boolean;
}

interface AIProvider {
	name: string;
	apikey?: AICredential;
	subscription?: AICredential;
}

@Component({
	selector: 'app-ai',
	templateUrl: './ai.page.html',
	standalone: false
})

export class AI implements OnDestroy {
L(st) { return this.global.mytranslate(st); }
LMT(st) { return this.global.mytranslateMT(st); }
LMD(st) { return this.global.mytranslateMD(st); }
tabs = ["keys", "routing"];
activeTab = "keys";
providers: AIProvider[] = [
	{ name:"Anthropic (Claude)", apikey:{ id:"anthropic", label:"Anthropic API", placeholder:"sk-ant-api..." }, subscription:{ id:"claude", label:"Claude Pro / Max", placeholder:"sk-ant-oat...", routed:true } },
	{ name:"OpenAI (ChatGPT)", apikey:{ id:"openai", label:"OpenAI API", placeholder:"sk-proj-..." }, subscription:{ id:"codex", label:"ChatGPT Plus / Pro (Codex)", placeholder:"", routed:true, login:true } },
	{ name:"Google Gemini", apikey:{ id:"gemini", label:"Gemini API", placeholder:"AIza..." } },
	{ name:"Mistral", apikey:{ id:"mistral", label:"Mistral API", placeholder:"..." } },
	{ name:"xAI Grok", apikey:{ id:"xai", label:"xAI API", placeholder:"xai-..." } },
	{ name:"DeepSeek", apikey:{ id:"deepseek", label:"DeepSeek API", placeholder:"sk-..." } }
];
keys: Record<string, string> = {};
// Credentials shown in clear (eye button)
show: Record<string, boolean> = {};
routing: Record<string, string> = {};
// Provider of "Apply to all modules", only copied into routing
allRoute = "maxi";
remaining = "";
dSave: boolean = true;
// Sign-in of the ChatGPT subscription: status none, starting, pending (url and code to show), success or error
codex: any = { status:"none" };
codexTimer: any = null;
destroyed = false;
// Info overlay of a module or a text (same as in the controls page)
info = null;
infoEl = null;
hoverDevice = window.matchMedia("(hover: hover)").matches;

constructor(public global: Global, private cdr: ChangeDetectorRef, private httpClient: HttpClient) {
	global.refreshUI.subscribe(event => {
		this.cdr.detectChanges();
	});
	this.load();
	// A sign-in can be in progress (page reloaded when coming back from the link)
	this.codexCall("status");
}

ngOnDestroy() {
	this.destroyed = true;
	clearTimeout(this.codexTimer);
}

@HostListener("document:keydown", ["$event"]) handleKeyboardEvent(event: KeyboardEvent) {
	const i = this.tabs.indexOf(this.activeTab);
	if (event.ctrlKey && (event.key == '~' || (event.shiftKey && event.keyCode == 192) || event.keyCode == 37 || event.keyCode == 40))
		this.tabSet(this.tabs[(i - 1 + this.tabs.length) % this.tabs.length]);
	else if (event.ctrlKey && (event.key == '`' || event.keyCode == 192 || event.keyCode == 38 || event.keyCode == 39))
		this.tabSet(this.tabs[(i + 1) % this.tabs.length]);
	if (event.key === "Escape")
		this.closeInfo();
}

@HostListener("document:click") @HostListener("window:scroll") @HostListener("window:resize") closeInfo() {
	this.info = null;
	this.infoEl = null;
}

// Info overlay is fixed, placed below the icon or above when no room
showInfo(event:Event, card, text = "") {
	const el = event.currentTarget as HTMLElement;
	const r = el.getBoundingClientRect();
	const w = Math.min(320, window.innerWidth - 16);
	const x = Math.min(Math.max(8, r.left + r.width / 2 - w / 2), window.innerWidth - w - 8);
	const below = r.bottom + 200 < window.innerHeight;
	this.info = { card:card, text:text, w:w, x:x, top:below ? r.bottom + 8 : null, bottom:below ? null : window.innerHeight - r.top + 8 };
	this.infoEl = el;
}

// Touch: tap toggles. Mouse: hover shows
clickInfo(event:Event, card, text = "") {
	event.stopPropagation();
	if (this.infoEl === event.currentTarget && !this.hoverDevice)
		this.closeInfo();
	else
		this.showInfo(event, card, text);
}

hoverInfo(event:Event, card, text = "") {
	if (this.hoverDevice)
		this.showInfo(event, card, text);
}

leaveInfo() {
	if (this.hoverDevice)
		this.closeInfo();
}

// Data of a tab loaded when it is first shown
tabSet(id: string) {
	this.activeTab = id;
	this.closeInfo();
}

// Modules prepared by Global.modulesDataPrepare() that can be routed through the AI proxy
aiModules() {
	return this.global.modulesData.filter(m => m.aiProxy === true);
}

// Routes of a module: mAxI.cloud, then the API keys and the subscriptions the AI proxy runs (Claude, Codex) that have a key
routes() {
	const ids = [...this.providers.filter(p => p.apikey).map(p => p.apikey.id), ...this.providers.filter(p => p.subscription?.routed).map(p => p.subscription.id)];
	return ["maxi", ...ids.filter(id => this.proxyAvailable(id))];
}

// Name of a route in the menus
routeLabel(id: string) {
	const subscription = this.providers.find(p => p.subscription?.id == id)?.subscription;
	return id == "maxi" ? "mAxI cloud" : subscription ? subscription.label : this.providers.find(p => p.apikey?.id == id)?.name ?? id;
}

// mAxI.cloud needs no key, the others are only selectable once a key is set
proxyAvailable(id: string) {
	return id == "maxi" || (this.keys[id] ?? "") != "";
}

// At least one provider of the user's own keys is usable
hasKeys() {
	return this.routes().length > 1;
}

applyAll() {
	this.aiModules().forEach(m => this.routing[m.module] = this.allRoute);
	this.dSave = false;
}

routeOf(m) {
	const r = this.routing[m.module];
	return this.routes().includes(r) ? r : "maxi";
}

async load() {
	try {
		const ret = await this.httpClient.get("/_app_/auth/settings/ai", { headers:{ "content-type": "application/json" } }).toPromise();
		this.global.consolelog(2, "Auth settings/ai: ", ret);
		this.keys = ret?.["keys"] ?? {};
		this.routing = ret?.["routing"] ?? {};
		this.remaining = ret?.["remaining"] ?? "";
	} catch(e) {}
}

// action: start, status, cancel or disconnect. While the code is pending, the status is asked every 2 seconds
async codexCall(action: string) {
	clearTimeout(this.codexTimer);
	const wasPending = this.codex.status == "pending";
	if (action == "start")
		this.codex = { status:"starting" };
	let ret: any = null;
	try {
		ret = await this.httpClient.post("/_app_/auth/settings/ai-codex", JSON.stringify({ action }), { headers:{ "content-type": "application/json" } }).toPromise();
	} catch(e) {}
	if (this.destroyed)
		return;
	if (ret == null) {
		// Network cut during the sign-in: ask again
		if (action == "status" && wasPending)
			this.codexTimer = setTimeout(() => this.codexCall("status"), 2000);
		else if (action != "status") {
			this.codex = { status:"none" };
			this.global.presentToast(this.L("The connection to ChatGPT failed."), "error");
		}
		return;
	}
	// Error of an old sign-in, when the page is opened
	if (action == "status" && !wasPending && ret.status == "error")
		ret.status = "none";
	this.codex = ret;
	if (typeof ret.key === "string")
		this.keys["codex"] = ret.key;
	if (ret.status == "pending")
		this.codexTimer = setTimeout(() => this.codexCall("status"), 2000);
	else if (wasPending && ret.status == "success")
		this.global.presentToast(this.L("ChatGPT is connected."));
	else if ((wasPending || action != "status") && ret.status == "error")
		this.global.presentToast(this.L("The connection to ChatGPT failed."), "error");
	this.cdr.detectChanges();
}

async codexCopy() {
	try {
		await navigator.clipboard.writeText(this.codex.code);
		this.global.presentToast(this.L("Code copied to clipboard"));
	} catch(e) {}
}

async save() {
	const routing = {};
	this.aiModules().forEach(m => routing[m.module] = this.routeOf(m));
	const data = { keys:this.keys, routing };
	try {
		const ret = await this.httpClient.post("/_app_/auth/settings/ai-save", JSON.stringify(data), { headers:{ "content-type": "application/json" } }).toPromise();
		this.global.consolelog(2, "Auth settings/ai-save: ", ret);
		if (ret?.["status"] == "success") {
			this.routing = routing;
			this.dSave = true;
			this.global.presentToast(this.L("AI settings have been saved."));
		} else
			this.global.presentToast(this.L("AI settings could not be saved."), "error");
	} catch(e) {
		this.global.presentToast(this.L("AI settings could not be saved."), "error");
	}
}

}
