import { LightningElement, api } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import { notifyRecordUpdateAvailable } from 'lightning/uiRecordApi';
import load from '@salesforce/apex/CqComplaintTriage.load';
import claim from '@salesforce/apex/CqComplaintTriage.claim';
import saveReportability from '@salesforce/apex/CqComplaintTriage.saveReportability';
import finish from '@salesforce/apex/CqComplaintTriage.finish';
import saveDecision from '@salesforce/apex/CqComplaintDecide.saveDecision';
import setFieldAction from '@salesforce/apex/CqComplaintDecide.setFieldAction';
import { askPolicies } from 'c/cqEsign';

// Finish Triage is CQ's action takeownershipandinitiate; it is signed when CQ's policy for complaints asks (Lou, 8 Dec 2026)
const SIGN_KEY = 'compliancequest__SQX_Complaint__c';
const SIGN_ACTION = 'takeownershipandinitiate';

const STEPS = ['Review', 'Decide', 'Assign and Finish'];
const RESOLUTIONS = [
    { v: 'Complaint', d: 'A product did not meet its claims for quality, safety or performance after release.' },
    { v: 'Inquiry', d: 'A question, not a problem with the product.' },
    { v: 'Feedback', d: 'A suggestion or comment; nothing failed.' },
    { v: 'Duplicate', d: 'Already reported on another complaint.' }
];
const TYPES = [
    { v: 'Product Quality', d: 'The product did not perform as intended.' },
    { v: 'Adverse Event', d: 'Someone was hurt, or could have been.' },
    { v: 'Customer Dissatisfaction', d: 'Delivery or service, not the device.' }
];
const CALLS = ['May Be Reportable', 'Not Reportable'];

/**
 * Complaint triage (Lou, 7 Dec 2026; mockup "Create a Complaint Mockup", boards Triage 1-3): shown by the complaint
 * workspace while CQ has the complaint in Triage. Three steps: Review, Decide, Assign and Finish. Finish runs CQ's own move
 * out of triage (CqComplaintTriage.finish) and fires 'finished', so the workspace reloads into its later steps.
 */
export default class CqComplaintTriage extends NavigationMixin(LightningElement) {
    @api recordId;
    t;
    step = 0;
    loadError;
    error;
    notice;
    busy = false;

    resolution; ctype; dupOf; reason = '';
    resOpen = false;  // 'Change' on What Is This Record?
    savedHere = false;
    faReason = '';
    faPending;        // a Field Action choice waiting for its reason
    ownerId;
    picks = {};      // stepId → assignee (user or queue)

    connectedCallback() { this.refresh(); }

    async refresh() {
        try {
            this.take(await load({ recordId: this.recordId }));
            this.loadError = undefined;
        } catch (e) { this.loadError = this.msg(e, 'Could not read this complaint.'); }
    }
    take(t) {
        this.t = t;
        const v = t.v;
        this.resolution = v.resolution || v.suggestResolution || 'Complaint';
        this.ctype = v.complaintType;   // shown chosen only once saved; CQ.AI's pick carries the ✦
        this.dupOf = v.parentId;
        if (!this.ownerId) { this.ownerId = t.me; }
        const p = {};
        (t.steps || []).forEach((s) => { p[s.id] = this.picks[s.id] || s.assigneeId || ''; });
        this.picks = p;
    }
    async run(fn, done) {
        if (this.busy) { return; }
        this.busy = true; this.error = undefined; this.notice = undefined;
        try {
            const r = await fn();
            if (r && r.v) { this.take(r); }
            if (done) { this.notice = done; }
            try { await notifyRecordUpdateAvailable([{ recordId: this.recordId }]); } catch (e) { /* refreshes later */ }
            return true;
        } catch (e) {
            this.error = this.msg(e, 'Something went wrong.');
            return false;
        } finally { this.busy = false; }
    }
    msg(e, f) { return (e && e.body && e.body.message) || (e && e.message) || f; }
    dash(x) { return x === undefined || x === null || x === '' ? '—' : String(x); }
    day(d) { return d ? new Date(d + 'T00:00:00').toLocaleDateString(undefined, { month: 'short', day: 'numeric', year: 'numeric' }) : '—'; }

