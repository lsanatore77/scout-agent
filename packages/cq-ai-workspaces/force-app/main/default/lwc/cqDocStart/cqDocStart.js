import { LightningElement } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import searchCurrent from '@salesforce/apex/CqDocRevise.search';

const msg = (e) => (e && e.body && e.body.message) || (e && e.message) || 'Something went wrong.';

/**
 * Start a Document (c-cq-doc-start): the first step of document control (Lou, 6 Dec 2026: creating and revising are chosen from
 * Quality Home, never from the inbox). Three choices: New Document, Revise a Document, Build a Template. A new draft opens its
 * workspace here; closing it goes to the Document Inbox.
 */
export default class CqDocStart extends NavigationMixin(LightningElement) {
    creating = false; templating = false; picking = false; reviseId = ''; reviewId = '';
    q = ''; found = []; error = ''; _timer;

    get choosing() { return !this.creating && !this.templating && !this.picking && !this.reviseId && !this.reviewId; }
    get revising() { return !!this.reviseId; }
    get reviewing() { return !!this.reviewId; }
    get hasFound() { return this.found.length > 0; }

    handleNew() { this.creating = true; }
    handleTemplate() { this.templating = true; }
    handleBack() { this.creating = false; this.templating = false; this.reviseId = ''; }

    handleRevise() { this.picking = true; this.q = ''; this.runSearch(); }
    handlePickBack() { this.picking = false; }
    handleQ(event) {
        this.q = event.target.value;
        clearTimeout(this._timer);
        this._timer = setTimeout(() => this.runSearch(), 300);
    }
    runSearch() {
        searchCurrent({ text: this.q }).then((f) => { this.found = f.map((x) => ({ ...x, off: !!x.why, line: [x.title, x.category].filter((y) => y).join(' · ') })); this.error = ''; })
            .catch((e) => { this.error = msg(e); });
    }
    handleStartRevise(event) { this.reviseId = event.currentTarget.dataset.id; this.picking = false; }

    /** A draft was just made: open its workspace so the file is the first thing seen. */
    handleCreated(event) { this.creating = false; this.templating = false; this.reviseId = ''; this.reviewId = event.detail.id; }
    handleCloseReview() { this.reviewId = ''; this.handleInbox(); }
    handleInbox() { this[NavigationMixin.Navigate]({ type: 'standard__navItemPage', attributes: { apiName: 'Triage_Inbox' }, state: { c__view: 'mine', c__process: 'doc' } }); }
}
