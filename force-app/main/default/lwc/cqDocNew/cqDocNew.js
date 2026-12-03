import { LightningElement, api } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import getSetup from '@salesforce/apex/CqDocNew.getSetup';
import nextNumber from '@salesforce/apex/CqDocNew.nextNumber';
import create from '@salesforce/apex/CqDocNew.create';

const OBJECT = 'compliancequest__SQX_Controlled_Document__c';
const msg = (e) => (e && e.body && e.body.message) || (e && e.message) || 'Something went wrong.';

/**
 * New Document (c-cq-doc-new): step 1 of document control. Details make a Draft at revision 001 (CQ numbers the revision),
 * with its file (PDF or Word .docx, required) attached in the same step. Nothing is sent for approval from here.
 */
export default class CqDocNew extends NavigationMixin(LightningElement) {
    @api embedded = false;   // inside the Document Inbox: shows Back to Inbox
    ready = false; loadError = ''; error = ''; busy = false;
    stage = 'form';          // form, done
    cats = []; matrices = [];
    title = ''; category = ''; number = ''; description = ''; interval = ''; matrix = '';
    made = {}; fileName = ''; fileData = ''; fileKey = 0;
    _numberTouched = false;

    connectedCallback() {
        getSetup().then((s) => {
            this.cats = s.categories || [];
            this.matrices = s.matrices || [];
            this.ready = true;
        }).catch((e) => { this.loadError = msg(e); });
    }

    get isForm() { return this.stage === 'form'; }
    get noFile() { return !this.fileData; }
    get cantCreate() { return this.busy || !this.fileData; }
    get fileLine() { return this.fileName || 'No file chosen yet.'; }
    get isDone() { return this.stage === 'done'; }
    get categories() { return this.cats.map((c) => ({ ...c, selected: c.value === this.category })); }
    get numberPreview() { return (this.number || 'the number') + '[001]'; }
    get createLabel() { return this.busy ? 'Creating…' : 'Create Draft'; }
    get doneNote() { return this.fileName + ' is attached. Next: set who approves it, then send it for approval.'; }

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

    handleFile(event) {
        this.error = '';
        const f = event.target.files && event.target.files[0];
        this.fileName = ''; this.fileData = '';
        if (!f) { return; }
        const n = f.name.toLowerCase();
        if (n.endsWith('.doc')) { this.error = f.name + ' is an older Word file (.doc). Open it in Word, save it as .docx, and add that.'; return; }
        if (!n.endsWith('.pdf') && !n.endsWith('.docx')) { this.error = f.name + ' is not a PDF or a Word (.docx) file. Add a PDF or a .docx file.'; return; }
        if (f.size > 4 * 1024 * 1024) { this.error = f.name + ' is larger than 4 MB. Add a smaller file.'; return; }
        const rd = new FileReader();
        rd.onload = () => { this.fileName = f.name; this.fileData = String(rd.result).split(',')[1] || ''; };
        rd.onerror = () => { this.error = 'The file could not be read. Try again.'; };
        rd.readAsDataURL(f);
    }

    handleCreate() {
        this.error = '';
        if (!this.title.trim()) { this.error = 'Give the document a title.'; return; }
        if (!this.number.trim()) { this.error = 'Give the document a number, or press Suggest.'; return; }
        if (!this.fileData) { this.error = 'Add the document\'s file (PDF or Word .docx).'; return; }
        this.busy = true;
        create({
            title: this.title, category: this.category || null, documentNumber: this.number, description: this.description || null,
            reviewIntervalDays: this.interval ? Number(this.interval) : null, approvalMatrixId: this.matrix || null,
            fileName: this.fileName, fileBase64: this.fileData
        }).then((m) => { this.made = m; this.stage = 'done'; })
            .catch((e) => { this.error = msg(e); })
            .finally(() => { this.busy = false; });
    }

    handleBack() { this.dispatchEvent(new CustomEvent('close')); }
    handleOpen() {
        this[NavigationMixin.Navigate]({ type: 'standard__recordPage', attributes: { recordId: this.made.id, objectApiName: OBJECT, actionName: 'view' } });
    }
    handleAnother() {
        this.stage = 'form'; this.title = ''; this.category = ''; this.number = ''; this.description = ''; this.interval = ''; this.matrix = '';
        this.made = {}; this.fileName = ''; this.fileData = ''; this.fileKey += 1; this.error = ''; this._numberTouched = false;
    }
}