    // ------------------------------------------------------------ the shell
    get ready() { return !!this.t; }
    get showLoading() { return !this.t && !this.loadError; }
    get v() { return this.t.v; }
    get headerFields() {
        const v = this.v;
        return [
            { key: 'part', label: 'Part', value: v.partNumber || v.partName, id: v.partId },
            { key: 'lot', label: 'Lot', value: this.dash(v.lot) },
            { key: 'cust', label: 'Customer', value: this.dash(v.accountName), id: v.accountId },
            { key: 'stage', label: 'Stage', value: 'Triage' },
            { key: 'aware', label: 'Aware', value: this.day(this.t.aware) },
            { key: 'owner', label: 'Owner', value: this.dash(v.owner) }
        ];
    }
    get decided() { return this.resolution === this.v.resolution && !!this.v.resolution && (this.v.resolution !== 'Complaint' || !!this.v.complaintType); }
    get railSteps() {
        const subs = [this.hasGaps ? this.t.gaps.length + ' to fill in' : 'Ready',
            this.decideDone ? this.v.complaintType + ' · ' + this.t.reportability : 'Not Decided', 'Not Finished'];
        return STEPS.map((label, i) => ({ label, sub: subs[i], done: (i === 0 && !this.hasGaps) || (i === 1 && this.decideDone), active: i === this.step }));
    }
    get progress() { return (!this.hasGaps ? 1 : 0) + (this.decideDone ? 1 : 0) + ' of 3 triage steps complete'; }
    get isReview() { return this.step === 0; }
    get isDecide() { return this.step === 1; }
    get isFinish() { return this.step === 2; }
    get nextLabel() { return 'Next'; }   // arrows only (Lou, 7 Dec 2026): no named Next button
    get cantBack() { return this.step === 0; }
    get cantNext() { return this.step >= 2; }
    handleStep(event) { this.go(Number(event.detail)); }
    handleBack() { if (this.step > 0) { this.go(this.step - 1); } }
    handleNext() { if (this.step < 2) { this.go(this.step + 1); } }
    go(i) {
        this.step = i; this.error = undefined; this.notice = undefined;
        if (i === 2) { this.askSign().catch(() => {}); }   // ask CQ's policy early, so Finish Triage does not wait for it
    }
    /** Edit in the header: CQ's own edit form for the complaint, as the other workspaces do. */
    handleEdit() {
        this[NavigationMixin.Navigate]({ type: 'standard__recordPage',
            attributes: { recordId: this.recordId, objectApiName: 'compliancequest__SQX_Complaint__c', actionName: 'edit' } });
    }

    // who may work it
    get mine() { return !!this.v.canWork; }
    get showClaim() { return !this.mine && this.t.canClaim; }
    get readOnly() { return !this.mine && !this.t.canClaim; }
    handleClaim() { this.run(() => claim({ recordId: this.recordId }), 'You own it now. Triage it below.'); }

