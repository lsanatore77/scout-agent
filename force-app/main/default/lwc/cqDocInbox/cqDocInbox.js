import { LightningElement } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import load from '@salesforce/apex/CqDocInbox.load';
import searchCurrent from '@salesforce/apex/CqDocRevise.search';

const msg = (e) => (e && e.body && e.body.message) || (e && e.message) || 'Something went wrong.';

/**
 * Document Inbox (c-cq-doc-inbox): what is waiting on the person (approvals, drafts) and New Document, the first step of
 * document control. New Document opens inside this page (c-cq-doc-new) so one tab holds both.
 */
export default class CqDocInbox extends NavigationMixin(LightningElement) {
    data; loading = true; error = ''; creating = false; templating = false; reviewId = '';
    picking = false; reviseId = ''; q = ''; found = []; searching = false; _timer;

    connectedCallback() { this.refresh(); }
    refresh() {
        this.loading = true; this.error = '';
        load().then((d) => { this.data = d; }).catch((e) => { this.error = msg(e); }).finally(() => { this.loading = false; });
    }

    rows(list, ask) {
        return (list || []).map((r) => ({
            ...r, url: '/' + r.id, age: this.ago(r.since),
            thumb: r.versionId ? '/sfc/servlet.shepherd/version/renditionDownload?rendition=SVGZ&versionId=' + r.versionId + '&operationContext=CHATTER&page=0' : '',
            line: [r.title, r.category, r.status + (r.approvalStatus ? ' · ' + r.approvalStatus : '')].filter((x) => x).join(' · '),
            what: ask ? r.what || 'Approval' : r.what
        }));
    }
    get approvals() { return this.rows(this.data && this.data.approvals, true); }
    get drafts() { return this.rows(this.data && this.data.drafts, false); }
    get reviews() { return this.rows(this.data && this.data.reviews, true); }
    get reviewCount() { return this.reviews.length; }
    get hasReviews() { return this.reviewCount > 0; }
    get approvalCount() { return this.approvals.length; }
    get draftCount() { return this.drafts.length; }
    get hasApprovals() { return this.approvalCount > 0; }
    get hasDrafts() { return this.draftCount > 0; }

    ago(d) {
        if (!d) { return ''; }
        const mins = Math.max(0, Math.round((Date.now() - new Date(d).getTime()) / 60000));
        if (mins < 60) { return mins + ' min ago'; }
        if (mins < 1440) { return Math.round(mins / 60) + ' h ago'; }
        return Math.round(mins / 1440) + ' d ago';
    }

    /** The page image is not ready (Salesforce makes it the first time a file is opened) or the file has none: show the empty frame. */
    handleThumbError(event) { event.target.style.display = 'none'; }

    handleNew() { this.creating = true; }
    handleBack() { this.creating = false; this.templating = false; this.reviseId = ''; this.refresh(); }
    // Build a Template (Lou, 3 Dec 2026, board 42)
    handleTemplate() { this.templating = true; }

    // ---- Revise a Document (Lou, 3 Dec 2026): pick a Current document; New Document opens filled in from it
    handleRevise() { this.picking = true; this.q = ''; this.runSearch(); }
    handlePickBack() { this.picking = false; }
    handleQ(event) {
        this.q = event.target.value;
        clearTimeout(this._timer);
        this._timer = setTimeout(() => this.runSearch(), 300);
    }
    runSearch() {
        this.searching = true;
        searchCurrent({ text: this.q }).then((f) => { this.found = f.map((x) => ({ ...x, off: !!x.why, line: [x.title, x.category].filter((y) => y).join(' \u00b7 ') })); this.error = ''; })
            .catch((e) => { this.error = msg(e); }).finally(() => { this.searching = false; });
    }
    get hasFound() { return this.found.length > 0; }
    handleStartRevise(event) { this.reviseId = event.currentTarget.dataset.id; this.picking = false; }
    get revising() { return !!this.reviseId; }
    /** A draft was just made: open its workspace so the file is the first thing seen (Lou, 3 Dec 2026). */
    handleCreated(event) { this.creating = false; this.templating = false; this.reviseId = ''; this.reviewId = event.detail.id; }
    get reviewing() { return !!this.reviewId; }
    get listing() { return !this.creating && !this.templating && !this.reviewId && !this.picking && !this.reviseId; }
    handleOpen(event) {
        event.preventDefault();
        this.reviewId = event.currentTarget.dataset.id;
    }
    handleCloseReview() { this.reviewId = ''; this.refresh(); }
}
