import { LightningElement } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import loadBinders from '@salesforce/apex/CqBinders.binders';
import CqBinderFolder from 'c/cqBinderFolder';

/**
 * Binders on Quality Home (Lou, 7 Dec 2026; mockup boards Binders 1-2): CQ's binders and their folders, each with how many
 * documents it holds. A folder opens c-cq-binder-folder, its documents; a document opens its own page.
 */
export default class CqBinders extends NavigationMixin(LightningElement) {
    binders = [];
    loaded = false;
    error;

    connectedCallback() { this.load(); }
    async load() {
        try {
            const r = await loadBinders();
            this.binders = (r || []).map((b) => ({ ...b, folders: (b.folders || []).map((f) => ({ ...f, countText: f.count === 1 ? '1 document' : f.count + ' documents' })) }));
        } catch (e) {
            this.error = (e && e.body && e.body.message) || 'The binders could not be read.';
        } finally {
            this.loaded = true;
        }
    }
    get empty() { return this.loaded && !this.error && this.binders.length === 0; }

    async handleOpen(event) {
        const { binder, folder } = event.currentTarget.dataset;
        let result;
        try { result = await CqBinderFolder.open({ size: 'medium', description: 'Binder folder', binderId: binder, folderId: folder }); } catch (e) { result = null; }
        if (result && result.fileId) {
            this[NavigationMixin.Navigate]({ type: 'standard__namedPage', attributes: { pageName: 'filePreview' }, state: { selectedRecordId: result.fileId } });
        } else if (result && result.recordId) {
            this[NavigationMixin.Navigate]({ type: 'standard__recordPage', attributes: { recordId: result.recordId, actionName: 'view' } });
        }
    }
}
