import { Component, ViewChild, ElementRef, HostListener, ChangeDetectorRef } from '@angular/core';
import { ActivatedRoute } from '@angular/router';
import { Global } from '../env';
import { HttpClient } from '@angular/common/http';

@Component({
	selector: 'app-controls',
	templateUrl: './controls.page.html',
	standalone: false
})

export class Controls {
L(st) { return this.global.mytranslate(st); }
LMT(st) { return this.global.mytranslateMT(st); }
LMD(st) { return this.global.mytranslateMD(st); }
@ViewChild("searchTermE") searchTermE: ElementRef;
modules;
cards;
cardsOrig;
filteredCards;
searchTerm: string = "";
sortProperty: string = "title";
sortDirection = { title:"asc", name:"asc", hits:"asc", access:"asc", bNoSuspend:"asc" };
// Access levels, from the narrowest: each one also lets in the ones above (admin always has access to an enabled module)
accessLevels = [
	{ value:"superadmin", label:"Super admin only (first registered)" },
	{ value:"admin", label:"Visitors with role admin" },
	{ value:"user", label:"Visitors with role user" },
	{ value:"public", label:"Any visitor" },
	{ value:"disabled", label:"Disabled" }
];
// Sort order: superadmin > admin > user > public > disabled
accessRank = { disabled:0, public:1, user:2, admin:3, superadmin:4 };
dResetSave: boolean = true;
stats;
localAllModules;
info = null;
infoEl = null;
hoverDevice = window.matchMedia("(hover: hover)").matches;

constructor(public global: Global, private cdr: ChangeDetectorRef, private httpClient: HttpClient, private route: ActivatedRoute) {
	this.route.queryParams.subscribe((params) => {
		if (params["search"]) {
			this.searchTerm = params?.["search"];
			setTimeout(() => {
				this.getData();
			}, 1);
		}
	});

	global.refreshUI.subscribe(event => {
		if (event === "modules")
			this.getData();
	});
	// Stored before the access drop-down: bDisabled, bPublic, bUser columns
	const data1 = localStorage.getItem("sortPropertyControls");
	if (data1 && data1 in this.sortDirection)
		this.sortProperty = data1;
	const data2 = localStorage.getItem("sortDirectionControls");
	if (data2)
		this.sortDirection = { ...this.sortDirection, ...JSON.parse(data2) };
	this.getData();
}

private lastCtrlFPressTimestamp: number = 0;
@HostListener("document:keydown", ["$event"]) handleKeyboardEvent(event: KeyboardEvent) {
	const isCtrlF = (event.ctrlKey || event.metaKey) && event.key === "f";
	if (isCtrlF) {
		const currentTime = Date.now();
		const timeDifference = currentTime - this.lastCtrlFPressTimestamp;
		if (timeDifference < 5000) {
			this.lastCtrlFPressTimestamp = 0;
			this.searchTermE.nativeElement.blur();
			return;
		} else {
			this.lastCtrlFPressTimestamp = currentTime;
			event.preventDefault();
			this.searchTermE.nativeElement.focus();
			this.global.presentToast("Type Ctrl-F a second time for the browser search");
		}
	}
	if (event.key === "Escape")
		this.closeInfo();
}

// Keep the overlay while clicking (sorting) the hovered header
@HostListener("document:click", ["$event"]) documentClick(event:Event) {
	if (!this.infoEl?.contains(event.target as Node))
		this.closeInfo();
}

@HostListener("window:scroll") @HostListener("window:resize") closeInfo() {
	this.info = null;
	this.infoEl = null;
}

// Info overlay is fixed (the table container clips), placed below the icon or above when no room
showInfo(event:Event, card, text = "") {
	const el = event.currentTarget as HTMLElement;
	const r = el.getBoundingClientRect();
	const w = Math.min(card ? 320 : 256, window.innerWidth - 16);
	const x = Math.min(Math.max(8, r.left + r.width / 2 - w / 2), window.innerWidth - w - 8);
	const below = r.bottom + 200 < window.innerHeight;
	this.info = { card:card, text:text, w:w, x:x, top:below ? r.bottom + 8 : null, bottom:below ? null : window.innerHeight - r.top + 8 };
	this.infoEl = el;
}

// Touch: tap toggles and must not sort the column. Mouse: hover shows, header click sorts
clickInfo(event:Event, card, text = "") {
	if (this.hoverDevice && !card)
		return;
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

compare(i, j) {
	return this.cards[i]["access"] == this.cardsOrig[j]["access"] && this.cards[i]["bNoSuspend"] == this.cardsOrig[j]["bNoSuspend"];
}

compareAll() {
	let ret = true;
	for (let i = 0; i < this.cards.length; i++) {
		const j = this.cardsOrig.findIndex(c => c.module == this.cards[i].module);
		if (this.compare(i, j) == false)
			ret = false;
	}
	return ret;
}

updatePerm() {
	this.dResetSave = this.compareAll();
}

accessForbidden(card, value) {
	return (value == "disabled" && card["enabledUnalterable"]) || (value == "public" && card["permissionsPublicForbidden"]);
}

async save() {
	for (let i = 0; i < this.cards.length; i++){
		const j = this.cardsOrig.findIndex(c => c.module == this.cards[i].module);
		if (this.compare(i, j) == false) {
			const module = this.cards[i]["module"];
			if (this.modules[module] === undefined)
				this.modules[module] = {};
			const access = this.cards[i]["access"];
			if (access == "disabled") {
				this.modules[module]["enabled"] = false;
				delete this.modules[module]["permissions"];
			} else {
				delete this.modules[module]["enabled"];
				this.modules[module]["permissions"] = [];
				if (access != "admin")
					this.modules[module]["permissions"].push(access);
				if (this.cards[i]["bLocal"])
					this.modules[module]["permissions"].push("local");
				if (this.cards[i]["bHardware"])
					this.modules[module]["permissions"].push("hardware");
			}
			if (this.cards[i]["suspendable"])
				this.modules[module]["noSuspend"] = this.cards[i]["bNoSuspend"];
		}
	}
	const ret = await this.httpClient.post("/_app_/auth/module/controls", JSON.stringify(this.modules), {headers:{"content-type": "application/json"}}).toPromise();
	this.global.consolelog(2, "Auth modules-permissions: ", ret);
	this.dResetSave = true;
	await this.global.modulesDataPrepare();
	this.getData();
}

async getData(force = false) {
	if (!this.stats || force) {
		this.stats = await this.httpClient.post("/_app_/auth/module/stats", JSON.stringify({ all:true }), {headers:{"content-type": "application/json"}}).toPromise();
		this.global.consolelog(2, "Auth module-stats: ", this.stats);
	}
	if (this.global.modulesData.length == 0)
		return;
	this.modules = this.global.session?.["modules"] ?? {};
	this.cards = [];
	Object.entries(this.global.modulesDefault).forEach(([key, value]) => {
		if (value["web"] === true) {
			value["module"] = this.global.modulesMeta[key]["module"];
			value["title"] = this.global.modulesMeta[key]["title"];
			value["name"] = this.global.modulesMeta[key]["name"];
			value["description"] = this.global.modulesMeta[key]["description"];
			value["alias"] = [...(value["alias"] ?? []), ...(this.modules[key]?.alias ?? [])];
			const ll = value["alias"].length > 0 ? value["alias"][0] : key;
			value["link"] = (location.protocol + "//" + location.host + "/m/" + ll).toLowerCase();
			value["enabled"] = this.modules[key]?.enabled ?? value["enabled"] ?? true;
			value["permissions"] = this.modules[key]?.permissions ?? value["permissions"];
			const perms = value["permissions"] ?? [];
			value["bLocal"] = perms.includes("local");
			value["bHardware"] = perms.includes("hardware");
			value["access"] = value["enabled"] == false ? "disabled" : perms.includes("public") ? "public" : perms.includes("user") ? "user" : perms.includes("superadmin") ? "superadmin" : "admin";
			// Services stopped or container suspended when idle (no suspendNever), unless the user's noSuspend (background work)
			// or the DNS filter of Settings (kept running by better-auth)
			value["suspendable"] = value["suspendNever"] !== true && (value["container"] !== undefined || (value["services"]?.length ?? 0) > 0);
			value["bNoSuspend"] = this.modules[key]?.noSuspend ?? false;
			value["dnsKept"] = this.global.session?._core_?.dns === key;
			value["hits"] = this.stats?.[key]?.hits ?? 0;
			this.cards.push(value);
		}
	});
	this.cards.sort((a, b) => {
		return a["title"].localeCompare(b["title"]);
	});
	this.cardsOrig = structuredClone(this.cards);
	this.dResetSave = true;
	this.filterCards();
}

validation(input, isFinalized, tokens, keywords) {
	return tokens.every((token, index) => {
		const isLastToken = index === tokens.length - 1;
		const isQuoted = input.includes(`"${token}"`);
		return keywords.some(kw => {
			if (isQuoted || !isLastToken || isFinalized)
				return kw === token || kw.split(" ").some(word => word === token);
			return kw.split(" ").some(word => word.startsWith(token));
		});
	});
}

filterCards(typing = false) {
	const input = this.searchTerm.toLowerCase();
	if (!input.trim())
		this.filteredCards = this.cards;
	else {
		const isFinalized = input.endsWith(" ");
		const tokens = [...input.toLowerCase().matchAll(/"([^"]+)"|(\S+)/g)].map(m => m[1] || m[2]);
		this.filteredCards = this.cards.filter(card => {
			return this.validation(input, isFinalized, tokens, card.hayStack);
		});
	}
	this.sortCards();
	if (this.searchTerm != "" && this.searchTermE)
		this.searchTermE.nativeElement.focus();
}

async updateHits() {
	this.global.presentToast("Data is being refreshed. Please wait...", "info", {}, true);
	const ret = await this.httpClient.get("/_app_/auth/refresh", {headers:{"content-type": "application/json"}}).toPromise();
	this.global.consolelog(2, "Auth Refresh: ", ret);
	await this.global.sleepms(3000);
	await this.getData(true);
	this.global.presentToast("Data has been refreshed.", "success");
}

sortCards() {
	this.filteredCards.sort((a, b) => {
		if (this.sortProperty == "hits")
			return (a["hits"] - b["hits"]) * (this.sortDirection[this.sortProperty] === "asc" ? 1 : -1);
		else if (this.sortProperty == "bNoSuspend")
			return ((b["bNoSuspend"] ? 1 : 0) - (a["bNoSuspend"] ? 1 : 0) || (b["suspendable"] ? 1 : 0) - (a["suspendable"] ? 1 : 0)) * (this.sortDirection[this.sortProperty] === "asc" ? 1 : -1);
		else if (this.sortProperty == "access")
			return (this.accessRank[b["access"]] - this.accessRank[a["access"]] || a["title"].localeCompare(b["title"])) * (this.sortDirection[this.sortProperty] === "asc" ? 1 : -1);
		else {
			const aValue = a[this.sortProperty];
			const bValue = b[this.sortProperty];
			return this.sortDirection[this.sortProperty] === "asc" ? aValue.localeCompare(bValue) : bValue.localeCompare(aValue);
		}
	});
}

toggleSortDirection(p) {
	this.sortProperty = p;
	this.sortDirection[this.sortProperty] = this.sortDirection[this.sortProperty] === "asc" ? "desc" : "asc";
	this.sortCards();
	localStorage.setItem("sortPropertyControls", this.sortProperty);
	localStorage.setItem("sortDirectionControls", JSON.stringify(this.sortDirection));
}

}
