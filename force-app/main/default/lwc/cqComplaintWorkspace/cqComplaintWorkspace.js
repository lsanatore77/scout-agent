import { LightningElement, api } from 'lwc';
import { notifyRecordUpdateAvailable } from 'lightning/uiRecordApi';
import getView from '@salesforce/apex/CqComplaintWorkspace.getView';
import searchComplaints from '@salesforce/apex/CqComplaintWorkspace.searchComplaints';
import saveDecision from '@salesforce/apex/CqComplaintWorkspace.saveDecision';
import setFieldAction from '@salesforce/apex/CqComplaintWorkspace.setFieldAction';

const STEPS = ['Is It a Complaint?', 'Product History', 'Investigate', 'Respond to Customer', 'Close'];
const GLANCE = 'Complaint at a Glance';
const ASK = {
    'Is It a Complaint?': 'Is this a complaint or an inquiry?,What kind of problem is this?,What else is open on this lot?',
    'Complaint at a Glance': 'Summarize this complaint,What else is open on this lot?'
};
const RES = [
    { v: 'Complaint', d: 'A product did not meet its claims for quality, safety or performance after release.' },
    { v: 'Inquiry', d: 'A question, not a problem with the product.' },
    { v: 'Feedback', d: 'A suggestion or comment; nothing failed.' },
    { v: 'Duplicate', d: 'Already reported on another complaint.' }
];
const TYPES = [
    { v: 'Product Quality', d: 'The device failed or did not work as intended.' },
    { v: 'Adverse Event', d: 'Someone was hurt, or could have been.' },
    { v: 'Customer Dissatisfaction', d: 'Delivery, service or packaging, not the device working.' }
];

/**
 * CQ.AI Complaint workspace (board 36, Lou 2 Dec). Five steps in the shared frame (c-cq-ws-shell); step 1, Is It a
 * Complaint?, is built: what was reported beside CQ.AI's suggestion, then CQ's Resolution and Complaint Type as radio rows.
 * The other steps are next. Complaint at a Glance is the header link (read-only pop-up), as on Triage.
 */
export default class CqComplaintWorkspace extends LightningElement {
    @api recordId;
    v;
    loadError;
    error;
    notice;
    step = 0;
    seen = { 0: true };
    resolution;
    ctype;
    saving = false;
    glanceOpen = false;
    dupOf;
    dupTerm = '';
    dupFound = [];
    faAsking = false;
    faReason = '';
    faBusy = false;
    faError;

    connectedCallback() { this.load(); }
    async load() {
        try {
            this.v = await getView({ recordId: this.recordId });
            this.loadError = undefined;
            this.resolution = this.v.resolution || this.v.suggestResolution;
            this.ctype = this.v.complaintType || this.v.suggestType;
            this.dupOf = this.v.parentId;
        } catch (e) { this.loadError = this.msg(e, 'Could not read this complaint.'); }
    }
    msg(e, f) { return (e && e.body && e.body.message) || (e && e.message) || f; }
    dash(x) { return x === undefined || x === null || x === '' ? '—' : String(x); }
    href(id) { return '/lightning/r/' + id + '/view'; }

    get ready() { return !!this.v; }
    get readOnly() { return !this.v.canWork; }
    get headerFields() {
        return [
            { key: 'part', label: 'Part', value: this.v.partNumber || this.v.partName, id: this.v.partId },
            { key: 'lot', label: 'Lot', value: this.dash(this.v.lot) },
            { key: 'cust', label: 'Customer', value: this.dash(this.v.accountName), id: this.v.accountId },
            { key: 'stage', label: 'Stage', value: this.dash(this.v.stage) },
            { key: 'aware', label: 'Aware', value: this.v.awareDate ? new Date(this.v.awareDate + 'T00:00:00').toLocaleDateString() : '—' },
            { key: 'owner', label: 'Owner', value: this.dash(this.v.owner) }
        ];
    }
    handleShellOpen(event) { window.open(this.href(event.detail), '_blank'); }

