import { LightningElement, api } from 'lwc';
import load from '@salesforce/apex/CqMfgLocation.load';

/**
 * Where and when a complaint's product was made, in triage (Lou, 26 Dec 2026). Read only: both should already be set,
 * and a complaint user only sees them. The complaint's own values come first; otherwise what the lot's batch record says,
 * marked "from lot ...". The Manufacturing Location shows only when the CQ.AI Site Scorecard is installed.
 */
export default class CqMfgLocation extends LightningElement {
    @api recordId;
    m;
    error;

    connectedCallback() { this.refresh(); }

    @api async refresh() {
        try { this.m = await load({ complaintId: this.recordId }); this.error = undefined; }
        catch (e) { this.error = (e && e.body && e.body.message) || 'Could not load where and when it was made.'; }
    }

    get ready() { return !!this.m; }
    get showLoc() { return this.m && this.m.locationAvailable; }
    get whereText() { return this.m && this.m.whereName ? this.m.whereName : 'Not recorded'; }
    get whereCls() { return this.m && this.m.whereName ? 'val' : 'val muted'; }
    get whereNote() { return this.m && this.m.whereFromLot ? this.fromLot : ''; }
    get whenText() { return this.m && this.m.whenMade ? this.fmt(this.m.whenMade) : 'Not recorded'; }
    get whenCls() { return this.m && this.m.whenMade ? 'val' : 'val muted'; }
    get whenNote() { return this.m && this.m.whenFromLot ? this.fromLot : ''; }
    get fromLot() {
        return 'From lot ' + this.m.lotName + (this.m.batchName ? ', batch ' + this.m.batchName : '');
    }
    get missing() { return this.m && ((this.showLoc && !this.m.whereName) || !this.m.whenMade); }
    get missingNote() {
        return this.m && this.m.lotName
            ? 'Record it on the batch record for lot ' + this.m.lotName + ', and it will show here.'
            : 'Record it on the lot\'s batch record, and it will show here.';
    }

    fmt(d) {
        return new Date(d + 'T12:00:00Z').toLocaleDateString('en-US', { month: 'short', day: 'numeric', year: 'numeric', timeZone: 'UTC' });
    }
}
