import { LightningElement, api } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import getSetup from '@salesforce/apex/CqDocNew.getSetup';
import nextNumber from '@salesforce/apex/CqDocNew.nextNumber';
import inspect from '@salesforce/apex/CqDocNew.inspect';
import read from '@salesforce/apex/CqDocNew.read';
import discard from '@salesforce/apex/CqDocNew.discard';
import create from '@salesforce/apex/CqDocNew.create';
import getInfo from '@salesforce/apex/CqDocRevise.getInfo';
import createRevision from '@salesforce/apex/CqDocRevise.create';

const OBJECT = 'compliancequest__SQX_Controlled_Document__c';
const msg = (e) => (e && e.body && e.body.message) || (e && e.message) || 'Something went wrong.';

/**
 * New Document (c-cq-doc-new), file first (Lou, 3 Dec 2026). Step 1 the person adds the PDF or Word (.docx) file; CQ.AI reads it
 * the way the Controlled Document Agent does and suggests the title, category, number and purpose; step 2 the person checks them
 * and creates the draft (revision 001) with the file on it. Nothing is sent for approval from here.
 */
export default class CqDocNew extends NavigationMixin(LightningElement) {
    @api embedded = false;   // inside the Document Inbox: shows Back to Inbox and opens the new draft's workspace
    @api reviseFrom = '';    // a Current document's Id: the same screen, filled in from it, makes its next revision (Lou, 3 Dec 2026)
    info = null;
    ready = false; loadError = ''; error = ''; busy = false;
    stage = 'file';          // file, reading, details
    cats = []; matrices = [];
    title = ''; category = ''; number = ''; description = ''; interval = ''; matrix = '';
    staged = null; sug = null; note = '';
    why = { title: '', category: '', number: '', description: '' };
    _numberTouched = false;

    connectedCallback() {
        getSetup().then((s) => {
            this.cats = s.categories || [];
            this.matrices = s.matrices || [];
            if (!this.reviseFrom) { this.ready = true; return undefined; }
            return getInfo({ fromId: this.reviseFrom }).then((i) => {
                this.info = i;
                this.title = i.title || ''; this.category = i.category || ''; this.number = i.documentNumber || ''; this.description = i.description || '';
                this.interval = i.reviewInterval ? String(i.reviewInterval) : ''; this.matrix = i.matrixId || '';
                this.staged = { name: i.fileName, kind: i.fileKind, size: i.fileSize, versionId: null };
                this.stage = 'details'; this.ready = true;
            });
        }).catch((e) => { this.loadError = msg(e); });
    }

    disconnectedCallback() {
        // The person left with a file added and no draft made: remove the file they added.
        if (this.staged && this.staged.versionId && !this._created) { discard({ versionId: this.staged.versionId }).catch(() => {}); }
    }

    get isRevision() { return !!this.info; }
    get notRevision() { return !this.info; }
    get objLabel() { return this.info ? 'Controlled Document \u00b7 Revise' : 'Controlled Document \u00b7 New'; }
    get pageTitle() { return this.info ? 'Revise ' + this.info.fromName : 'New Document'; }
    get isFile() { return this.stage === 'file'; }
    get isReading() { return this.stage === 'reading'; }
    get isDetails() { return this.stage === 'details'; }
    get accept() { return ['.pdf', '.docx']; }
    get categories() { return this.cats.map((c) => ({ ...c, selected: c.value === this.category })); }
    buildingMatrix = false;
    handleBuildMatrix() { this.buildingMatrix = true; }
    handleMatrixCancel() { this.buildingMatrix = false; }
    /** A matrix was just built here (Lou, 3 Dec 2026): add it to the list and pick it. */
    handleMatrixSaved(event) {
        this.matrices = [...this.matrices, { value: event.detail.value, label: event.detail.label }];
        this.matrix = event.detail.value; this.buildingMatrix = false; this.error = '';
    }
    get matrixOptions() { return this.matrices.map((m) => ({ ...m, selected: m.value === this.matrix })); }
    get numberPreview() { return (this.number || 'the number') + '[' + (this.info ? this.info.revision : '001') + ']'; }
    get createLabel() { return this.busy ? 'Creating…' : (this.info ? 'Create Revision' : 'Create Draft'); }
    get cantCreate() { return this.busy || !this.staged; }
    get fileMeta() {
        if (!this.staged) { return ''; }
        const kb = this.staged.size ? Math.max(1, Math.round(this.staged.size / 1024)) : 0;
        return this.staged.kind + (kb ? ' · ' + (kb >= 1024 ? (kb / 1024).toFixed(1) + ' MB' : kb + ' KB') : '');
    }
    get hasNote() { return !!this.note; }
    get sugIntro() {
        if (this.info) {
            return 'This makes revision ' + this.info.revision + ' of ' + this.info.fromName + ' as a Draft, with a copy of its file. '
                + 'Change what is different. Nothing is released or sent for approval from here.';
        }
        return (this.sug && this.sug.read ? 'CQ.AI read the file. Check these and change anything. ' : 'Fill in the details. ')
            + 'The document starts as a Draft at revision 001. Nothing is released or sent for approval from here.';
    }
    get titleWhy() { return this.why.title; }
    get categoryWhy() { return this.why.category; }
    get numberWhy() { return this.why.number; }
    get descriptionWhy() { return this.why.description; }

