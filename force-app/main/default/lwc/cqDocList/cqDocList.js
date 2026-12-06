import { LightningElement, api } from 'lwc';

/**
 * The document views of the Inbox (Lou, 6 Dec 2026: one Inbox for everything). c-cq-triage-inbox loads CqDocInbox.load and hands
 * the result here with the view (docapprove, docreview or docdrafts). A document opens in its workspace in place of the table.
 */
export default class CqDocList extends LightningElement {
    @api view = 'docapprove';
    @api data;
    reviewId = '';

    get key() { return this.view === 'docreview' ? 'reviews' : this.view === 'docdrafts' ? 'drafts' : 'approvals'; }
    get rows() {
        return ((this.data && this.data[this.key]) || []).map((r) => ({
            ...r, url: '/' + r.id, age: this.ago(r.since),
            thumb: r.versionId ? '/sfc/servlet.shepherd/version/renditionDownload?rendition=SVGZ&versionId=' + r.versionId + '&operationContext=CHATTER&page=0' : '',
            statusLine: [r.status, r.approvalStatus].filter((x) => x).join(' · '),
            flagList: r.noFile ? [{ key: 'nofile', text: 'No file yet' }] : []
        }));
    }
    get hasRows() { return this.rows.length > 0; }
    get whenHead() { return this.view === 'docdrafts' ? 'Changed' : 'Waiting'; }
    get emptyText() {
        return this.view === 'docreview' ? 'Nothing is waiting for your review.'
            : this.view === 'docdrafts' ? 'You have no drafts. Start one from the + on the Controlled Documents card on Quality Home.'
                : 'Nothing is waiting for your approval.';
    }
    get reviewing() { return !!this.reviewId; }
    get listing() { return !this.reviewId; }

    ago(d) {
        if (!d) { return ''; }
        const mins = Math.max(0, Math.round((Date.now() - new Date(d).getTime()) / 60000));
        if (mins < 60) { return mins + ' min ago'; }
        if (mins < 1440) { return Math.round(mins / 60) + ' h ago'; }
        return Math.round(mins / 1440) + ' d ago';
    }
    /** The page image is not ready (Salesforce makes it the first time a file is opened) or the file has none: show the empty frame. */
    handleThumbError(event) { event.target.style.display = 'none'; }
    handleOpen(event) { event.preventDefault(); this.reviewId = event.currentTarget.dataset.id; }
    handleCloseReview() { this.reviewId = ''; this.dispatchEvent(new CustomEvent('refresh')); }
}