    // rail and footer
    get decided() { return !!this.v.resolution && (this.v.resolution !== 'Complaint' || !!this.v.complaintType); }
    get railSteps() {
        const subs = [this.decided ? this.v.resolution + (this.v.complaintType ? ' · ' + this.v.complaintType : '') : 'Not Decided',
            this.phrSub, this.invSub, 'Not Built Yet', 'Not Built Yet'];
        return STEPS.map((label, i) => ({ label, sub: subs[i], done: (i === 0 && this.decided) || (i === 1 && !!this.v.phrComplete) || (i === 2 && !!this.v.invComplete), active: i === this.step }));
    }
    get decidedText() { return this.railSteps[0].sub; }
    get progress() { return ((this.decided ? 1 : 0) + (this.v.phrComplete ? 1 : 0) + (this.v.invComplete ? 1 : 0)) + ' of ' + STEPS.length + ' steps complete'; }
    // step 2: Product History
    get phrSub() {
        if (!this.v.phrId) { return 'No Review Yet'; }
        return this.v.phrComplete ? 'Complete' : (this.v.phrPending > 0 ? this.v.phrPending + ' Checklist Pending' : 'In Progress');
    }
    get showHistory() { return this.step === 1; }
    get hasPhr() { return !!this.v.phrId; }
    get noPhr() { return !this.v.phrId; }
    get phrLink() { return this.href(this.v.phrId); }
    get phrTag() { return this.v.phrComplete ? { text: 'Complete', cls: 'cq-pill soft pos' } : { text: this.v.phrStatus || 'In Progress', cls: 'cq-pill soft warn' }; }
    get phrLines() {
        return [
            { key: 'rr', label: 'Relevant Records', value: this.v.phrAdded + ' added' },
            { key: 'ck', label: 'Checklist', value: this.v.phrPending + ' pending' },
            { key: 'su', label: 'PHR Summary', value: this.v.phrSummary ? 'Written' : 'Not written' },
            { key: 'ow', label: 'Owner', value: this.dash(this.v.phrOwner) }
        ];
    }
    get hasStandsOut() { return !!this.v.standsOut; }
    handleOpenPhr() { window.location.assign(this.href(this.v.phrId)); }
    get nextLabel() { return this.step === 0 ? 'Next: ' + STEPS[1] : 'Next'; }
    get cantBack() { return this.step === 0; }
    get cantNext() { return this.step >= STEPS.length - 1; }
    get askStep() { return this.glanceOpen ? GLANCE : STEPS[this.step]; }
    get askSuggestions() { return ASK[this.askStep]; }
    get glanceLink() { return GLANCE; }
    handleGlance() { this.glanceOpen = true; }
    handleGlanceClose() { this.glanceOpen = false; }
    handleGlanceKey(event) { if (event.key === 'Escape') { this.glanceOpen = false; } }
    go(i) { this.step = i; this.seen = { ...this.seen, [i]: true }; this.error = undefined; this.notice = undefined; }
    handleStep(event) { this.go(Number(event.detail)); }
    handleBack() { if (this.step > 0) { this.go(this.step - 1); } }
    handleNext() { if (this.step < STEPS.length - 1) { this.go(this.step + 1); } }
    get showDecide() { return this.step === 0; }
    get showLater() { return this.step > 2; }
    // step 3: Investigate
    get invSub() {
        if (!this.v.invId) { return 'No Investigation Yet'; }
        return this.v.invComplete ? 'Complete' : (this.v.invStatus || 'In Progress');
    }
    get showInvestigate() { return this.step === 2; }
    get hasInv() { return !!this.v.invId; }
    get noInv() { return !this.v.invId; }
    get invTag() { return this.v.invComplete ? { text: 'Complete', cls: 'cq-pill soft pos' } : { text: this.v.invStatus || 'In Progress', cls: 'cq-pill soft warn' }; }
    get invLines() {
        return [
            { key: 'it', label: 'Investigation Task', value: this.dash(this.v.invTaskStatus) },
            { key: 'iw', label: 'Investigator', value: this.dash(this.v.invOwner) },
            { key: 'ic', label: 'Root Causes', value: this.v.invCauses + ' found' },
            { key: 'ia', label: 'Action Plans', value: this.v.invPlans + ' planned' },
            { key: 'in', label: 'Conclusion', value: this.dash(this.v.invConclusion) }
        ];
    }
    get manyInv() { return this.v.invCount > 1; }
    get invMany() { return this.v.invCount + ' investigations are linked to this complaint. This is the one CQ names on its Investigation task.'; }
    get undecided() { return !this.decided; }
    get hasInvStands() { return !!this.v.standsOut; }
    handleOpenInv() { window.location.assign(this.href(this.v.invId)); }
    get laterTitle() { return STEPS[this.step]; }