    // ------------------------------------------------------------ 1 Review
    get hasAsReported() { return !!this.t.asReported && this.t.asReported !== this.v.description; }
    get hasAnswers() { return (this.t.answers || []).length > 0; }
    get answerRows() { return (this.t.answers || []).map((x, i) => ({ ...x, k1: 'q' + i, k2: 'a' + i })); }
    get hasGaps() { return (this.t.gaps || []).length > 0; }
    get gapText() { return this.t.gaps.join(', '); }
    get gapFields() { return this.t.gapFields || []; }
    /** Review (Lou, 7 Dec 2026, mockup Triage 1): the answers as tags under the story, the details on one quiet line. */
    get answerChips() {
        return (this.t.answers || []).map((a, i) => ({ k: 'c' + i, label: a.question.replace(/\?$/, '') + ': ' + a.answer,
            cls: 'chip ' + (a.answer === 'No' ? 'pos' : 'warn') }));
    }
    get factLine() {
        const t = this.t;
        return [
            { k: 'q', pre: '', val: this.dash(t.quantity), post: t.quantity === 1 ? ' unit' : ' units' },
            { k: 'o', pre: 'Occurred ', val: this.day(t.occurrence), post: '' },
            { k: 'a', pre: 'Aware ', val: this.day(t.aware), post: '' },
            { k: 'r', pre: 'Reported ', val: this.day(t.reported), post: '' },
            { k: 'c', pre: 'Contact ', val: this.dash(t.contactName), post: '' },
            { k: 'w', pre: 'Wants ', val: this.dash(t.action), post: '' },
            { k: 'f', pre: 'From ', val: this.dash(t.country), post: '' }
        ];
    }
    handleGapSaved() { this.notice = 'Saved.'; this.refresh(); this.rescore(); }
    /** Record Quality (Lou, 17 Dec 2026): its fix links save on the complaint, or open the Decide step. */
    handleQualitySaved() { this.notice = 'Saved.'; this.refresh(); }
    handleQualityAction(event) { if (event.detail && event.detail.action === 'decide') { this.go(1); } }
    rescore() { const q = this.template.querySelector('c-cq-quality-score'); if (q) { q.refresh(); } }
    handleGapError(event) { this.error = (event.detail && event.detail.message) || 'CQ did not save it.'; }
    /** Possible Duplicates as a table (Lou, 15 Dec 2026): one column per fact; the shared lot is bold and marked. */
    get dups() {
        return (this.v.dups || []).map((d) => ({
            ...d, href: '/lightning/r/' + d.id + '/view',
            titleText: d.title || '—', customerText: d.customer || '—', partText: d.part || '—', lotText: d.lot || '—',
            lotCls: d.sameLot ? 'b' : ''
        }));
    }
    get hasDups() { return this.dups.length > 0; }
    handleLinkDup(event) {
        this.resolution = 'Duplicate';
        this.dupOf = event.currentTarget.dataset.id;
        this.go(1);
        this.autoSave();
        if (this.differs) { this.notice = 'Duplicate picked. Give your reason below and it saves.'; }
    }

