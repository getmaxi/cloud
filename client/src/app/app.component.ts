import { Component, HostListener, NgZone } from '@angular/core';

@Component({
	selector: 'app-root',
	templateUrl: 'app.component.html',
	standalone: false
})

export class AppComponent {
constructor(private zone: NgZone) { }

// Escape leaves the focused field or button, so its focus style is removed
// keyup too: when a drop-down list is open, the browser uses the keydown to close it and the page only gets the keyup
@HostListener("document:keydown.escape") @HostListener("document:keyup.escape") handleEscape() {
	(document.activeElement as HTMLElement)?.blur();
}

// Same when a drop-down list closes: option picked, Escape, click elsewhere... No event tells it reliably, so look while the list is open
// Arrow keys on a closed list keep the focus. Browsers without :open keep their normal behavior
private selectTimer:any = null;
@HostListener("document:mousedown") @HostListener("document:click") @HostListener("document:keydown") watchSelect() {
	if (this.selectTimer || !CSS.supports("selector(:open)"))
		return;
	let select:HTMLElement | null = null;
	this.zone.runOutsideAngular(() => this.selectTimer = setInterval(() => {
		const open = document.querySelector<HTMLElement>("select:open");
		if (open) {
			select = open;
			return;
		}
		clearInterval(this.selectTimer);
		this.selectTimer = null;
		if (select === document.activeElement)
			select?.blur();
	}, 50));
}

}
