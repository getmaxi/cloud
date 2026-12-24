import { Component, ChangeDetectorRef, HostListener } from '@angular/core';
import { Global } from '../env';
import { HttpClient } from '@angular/common/http';

// A credential is identified by the id used in _ai_.json and _core_/ai/aiEngine.inc (e.g. "anthropic" for the API key, "claude" for the subscription, "codex" for ChatGPT)
interface AICredential {
	id: string;
	label: string;
	placeholder: string;
	// Subscription that the AI proxy can route to (aiEngine.inc runs it on the box)
	routed?: boolean;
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

export class AI {
L(st) { return this.global.mytranslate(st); }
LMT(st) { return this.global.mytranslateMT(st); }
tabs = ["keys", "routing"];
activeTab = "keys";
providers: AIProvider[] = [
	{ name:"Anthropic (Claude)", apikey:{ id:"anthropic", label:"Anthropic API", placeholder:"sk-ant-api..." }, subscription:{ id:"claude", label:"Claude Pro / Max", placeholder:"sk-ant-oat...", routed:true } },
	{ name:"OpenAI (ChatGPT)", apikey:{ id:"openai", label:"OpenAI API", placeholder:"sk-proj-..." }, subscription:{ id:"codex", label:"ChatGPT Plus / Pro (Codex)", placeholder:"base64 -w0 ~/.codex/auth.json", routed:true } },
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

constructor(public global: Global, private cdr: ChangeDetectorRef, private httpClient: HttpClient) {
	global.refreshUI.subscribe(event => {
		this.cdr.detectChanges();
	});
	this.load();
}

@HostListener("document:keydown", ["$event"]) handleKeyboardEvent(event: KeyboardEvent) {
	const i = this.tabs.indexOf(this.activeTab);
	if (event.ctrlKey && (event.key == '~' || (event.shiftKey && event.keyCode == 192) || event.keyCode == 37 || event.keyCode == 40))
		this.tabSet(this.tabs[(i - 1 + this.tabs.length) % this.tabs.length]);
	else if (event.ctrlKey && (event.key == '`' || event.keyCode == 192 || event.keyCode == 38 || event.keyCode == 39))
		this.tabSet(this.tabs[(i + 1) % this.tabs.length]);
}

// Data of a tab loaded when it is first shown
tabSet(id: string) {
	this.activeTab = id;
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