    // step 1: Field Action Review, the same card as on a nonconformance (the complaint is another source of the same review)
    get fa() { return this.v.fa || {}; }
    get faOff() { return this.fa.enabled !== true; }
    get faCls() { return 'kard' + (this.faOff ? ' off' : ''); }
    get faHasReview() { return !this.faOff && !!this.fa.reviewId; }
    get faState() {
        if (this.faOff) { return 'Turned off'; }
        if (this.faAsking) { return 'Sending for review'; }
        return this.fa.status || (this.fa.reviewId ? 'Review opened' : 'Not set');
    }
    get faDecided() { return this.fa.reviewStatus === 'Decided' || (this.fa.reviewStatus === 'Withdrawn' && !!this.fa.reviewOutcome); }
    get faLocked() { return this.faBusy || this.faOff || this.readOnly || (this.fa.status === 'Sent for Review' && this.faDecided); }
    get faOpts() {
        const sug = this.fa.suggestion;
        return [['Not Needed', 'Not Needed'], ['Sent for Review', 'Send for Review']].map(([id, label]) => ({
            id, label, cls: 'cq-chip' + (sug === label ? ' ai' : ''),
            pressed: String(this.faAsking ? id === 'Sent for Review' : this.fa.status === id), off: this.faLocked
        }));
    }
    get faCannotSend() { return this.faBusy || !this.faReason.trim(); }
    get faReviewLine() { return this.fa.reviewName + (this.fa.reviewStatus ? ' · ' + (this.faDecided && this.fa.reviewOutcome ? 'Decided: ' + this.fa.reviewOutcome : this.fa.reviewStatus) : ''); }
    get faDoneNote() {
        if (!this.fa.status || this.faOff) { return null; }
        const who = this.fa.setBy ? ' by ' + this.fa.setBy : '';
        return this.fa.status === 'Sent for Review' ? 'Sent for review' + who + '. Reason: ' + (this.fa.reason || '') : 'Set to Not Needed' + who + '.';
    }
    handleFaOpen(event) { window.open(this.href(event.currentTarget.dataset.id), '_blank'); }
    handleFaPick(event) {
        const id = event.currentTarget.dataset.id;
        if (this.faLocked || id === this.fa.status) { return; }
        if (id === 'Sent for Review') { this.faAsking = true; this.faReason = ''; this.faError = undefined; }
        else { this.saveFa('Not Needed', null); }
    }
    handleFaCancel() { this.faAsking = false; this.faError = undefined; }
    handleFaKey(event) { if (event.key === 'Escape') { this.handleFaCancel(); } }
    handleFaReason(event) { this.faReason = event.target.value; }
    handleFaSend() { if (!this.faCannotSend) { this.saveFa('Sent for Review', this.faReason); } }
    async saveFa(decision, reason) {
        this.faBusy = true; this.faError = undefined;
        try {
            this.v = await setFieldAction({ recordId: this.recordId, decision, reason });
            this.faAsking = false;
            try { await notifyRecordUpdateAvailable([{ recordId: this.recordId }]); } catch (e) { /* refreshes later */ }
        } catch (e) { this.faError = this.msg(e, 'The choice was not saved.'); }
        this.faBusy = false;
    }