    // ------------------------------------------------------------ 2 Decide
    get suggestHead() {
        const v = this.v;
        const what = v.suggestResolution === 'Complaint' && v.suggestType ? v.suggestType : v.suggestResolution;
        const a = this.t.answers || [];
        // from the reportability answers: any Yes or Unknown may be reportable
        const call = a.length ? (a.some((x) => x.answer !== 'No') ? 'may be reportable' : 'not reportable') : null;
        return what ? what + (call ? ', ' + call : '') + '.' : '';
    }
    get suggestWhy() { return this.v.suggestWhy || ''; }
    // What Is This Record? is one line (mockup Triage 2); Change opens the radio rows.
    get recordValue() { return this.resolution || 'Not set'; }
    get recordNote() {
        if (this.unsaved) { return 'Not saved yet.'; }
        if (this.savedHere) { return 'Saved.'; }
        return this.v.resolution ? 'Set when the complaint was created.' : 'Choose what this is.';
    }
    get showRes() { return this.resOpen || !this.v.resolution; }
    get changeLabel() { return this.showRes && this.v.resolution ? 'Done' : 'Change'; }
    handleChangeRes() { this.resOpen = !this.resOpen; }
    get resOptions() { return RESOLUTIONS.map((o) => ({ ...o, checked: String(o.v === this.resolution), ai: o.v === this.v.suggestResolution, cls: 'rrow' + (o.v === this.resolution ? ' on' : '') })); }
    get typeOptions() { return TYPES.map((o) => ({ ...o, checked: String(o.v === this.ctype), ai: o.v === this.v.suggestType })); }
    /** The choice on screen is not what is saved on the complaint. */
    get unsaved() {
        const v = this.v;
        return this.resolution !== v.resolution || (this.needsType && !!this.ctype && this.ctype !== v.complaintType)
            || (this.isDuplicate && this.dupOf !== v.parentId);
    }
    get needsType() { return this.resolution === 'Complaint'; }
    get isDuplicate() { return this.resolution === 'Duplicate'; }
    get dupOptions() { return (this.v.dups || []).map((d) => ({ value: d.id, label: d.name + ' · ' + (d.line || ''), selected: d.id === this.dupOf })); }
    handleRes(event) { this.resolution = event.currentTarget.dataset.v; this.autoSave(); }
    handleType(event) { this.ctype = event.currentTarget.dataset.v; this.autoSave(); }
    handleDupPick(event) { this.dupOf = event.target.value; this.autoSave(); }
    /** Every pick saves itself (no Save Decision button, Lou 8 Dec 2026); one that differs from CQ.AI saves once its reason is in. */
    autoSave() { if (this.unsaved && !this.cantSaveDecision) { this.handleSaveDecision(); } }
    handleReason(event) { this.reason = event.target.value; this.autoSave(); }
    get differs() {
        const v = this.v;
        return (!!v.suggestResolution && this.resolution !== v.suggestResolution) || (this.needsType && !!v.suggestType && this.ctype !== v.suggestType);
    }
    get cantSaveDecision() {
        return this.busy || !this.mine || !this.resolution || (this.needsType && !this.ctype) || (this.isDuplicate && !this.dupOf) || (this.differs && !this.reason.trim());
    }
    handleSaveDecision() {
        this.run(async () => {
            await saveDecision({ recordId: this.recordId, resolution: this.resolution, complaintType: this.needsType ? this.ctype : null,
                duplicateOf: this.isDuplicate ? this.dupOf : null, reason: this.differs ? this.reason.trim() : null });
            this.savedHere = true; this.resOpen = false; this.reason = '';
            return load({ recordId: this.recordId });
        });
    }
    get callOptions() { return CALLS.map((c) => ({ v: c, cls: 'pillbtn' + (c === this.t.reportability ? ' on' : ''), pressed: String(c === this.t.reportability) })); }
    get answerLine() { return (this.t.answers || []).map((a) => a.question.replace(/\?$/, '') + ': ' + a.answer).join(' · '); }
    handleCall(event) { const value = event.currentTarget.dataset.v; this.run(() => saveReportability({ recordId: this.recordId, value })); }
    get faOn() { return !!(this.v.fa && this.v.fa.enabled); }
    // value 'Sent for Review' shown as Send for Review, as the workspace does (CqComplaintWorkspace.setFieldAction takes the value)
    get faOptions() {
        const s = this.v.fa ? this.v.fa.status : null;
        const p = this.faPending || s;
        return [['Send for Review', 'Sent for Review'], ['Not Needed', 'Not Needed']].map(([label, v]) => ({ v, label, cls: 'pillbtn' + (v === p ? ' on' : ''), pressed: String(v === p) }));
    }
    /** Sending for review, or Not Needed where CQ.AI suggested a review, needs a reason before it saves. */
    get faNeedsReason() { return !!this.faPending; }
    get faReasonLabel() { return this.faPending === 'Sent for Review' ? 'Why send this for review?' : 'Why not needed? CQ.AI suggested a review.'; }
    get faSaveLabel() { return this.faPending === 'Sent for Review' ? 'Send for Review' : 'Save Not Needed'; }
    get faCantSave() { return this.busy || !this.faReason.trim(); }
    handleFaReason(event) { this.faReason = event.target.value; }
    handleFa(event) {
        const decision = event.currentTarget.dataset.v;
        if (decision === 'Sent for Review' || this.v.fa.suggestion === 'Send for Review') { this.faPending = decision; this.faReason = ''; return; }
        this.saveFa(decision, null);
    }
    handleFaSave() { if (!this.faCantSave) { this.saveFa(this.faPending, this.faReason.trim()); } }
    saveFa(decision, reason) {
        this.run(async () => {
            await setFieldAction({ recordId: this.recordId, decision, reason });
            this.faPending = undefined; this.faReason = '';
            return load({ recordId: this.recordId });
        });
    }
    get decideDone() {
        const v = this.v;
        return v.resolution === 'Complaint' && !!v.complaintType && !!this.t.reportability && (!this.faOn || !!v.fa.status);
    }

