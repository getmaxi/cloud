import { Component, ViewChild, ElementRef, ChangeDetectorRef } from '@angular/core';
import { Subscription } from 'rxjs';
import { Global } from '../env';

declare var appInit: any;
declare var appButton: any;
declare var appRefreshScreen: any;
declare var appShutdown: any;
declare var appOtp: any;

@Component({
	selector: 'app-hardware',
	templateUrl: './hardware.page.html',
	standalone: false
})

// Websocket only: past /setup, it always exists and works remotely (BLE is only for /setup without IP)
export class Hardware {
L(st) { return this.global.mytranslate(st); }
@ViewChild("canvasE") canvasE: ElementRef;
eventSub:Subscription;

constructor(public global: Global, private cdr: ChangeDetectorRef) {
	global.refreshUI.subscribe(event => {
		this.cdr.detectChanges();
	});
	this.eventSub = global.communicationEvent.subscribe((event) => {
		if (event.msg == "connection" && global.connectedWS == 2)
			appRefreshScreen();
		this.cdr.detectChanges();
	});
}

async ngAfterViewInit() {
	await appInit("assets/js/app.js", false, true, this.canvasE.nativeElement, this.global.session?._core_, this.global.settings?.lang);
	if (this.global.connectedWS == 2)
		appRefreshScreen();
}

ngOnDestroy() {
	this.eventSub.unsubscribe();
}

button(k, l) {
	appButton(k, l);
}

shutdown() {
	appShutdown();
}

otp() {
	appOtp(this.global.session?.user?.email);
}

}
