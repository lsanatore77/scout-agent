import { LightningElement, api } from 'lwc';
import compare from '@salesforce/apex/CqDocRevise.compare';

const msg = (e) => (e && e.body && e.body.message) || (e && e.message) || 'Something went wrong.';

/**
 * Compare Side by Side (c-cq-doc-compare), Lou, 3 Dec 2026: the revision before this one on the left, the one being worked on on
 * the right, so the author can see what changed before sending for approval, and approvers can see it too. Each side is the
 * file viewer, so both show the real pages. Shown only when the document has an earlier revision.
 */
export default class CqDocCompare extends LightningElement {
    _recordId;
    data; error = ''; open = false;

    @api get recordId() { return this._recordId; }
    set recordId(v) { this._recordId = v; this.load(); }

    load() {
        if (!this._recordId) { return; }
        compare({ recordId: this._recordId }).then((d) => { this.data = d; this.error = ''; }).catch((e) => { this.error = msg(e); });
    }

    get hasPrev() { return !!(this.data && this.data.previous && this.data.previous.fileId && this.data.current && this.data.current.fileId); }
    get prevName() { return this.data.previous.name; }
    get curName() { return this.data.current.name; }
    get prevFile() { return this.data.previous.fileId; }
    get curFile() { return this.data.current.fileId; }
    get prevStatus() { return this.data.previous.status; }
    get hasChange() { return !!(this.data && this.data.whatChanged); }
    get whatChanged() { return this.data.whatChanged; }
    get buttonLabel() { return this.open ? 'Hide the Comparison' : 'Compare Side by Side'; }
    handleToggle() { this.open = !this.open; }
}