    // ---- step 1: the file
    handleUploaded(event) {
        this.error = '';
        const files = event.detail.files || [];
        if (!files.length) { return; }
        this.stage = 'reading';
        inspect({ versionId: files[0].contentVersionId }).then((st) => {
            this.staged = st;
            return read({ versionId: st.versionId }).catch((e) => ({ note: 'CQ.AI could not read this file (' + msg(e) + '). Fill in the details yourself.' }));
        }).then((s) => {
            this.sug = s;
            this.title = s.title || ''; this.category = s.category || ''; this.number = s.documentNumber || ''; this.description = s.description || '';
            this.why = { title: s.titleWhy || '', category: s.categoryWhy || '', number: s.numberWhy || '', description: s.descriptionWhy || '' };
            this.note = s.note || '';
            this._numberTouched = false;
            this.stage = 'details';
        }).catch((e) => { this.error = msg(e); this.staged = null; this.stage = 'file'; });
    }

    // ---- step 2: check the details
    handleField(event) {
        const f = event.target.dataset.f;
        this[f] = event.target.value;
        if (f === 'number') { this._numberTouched = true; this.why = { ...this.why, number: '' }; }
    }
    handleCategory(event) {
        this.category = event.target.value;
        this.why = { ...this.why, category: '' };
        if (!this._numberTouched && !this.info) { this.suggestNumber(); }
    }
    handleSuggest() { this._numberTouched = false; this.suggestNumber(); }
    suggestNumber() {
        nextNumber({ category: this.category || null }).then((n) => { this.number = n; this.why = { ...this.why, number: 'Next free number' }; })
            .catch((e) => { this.error = msg(e); });
    }

    handleChangeFile() {
        const id = this.staged && this.staged.versionId;
        this.staged = null; this.sug = null; this.error = ''; this.stage = 'file';
        if (id) { discard({ versionId: id }).catch(() => {}); }
    }

    handleCreate() {
        this.error = '';
        if (!this.title.trim()) { this.error = 'Give the document a title.'; return; }
        if (!this.info && !this.number.trim()) { this.error = 'Give the document a number, or press Suggest.'; return; }
        if (!this.matrix) { this.error = 'Choose who approves it.'; return; }
        this.busy = true;
        const call = this.info
            ? createRevision({
                fromId: this.info.fromId, title: this.title, category: this.category || null, description: this.description || null,
                reviewIntervalDays: this.interval ? Number(this.interval) : null, approvalMatrixId: this.matrix
            })
            : create({
            title: this.title, category: this.category || null, documentNumber: this.number, description: this.description || null,
            reviewIntervalDays: this.interval ? Number(this.interval) : null, approvalMatrixId: this.matrix || null,
            versionId: this.staged.versionId
        });
        call.then((m) => {
            this._created = true;
            if (this.embedded) { this.dispatchEvent(new CustomEvent('created', { detail: { id: m.id, name: m.name } })); }
            else { this[NavigationMixin.Navigate]({ type: 'standard__recordPage', attributes: { recordId: m.id, objectApiName: OBJECT, actionName: 'view' } }); }
        }).catch((e) => { this.error = msg(e); }).finally(() => { this.busy = false; });
    }

    handleBack() { this.dispatchEvent(new CustomEvent('close')); }
}
