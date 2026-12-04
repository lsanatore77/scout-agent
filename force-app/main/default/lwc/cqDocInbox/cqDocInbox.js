import { LightningElement } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import load from '@salesforce/apex/CqDocInbox.load';

const msg = (e) => (e && e.body && e.body.message) || (e && e.message) || 'Something went wrong.';

/**
 * Document Inbox (c-cq-doc-inbox): what is waiting on the person (approvals, drafts) and New Document, the first step of
 * document control. New Document opens inside this page (c-cq-doc-new) so one tab holds both.
 */
export default class CqDocInbox extends NavigationMixin(LightningElement) {
    data; loading = true; error = ''; creating = false; reviewId = '';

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
    handleBack() { this.creating = false; this.refresh(); }
    /** A draft was just made: open its workspace so the file is the first thing seen (Lou, 3 Dec 2026). */
    handleCreated(event) { this.creating = false; this.reviewId = event.detail.id; }
    get reviewing() { return !!this.reviewId; }
    get listing() { return !this.creating && !this.reviewId; }
    handleOpen(event) {
        event.preventDefault();
        this.reviewId = event.currentTarget.dataset.id;
    }
    handleCloseReview() { this.reviewId = ''; this.refresh(); }
}
