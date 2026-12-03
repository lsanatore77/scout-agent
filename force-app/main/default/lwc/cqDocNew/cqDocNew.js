import { LightningElement, api } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import getSetup from '@salesforce/apex/CqDocNew.getSetup';
import nextNumber from '@salesforce/apex/CqDocNew.nextNumber';
import create from '@salesforce/apex/CqDocNew.create';
import attachFile from '@salesforce/apex/CqDocNew.attachFile';

const OBJECT = 'compliancequest__SQX_Controlled_Document__c';
const msg = (e) => (e && e.body && e.body.message) || (e && e.message) || 'Something went wrong.';

/**
 * New Document (c-cq-doc-new): step 1 of document control. Details make a Draft at revision 001 (CQ numbers the revision),
 * then the file is uploaded to the draft and pointed at. Nothing is sent for approval from here.
 */
export default class CqDocNew extends NavigationMixin(LightningElement) {
    @api embedded = false;   // inside the Document Inbox: shows Back to Inbox
    ready = false; loadError = ''; error = ''; busy = false;
    stage = 'form';          // form, file, done
    cats = []; matrices = [];
    title = ''; category = ''; number = ''; description = ''; interval = ''; matrix = '';
    made = {}; fileAdded = false;
    _numberTouched = false;

    connectedCallback() {
        getSetup().then((s) => {
            this.cats = s.categories || [];
            this.matrices = s.matrices || [];
            this.ready = true;
        }).catch((e) => { this.loadError = msg(e); });
    }

    get isForm() { return this.stage === 'form'; }
    get isFile() { return this.stage === 'file'; }
    get isDone() { return this.stage === 'done'; }
    get categories() { return this.cats.map((c) => ({ ...c, selected: c.value === this.category })); }
    get numberPreview() { return (this.number || 'the number') + '[001]'; }
    get createLabel() { return this.busy ? 'Creating…' : 'Create Draft'; }
    get doneNote() {
        return this.fileAdded ? 'The file is attached. Next: set who approves it, then send it for approval.'
            : 'No file yet. Open the document to add one before it goes for approval.';
    }

    handleField(event) {
        const f = event.target.dataset.f;
        this[f] = event.target.value;
        if (f === 'number') { this._numberTouched = true; }
    }
    handleCategory(event) {
        this.category = event.target.value;
        if (!this._numberTouched) { this.suggest(); }
    }
    handleSuggest() { this._numberTouched = false; this.suggest(); }
    suggest() {
        nextNumber({ category: this.category || null }).then((n) => { this.number = n; }).catch((e) => { this.error = msg(e); });
    }

    handleCreate() {
        this.error = '';
        if (!this.title.trim()) { this.error = 'Give the document a title.'; return; }
        if (!this.number.trim()) { this.error = 'Give the document a number, or press Suggest.'; return; }
        this.busy = true;
        create({
            title: this.title, category: this.category || null, documentNumber: this.number, description: this.description || null,
            reviewIntervalDays: this.interval ? Number(this.interval) : null, approvalMatrixId: this.matrix || null
        }).then((m) => { this.made = m; this.stage = 'file'; })
            .catch((e) => { this.error = msg(e); })
            .finally(() => { this.busy = false; });
    }

    handleUploaded(event) {
        const files = (event.detail && event.detail.files) || [];
        if (!files.length) { return; }
        this.error = '';
        attachFile({ documentId: this.made.id, contentDocumentId: files[0].documentId })
            .then(() => { this.fileAdded = true; this.stage = 'done'; })
            .catch((e) => { this.error = msg(e); });
    }
    handleSkip() { this.stage = 'done'; }
    handleBack() { this.dispatchEvent(new CustomEvent('close')); }
    handleOpen() {
        this[NavigationMixin.Navigate]({ type: 'standard__recordPage', attributes: { recordId: this.made.id, objectApiName: OBJECT, actionName: 'view' } });
    }
    handleAnother() {
        this.stage = 'form'; this.title = ''; this.category = ''; this.number = ''; this.description = ''; this.interval = ''; this.matrix = '';
        this.made = {}; this.fileAdded = false; this.error = ''; this._numberTouched = false;
    }
}
