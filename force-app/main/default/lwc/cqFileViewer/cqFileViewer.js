import { LightningElement, api } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import show from '@salesforce/apex/CqFileView.show';

const msg = (e) => (e && e.body && e.body.message) || (e && e.message) || 'Something went wrong.';
const MAX_PAGES = 60;     // a safety stop; the pages are asked for one at a time until Salesforce has no more
const RETRIES = 6;        // Salesforce makes the page images the first time a file is opened, which can take a few seconds

/**
 * File viewer (c-cq-file-viewer): shows a controlled document's file inside the screen (Lou, 3 Dec 2026). It draws the pages as
 * the images Salesforce makes of the file (PDF and Word both, with their real layout). The next page is asked for only when
 * the one before it has loaded, so the viewer needs no page count. "Open Full Preview" is always there.
 */
export default class CqFileViewer extends NavigationMixin(LightningElement) {
    _id; shown; error = ''; loading = false; pages = []; tries = 0; done = false;

    @api get documentId() { return this._id; }
    set documentId(v) { if (v !== this._id) { this._id = v; this.load(); } }
    /** Review comments to pin on the pages: [{ id, num, page (from 1), x, y (0 to 1), resolved, text }] */
    @api comments = [];
    /** When true a click on a page raises pageclick { page, x, y } so a reviewer can leave a comment there. */
    @api commenting = false;

    get pageList() {
        return this.pages.map((p) => ({
            ...p, cls: 'pgwrap' + (this.commenting ? ' pick' : ''),
            pins: (this.comments || []).filter((c) => c.page === p.n + 1 && c.x !== null && c.x !== undefined).map((c) => ({
                id: c.id, num: c.num, cls: 'pin' + (c.resolved ? ' done' : ''), tip: c.text || '',
                pos: 'left:' + (c.x * 100) + '%;top:' + (c.y * 100) + '%'
            }))
        }));
    }
    handlePageClick(event) {
        if (!this.commenting) { return; }
        const r = event.currentTarget.getBoundingClientRect();
        if (!r.width || !r.height) { return; }
        const n = Number(event.currentTarget.dataset.n);
        this.dispatchEvent(new CustomEvent('pageclick', { detail: {
            page: n + 1, x: Math.min(1, Math.max(0, (event.clientX - r.left) / r.width)), y: Math.min(1, Math.max(0, (event.clientY - r.top) / r.height))
        } }));
    }
    handlePinClick(event) {
        event.stopPropagation();
        this.dispatchEvent(new CustomEvent('pinclick', { detail: { id: event.currentTarget.dataset.id } }));
    }

    load() {
        this.shown = undefined; this.error = ''; this.pages = []; this.tries = 0; this.done = false;
        if (!this._id) { return; }
        this.loading = true;
        show({ documentId: this._id }).then((s) => {
            this.shown = s;
            if (s.kind !== 'other') { this.pages = [this.page(0)]; } else { this.done = true; }
        }).catch((e) => { this.error = msg(e); }).finally(() => { this.loading = false; });
    }
    page(n) {
        return { key: 'p' + n + '-' + this.tries, n, label: 'Page ' + (n + 1),
            src: '/sfc/servlet.shepherd/version/renditionDownload?rendition=SVGZ&versionId=' + this.shown.versionId + '&operationContext=CHATTER&page=' + n };
    }

    handleLoaded(event) {
        const n = Number(event.target.dataset.n);
        this.tries = 0;
        if (n === this.pages.length - 1 && n + 1 < MAX_PAGES) { this.pages = [...this.pages, this.page(n + 1)]; }
    }
    handleMissing(event) {
        const n = Number(event.target.dataset.n);
        if (n > 0) { this.pages = this.pages.slice(0, n); this.done = true; return; }
        if (this.tries < RETRIES) {
            this.tries += 1;
            // eslint-disable-next-line @lwc/lwc/no-async-operation
            setTimeout(() => { this.pages = [this.page(0)]; }, 3000);
        } else { this.pages = []; this.done = true; this.error = 'The page images for this file are not ready. Use Open Full Preview.'; }
    }

    get hasFile() { return !!this._id; }
    get hasPages() { return this.pages.length > 0; }
    get note() { return this.shown && this.shown.note; }
    get title() { return this.shown ? this.shown.name : ''; }
    get waiting() { return this.loading || (this.hasPages && this.tries > 0); }
    handlePreview() {
        this[NavigationMixin.Navigate]({ type: 'standard__namedPage', attributes: { pageName: 'filePreview' }, state: { selectedRecordId: this._id } });
    }
}