    // step 1
    get reportedLine() { return this.dash(this.v.accountName) + (this.v.awareDate ? ' · ' + new Date(this.v.awareDate + 'T00:00:00').toLocaleDateString(undefined, { month: 'short', day: 'numeric' }) : ''); }
    get hasRelated() { return this.v.related && this.v.related.length > 0; }
    get relatedRows() { return (this.v.related || []).map((r) => ({ ...r, href: this.href(r.id), line: r.kind + (r.title ? ': ' + r.title : '') })); }
    get sugLine() {
        if (!this.v.suggestResolution) { return null; }
        return this.v.suggestResolution === 'Complaint' ? 'A complaint, ' + (this.v.suggestType || '').toLowerCase() + '.' : 'An ' + this.v.suggestResolution.toLowerCase() + '.';
    }
    opts(list, chosen, sug) {
        return list.map((o) => ({ value: o.v, desc: o.d, ai: o.v === sug, checked: String(o.v === chosen), cls: 'rrow' + (o.v === chosen ? ' on' : '') }));
    }
    get resOpts() { return this.opts(RES, this.resolution, this.v.suggestResolution); }
    get typeOpts() { return this.opts(TYPES, this.ctype, this.v.suggestType); }
    // possible duplicates (always on screen) and the picker
    get hasDups() { return this.v.dups && this.v.dups.length > 0; }
    get noDups() { return !this.hasDups; }
    get dupCount() { return this.v.dups.length + ' found'; }
    dupRow(d) {
        const tags = [];
        if (d.fromCq) { tags.push({ k: 'cq', text: '✦ CQ.AI', cls: 'src ai' }); }
        if (d.sameLot) { tags.push({ k: 'lot', text: 'Same lot', cls: 'src' }); }
        if (d.samePart && !d.sameLot) { tags.push({ k: 'part', text: 'Same part', cls: 'src' }); }
        return { ...d, href: this.href(d.id), tags, on: d.id === this.dupOf, rowCls: 'relrow' + (d.id === this.dupOf && this.isDuplicate ? ' picked' : ''), checked: String(d.id === this.dupOf) };
    }
    get dupRows() { return (this.v.dups || []).map((d) => this.dupRow(d)); }
    get pickRows() {
        const seen = new Set(); const out = [];
        (this.dupTerm ? this.dupFound : this.v.dups || []).forEach((d) => { if (!seen.has(d.id)) { seen.add(d.id); out.push(this.dupRow(d)); } });
        return out;
    }
    get noPick() { return this.pickRows.length === 0; }
    get dupChosen() {
        const all = [...(this.v.dups || []), ...this.dupFound];
        const d = all.find((x) => x.id === this.dupOf);
        return d ? d.name : (this.v.parentId === this.dupOf ? this.v.parentName : null);
    }
    handleDupTerm(event) {
        this.dupTerm = event.target.value;
        if (!this.dupTerm || this.dupTerm.trim().length < 2) { this.dupFound = []; return; }
        const t = this.dupTerm;
        searchComplaints({ recordId: this.recordId, term: t }).then((r) => { if (t === this.dupTerm) { this.dupFound = r; } }).catch(() => { this.dupFound = []; });
    }
    handleDupPick(event) { if (!this.readOnly && this.isDuplicate) { this.dupOf = event.currentTarget.dataset.id; this.notice = undefined; } }
    get needsType() { return this.resolution === 'Complaint'; }
    get isDuplicate() { return this.resolution === 'Duplicate'; }
    get dupNote() { return this.dupChosen ? 'When you save, this complaint is linked to ' + this.dupChosen + ' as its original.' : 'Pick the original complaint above.'; }
    get decisionText() {
        if (!this.resolution) { return 'Choose what this record is.'; }
        if (this.resolution === 'Complaint') { return 'A complaint' + (this.ctype ? ', ' + this.ctype.toLowerCase() : '') + '.'; }
        if (this.isDuplicate) { return this.dupChosen ? 'A duplicate of ' + this.dupChosen + '. Saving links it to that complaint.' : 'A duplicate. Pick the original complaint above.'; }
        return 'Saved as ' + (this.resolution === 'Inquiry' ? 'an inquiry' : 'feedback') + ', not a complaint.';
    }
    get isNotComplaint() { return this.resolution === 'Inquiry' || this.resolution === 'Feedback'; }
    get resTag() { return this.decided ? { text: 'Decided', cls: 'cq-pill soft pos' } : { text: 'Not Decided', cls: 'cq-pill soft warn' }; }
    get dirty() { return this.resolution !== this.v.resolution || (this.needsType && this.ctype !== this.v.complaintType) || (this.isDuplicate && this.dupOf !== this.v.parentId); }
    get blocker() {
        if (this.readOnly || this.step !== 0) { return null; }
        if (!this.resolution) { return 'Choose what this record is'; }
        if (this.needsType && !this.ctype) { return 'Choose what kind of problem it is'; }
        if (this.isDuplicate && !this.dupOf) { return 'Choose which complaint this duplicates'; }
        return null;
    }
    get cantSave() { return this.saving || !!this.blocker || !this.dirty; }
    get saveLabel() { return this.saving ? 'Saving…' : 'Save Decision'; }
    get showSave() { return this.step === 0 && !this.readOnly; }
    handleRes(event) { if (!this.readOnly) { this.resolution = event.currentTarget.dataset.v; this.notice = undefined; } }
    handleType(event) { if (!this.readOnly) { this.ctype = event.currentTarget.dataset.v; this.notice = undefined; } }
    async handleSave() {
        if (this.cantSave) { return; }
        this.saving = true; this.error = undefined;
        try {
            this.v = await saveDecision({ recordId: this.recordId, resolution: this.resolution, complaintType: this.needsType ? this.ctype : null, duplicateOf: this.isDuplicate ? this.dupOf : null });
            this.notice = 'Saved on ' + this.v.name + ': ' + this.v.resolution + (this.v.complaintType ? ', ' + this.v.complaintType : '') + '.';
            try { await notifyRecordUpdateAvailable([{ recordId: this.recordId }]); } catch (e) { /* refreshes later */ }
        } catch (e) { this.error = this.msg(e, 'The decision was not saved.'); }
        this.saving = false;
    }
}