    // ------------------------------------------------------------ 3 Assign and Finish
    get people() { return (this.t.people || []).map((p) => ({ ...p, selected: p.value === this.ownerId })); }
    get stepRows() {
        const opts = [...(this.t.queues || []).map((q) => ({ value: q.value, label: q.label + ' (queue)' })), ...(this.t.people || [])];
        return (this.t.steps || []).map((s) => ({
            ...s, k1: s.id + '-n', k2: s.id + '-s', k3: s.id + '-d', sub: [s.kind, s.stepNo ? 'CQ step ' + s.stepNo : null, s.due ? 'due ' + s.due : null].filter((x) => x).join(' · '),
            opts: opts.map((o) => ({ ...o, key: s.id + o.value, selected: o.value === this.picks[s.id] }))
        }));
    }
    get hasSteps() { return (this.t.steps || []).length > 0; }
    handleOwner(event) { this.ownerId = event.target.value; }
    handlePick(event) { this.picks = { ...this.picks, [event.target.dataset.id]: event.target.value }; }
    get finishBlocker() {
        if (!this.mine) { return 'Take the complaint first.'; }
        if (this.hasGaps) { return 'Fill in ' + this.gapText + ' (step 1).'; }
        if (this.v.resolution !== 'Complaint') { return this.v.resolution ? 'This is a ' + this.v.resolution + ', not a Complaint, so it is closed instead.' : 'Make the decision (step 2).'; }
        if (!this.v.complaintType) { return 'Choose the complaint type (step 2).'; }
        if (!this.t.reportability) { return 'Make the first reportability call (step 2).'; }
        if (this.faOn && !this.v.fa.status) { return 'Decide Field Action Review (step 2).'; }
        return null;
    }
    get cantFinish() { return this.busy || this.checking || !!this.finishBlocker; }
    /** Finish Triage beside Back on the footer line, on the last step only (c-cq-ws-shell's finish-label). */
    get finishLabel() { return this.isFinish ? (this.busy || this.checking ? 'Finishing…' : 'Finish Triage') : null; }
    get assignments() {
        return JSON.stringify(Object.keys(this.picks).filter((k) => this.picks[k]).map((k) => ({ stepId: k, assigneeId: this.picks[k] })));
    }

    // the signature (Lou, 8 Dec 2026): when CQ's policy asks, Finish Triage opens the signature pop-up (c-cq-sign-seat)
    checking = false;
    signOpen = false;
    signActions = [{ action: SIGN_ACTION, label: 'Finish Triage', doing: 'Finishing', signing: 'finishing triage' }];
    get signKey() { return SIGN_KEY; }
    get signFor() { return this.v ? this.v.name : ''; }
    askSign() { return askPolicies(this.recordId, [SIGN_ACTION], SIGN_KEY).then((s) => (s || {})[SIGN_ACTION] || {}); }
    async handleFinish() {
        if (this.cantFinish) { return; }
        this.checking = true; this.error = undefined;
        let p;
        try { p = await this.askSign(); } finally { this.checking = false; }
        // a signature asked, or CQ could not be asked: the pop-up (the seat shows which, and the server checks again)
        if (p.required || p.unknown) { this.signOpen = true; return; }
        const ok = await this.run(() => finish({ recordId: this.recordId, ownerId: this.ownerId, assignments: this.assignments, comment: null, password: null }));
        if (ok) { this.dispatchEvent(new CustomEvent('finished')); }
    }
    /** The seat signs and finishes in one request; a refusal is thrown back so the seat shows it. */
    signSubmit = async (detail) => {
        await finish({ recordId: this.recordId, ownerId: this.ownerId, assignments: this.assignments, comment: detail.comment, password: detail.password });
        this.signOpen = false;
        try { await notifyRecordUpdateAvailable([{ recordId: this.recordId }]); } catch (e) { /* refreshes later */ }
        this.dispatchEvent(new CustomEvent('finished'));
    };
    handleSignClose() { this.signOpen = false; }
    handleSignKey(event) { if (event.key === 'Escape') { this.signOpen = false; } }
}
