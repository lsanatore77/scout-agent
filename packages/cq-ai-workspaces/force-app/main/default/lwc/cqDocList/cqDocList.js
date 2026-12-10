import { LightningElement, api } from 'lwc';
import { sortRows, nextSort, heads } from 'c/cqSort';

/** Every column sorts (Lou, 7 Dec 2026), with c/cqSort: the row field each heading sorts by. Waiting / Changed sorts by the date. */
const SORT_COLS = ['name', 'title', 'category', 'statusLine', 'since', 'flagsText'];

/**
 * The document views of the Inbox (Lou, 6 Dec 2026: one Inbox for everything). c-cq-triage-inbox loads CqDocInbox.load and hands
 * the result here with the view (docapprove, docreview or docdrafts). A document opens in its workspace in place of the table.
 */
export default class CqDocList extends LightningElement {
    @api view = 'docapprove';
    @api data;
    reviewId = '';
    sort;                  // { key, dir }: the column the table is sorted by (none: the order it comes in)

    get key() { return this.view === 'docreview' ? 'reviews' : this.view === 'docdrafts' ? 'drafts' : 'approvals'; }
    get rows() {
        const rows = ((this.data && this.data[this.key]) || []).map((r) => ({
            ...r, url: '/' + r.id, age: this.ago(r.since),
            thumb: r.versionId ? '/sfc/servlet.shepherd/version/renditionDownload?rendition=SVGZ&versionId=' + r.versionId + '&operationContext=CHATTER&page=0' : '',
            statusLine: [r.status, r.approvalStatus].filter((x) => x).join(' · '),
            flagList: r.noFile ? [{ key: 'nofile', text: 'No file yet' }] : [],
            flagsText: r.noFile ? 'No file yet' : ''
        }));
        return this.sort ? sortRows(rows, this.sort) : rows;
    }
    /** The headings' state for the template: sh.<field>.aria / .arrowCls / .title */
    get sh() {
        const o = {};
        heads(SORT_COLS.map((k) => ({ key: k, label: 'this column' })), this.sort).forEach((c) => { o[c.key] = c; });
        return o;
    }
    handleSort(event) { this.sort = nextSort(this.sort, event.currentTarget.dataset.key); }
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
