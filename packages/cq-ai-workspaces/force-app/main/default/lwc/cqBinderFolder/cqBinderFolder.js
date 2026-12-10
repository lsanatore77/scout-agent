import { api } from 'lwc';
import LightningModal from 'lightning/modal';
import openFolder from '@salesforce/apex/CqBinders.folder';

/**
 * One binder folder's documents (Lou, 7 Dec 2026; mockup board Binders 2), opened from c-cq-binders on Quality Home.
 * Closes with { recordId } when a document's number is picked, or { fileId } when its thumbnail is (Lou, 7 Dec 2026); the
 * opener goes to the record, or opens the file in Salesforce's file viewer.
 */
export default class CqBinderFolder extends LightningModal {
    @api binderId;
    @api folderId;
    data;
    loading = true;
    error;
    term = '';
    noThumb = {};   // documents whose thumbnail did not load: they show the document icon

    connectedCallback() { this.load(); }
    async load() {
        try {
            this.data = await openFolder({ binderId: this.binderId, folderId: this.folderId });
        } catch (e) {
            this.error = (e && e.body && e.body.message) || 'This folder could not be read.';
        } finally {
            this.loading = false;
        }
    }
    get ready() { return !!this.data; }
    get heading() { return this.data ? this.data.folder : 'Binder Folder'; }
    get pathText() {
        if (!this.data) { return ''; }
        const n = this.data.docs.length;
        return this.data.binder + ' › ' + this.data.folder + ' · ' + n + (n === 1 ? ' current document' : ' current documents');
    }
    get rows() {
        const t = this.term.trim().toLowerCase();
        return ((this.data && this.data.docs) || [])
            .filter((d) => !t || (d.num || '').toLowerCase().includes(t) || (d.title || '').toLowerCase().includes(t))
            .map((d) => ({ ...d, url: '/' + d.id, num: d.num || '–', revision: d.revision || '–',
                // the file's first page (Lou, 7 Dec 2026); Salesforce draws it from the file's latest version
                thumb: d.versionId && !this.noThumb[d.id] ? '/sfc/servlet.shepherd/version/renditionDownload?rendition=THUMB240BY180&versionId=' + d.versionId : null,
                thumbAlt: 'First page of ' + (d.num || 'the document'),
                thumbLabel: d.fileId ? 'Open ' + (d.num || 'the document') + ' in the viewer' : 'Open ' + (d.num || 'the document'),
                effectiveText: d.effective ? new Date(d.effective + 'T00:00:00').toLocaleDateString(undefined, { month: 'short', day: 'numeric', year: 'numeric' }) : '–' }));
    }
    get hasRows() { return this.rows.length > 0; }
    get noneText() { return this.term.trim() ? 'No document in this folder matches.' : 'This folder has no current documents you can open.'; }
    handleThumbError(event) { this.noThumb = { ...this.noThumb, [event.target.dataset.id]: true }; }
    /** The thumbnail: the file in Salesforce's viewer; a document with no file opens its page, like its number. */
    handleThumb(event) {
        event.preventDefault();
        const id = event.currentTarget.dataset.id;
        const d = ((this.data && this.data.docs) || []).find((x) => x.id === id);
        if (d && d.fileId) {
            // a modal cannot open the viewer itself (its navigation does not reach the page), so the opener does it
            this.close({ fileId: d.fileId });
        } else {
            this.close({ recordId: id });
        }
    }
    handleSearch(event) { this.term = event.target.value || ''; }
    handleDoc(event) {
        event.preventDefault();
        this.close({ recordId: event.currentTarget.dataset.id });
    }
    handleClose() { this.close(); }
}
