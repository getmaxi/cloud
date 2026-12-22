import { NgModule } from '@angular/core';
import { LongPressDirective } from './longPress/longPress.directive';
import { IonicModule } from '@ionic/angular';
import { JoyrideModule } from 'ngx-joyride';
import { ModernbarComponent } from './modernbar/modernbar.component';
import { FooterComponent } from './footer/footer.component';
import { DownloadMacComponent } from './downloadMac/downloadMac.component';
import { DownloadPi5Component } from './downloadPi5/downloadPi5.component';
import { CommonModule } from '@angular/common';
import { FormsModule } from '@angular/forms';
import { RouterModule } from '@angular/router';

@NgModule({
	declarations: [LongPressDirective, ModernbarComponent, FooterComponent, DownloadMacComponent, DownloadPi5Component],
	exports: [LongPressDirective,ModernbarComponent, FooterComponent, DownloadMacComponent, DownloadPi5Component],
	imports: [IonicModule, CommonModule, JoyrideModule.forRoot(), FormsModule, RouterModule]
})
export class ComponentsModule {}
