import { Component } from '@angular/core';
import { Global } from '../../env';

@Component({
	selector: 'app-downloadmac',
	templateUrl: './downloadMac.component.html',
	standalone: false
})

export class DownloadMacComponent {
LG(st) { return this.global.mytranslateG(st); }
isOpen: boolean = false;
starred: boolean = false;

constructor(public global: Global) {
}

open() {
	this.isOpen = true;
}

}
