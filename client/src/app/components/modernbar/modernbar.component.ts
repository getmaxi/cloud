import { Component, ViewChild, ElementRef, ChangeDetectorRef, HostListener, Input } from '@angular/core';
import { ActivatedRoute } from '@angular/router';
import { takeUntilDestroyed } from '@angular/core/rxjs-interop';
import { NavigationEnd, Router } from '@angular/router';
import { Categories, CategoriesOrg } from '../../myinterface';
import { Global } from '../../env';

@Component({
	selector: 'app-modernbar',
	templateUrl: './modernbar.component.html',
	standalone: false
})

export class ModernbarComponent {
LG(st) { return this.global.mytranslateG(st); }
LMT(st) { return this.global.mytranslateMT(st); }
@Input() PreBuyExperience = false;
showSidebar: boolean = false;
// List of the tagged apps in the sidebar, each page has its own modernbar
showTags = localStorage.getItem("showTags") !== "0";
@ViewChild("searchTermE") searchTermE: ElementRef;
private documentClickListener: (() => void) | null = null;
cards = this.global.modulesData;
category: string = "All";
showUserMenu = false;
showDemoMenu = false;
searchedCards = [];
CategoriesOrgO = Object.values(CategoriesOrg);
showMenuCategories = false;
searchTerm: string = "";
categoriesTitle = "";
categoriesAppCount = 0;
categoriesAppStars = 0;
showRss = false;
rssList = null;

constructor(public global: Global, private cdr: ChangeDetectorRef, private route: ActivatedRoute, private router: Router) {
	this.showMenuCategories = false;
	this.router.events.pipe(takeUntilDestroyed()).subscribe(event => {
		if (event instanceof NavigationEnd) {
			this.searchTerm = "";
			this.showSidebar = false;
			this.showMenuCategories = false;
			this.showUserMenu = false;
			this.showDemoMenu = false;
			this.cdr.markForCheck();
		}
	});
	this.route.queryParams.subscribe((params) => { this.paramInit(params); } );
}

ngOnDestroy() {
	if (this.documentClickListener) {
		this.documentClickListener();
		this.documentClickListener = null;
	}
}

paramInit(params) {
	let CategoriesVisibleAll = true;
	let CategoriesVisible = [];
	if (params["category"]) {
		if (CategoriesOrg[params["category"]]) {
			CategoriesVisible = CategoriesOrg[params["category"]].categories;
			CategoriesVisibleAll = false;
		}
		if (Categories[params["category"]]) {
			CategoriesVisible = [params["category"]];
			CategoriesVisibleAll = false;
		}
	}
	if (CategoriesVisibleAll) {
		this.categoriesTitle = "";
		this.categoriesAppCount = Object.values(this.cards).length;
		this.categoriesAppStars = Object.values(this.cards).reduce((sum, card) => { return sum + (card["githubStars"] ?? 0); }, 0);
	} else {
		this.categoriesTitle = params["category"];
		this.categoriesAppCount = Object.values(this.cards).filter(({ category }) => CategoriesVisible.includes(category)).length
		this.categoriesAppStars = Object.values(this.cards).filter(({ category }) => CategoriesVisible.includes(category)).reduce((sum, card) => { return sum + (card["githubStars"] ?? 0); }, 0);
	}
}

refresh() {
	this.cdr.detectChanges();
}

toggleUserMenu() {
	this.showUserMenu = !this.showUserMenu;
}

getInitials() {
	const st = this.global.session?.user?.name ?? "";
	const nameParts = st.trim().split(" ");
	const initials = nameParts.map(name => name.charAt(0)).join("").toUpperCase();
	return initials;
}

private lastCtrlFPressTimestamp: number = 0;
@HostListener("document:keydown", ["$event"]) handleKeyboardEvent(event: KeyboardEvent) {
	const isCtrlF = (event.ctrlKey || event.metaKey) && event.key === "f";
	if (isCtrlF && this.PreBuyExperience == false) {
		const currentTime = Date.now();
		const timeDifference = currentTime - this.lastCtrlFPressTimestamp;
		if (timeDifference < 5000) {
			this.lastCtrlFPressTimestamp = 0;
			this.global.dismissToast();
			this.searchTermE.nativeElement.blur();
			return;
		} else {
			this.lastCtrlFPressTimestamp = currentTime;
			event.preventDefault();
			this.searchTermE.nativeElement.focus();
			this.global.presentToast("Type Ctrl-F a second time for the browser search", "info", {} , true);
		}
	}
}

searchCards() {
	this.searchedCards = this.global.searchCards(this.cards, this.searchTerm, true);
}

// RSS per module, fetched only when the list is opened
async rssToggle() {
	this.showRss = !this.showRss;
	if (!this.showRss)
		return;
	this.rssList = null;
	this.rssList = await this.global.statsRss();
	this.cdr.markForCheck();
}

rssName(m) {
	return this.cards.find(card => card.module == m)?.name ?? m;
}

searchEnter() {
	if (this.searchedCards.length == 1)
		this.router.navigate(["/app"], { queryParams: { name: this.searchedCards[0].module } });
}

tagsToggle() {
	this.showTags = !this.showTags;
	localStorage.setItem("showTags", this.showTags ? "1" : "0");
}

tag(m) {
	this.cards[this.global.modulesDataFindId(m)]["tag"] = !this.cards[this.global.modulesDataFindId(m)]["tag"];
	this.global.settings.tags = this.cards.filter(card => card.tag === true).map(card => card.module);//.join("|");
	this.global.settingsSave();
}

}
