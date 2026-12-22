import { Component } from '@angular/core';
import { Global } from '../../env';

@Component({
	selector: 'app-downloadpi5',
	templateUrl: './downloadPi5.component.html',
	standalone: false
})

export class DownloadPi5Component {
LG(st) { return this.global.mytranslateG(st); }
isOpen: boolean = false;
starred: boolean = false;

constructor(public global: Global) {
}

open() {
	this.isOpen = true;
}

}
