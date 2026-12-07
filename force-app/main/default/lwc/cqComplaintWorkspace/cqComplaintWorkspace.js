import { LightningElement, api } from 'lwc';
import { notifyRecordUpdateAvailable } from 'lightning/uiRecordApi';
import getView from '@salesforce/apex/CqComplaintWorkspace.getView';
import searchComplaints from '@salesforce/apex/CqComplaintWorkspace.searchComplaints';
import saveDecision from '@salesforce/apex/CqComplaintDecide.saveDecision';
import setFieldAction from '@salesforce/apex/CqComplaintDecide.setFieldAction';
import getState from '@salesforce/apex/CqComplaintClose.getState';
import saveReply from '@salesforce/apex/CqComplaintClose.saveReply';
import writeAgain from '@salesforce/apex/CqComplaintClose.writeAgain';
import sendReply from '@salesforce/apex/CqComplaintClose.sendReply';
import noReply from '@salesforce/apex/CqComplaintClose.noReply';
import reopenReply from '@salesforce/apex/CqComplaintClose.reopenReply';
import closeComplaint from '@salesforce/apex/CqComplaintClose.closeComplaint';
import sendToApprover from '@salesforce/apex/CqComplaintClose.sendToApprover';
import sendBack from '@salesforce/apex/CqComplaintClose.sendBack';
import takeBack from '@salesforce/apex/CqComplaintClose.takeBack';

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
    faDecision = 'Sent for Review';
    decReason = '';
    faBusy = false;
    faError;
    // steps 4 and 5
    cs;
    subj = '';
    body = '';
    replyBusy = false;
    rewriteAsk = false;
    nrAsking = false;
    nrReason = '';
    summary = '';
    codeId;
    who = 'me';
    approverId;
    closeBusy = false;
    signOpen = false;
    signPass = '';
    signComment = '';
    backAsking = false;
    backReason = '';

    connectedCallback() { this.load(); }
    // A textarea's value is set here: binding value={...} on a textarea can leave it blank when the text arrives after first paint.
    renderedCallback() {
        const put = (el, text) => {
            if (el && el.value !== (text || '') && this.template.activeElement !== el) { el.value = text || ''; }
        };
        put(this.template.querySelector('textarea.letter'), this.body);
        put(Array.from(this.template.querySelectorAll('textarea')).find((t) => t.rows === 5), this.summary);
    }
    async loadState() {
        try {
            this.cs = await getState({ recordId: this.recordId });
            this.takeState(this.cs);
        } catch (e) { this.error = this.msg(e, 'Could not read the reply and close details.'); }
    }
    takeState(cs) {
        this.cs = cs;
        this.subj = cs.subject || '';
        this.body = cs.body || '';
        this.summary = cs.summary || '';
        this.codeId = cs.codeId;
        this.approverId = cs.approverId || (cs.approvers && cs.approvers.length ? cs.approvers[0].id : undefined);
        this.who = cs.asked ? 'approver' : this.who;
    }
    async load() {
        try {
            this.v = await getView({ recordId: this.recordId });
            this.loadError = undefined;
            this.resolution = this.v.resolution || this.v.suggestResolution;
            this.ctype = this.v.complaintType || this.v.suggestType;
            this.dupOf = this.v.parentId;
            if (!this.cs) { this.loadState(); }
        } catch (e) { this.loadError = this.msg(e, 'Could not read this complaint.'); }
    }
    msg(e, f) { return (e && e.body && e.body.message) || (e && e.message) || f; }
    dash(x) { return x === undefined || x === null || x === '' ? '—' : String(x); }
    href(id) { return '/lightning/r/' + id + '/view'; }

    get ready() { return !!this.v; }
    /** Triage (Lou, 7 Dec 2026): c-cq-complaint-triage shows while CQ has the complaint in Triage; finishing it reloads into Product History. */
    get isTriage() { return !!this.v && this.v.stage === 'Triage'; }
    get showWorkspace() { return !!this.v && this.v.stage !== 'Triage'; }
    async handleTriageDone() { await this.load(); this.go(1); }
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
            this.phrSub, this.invSub, this.replySub, this.closeSub];
        return STEPS.map((label, i) => ({ label, sub: subs[i], done: (i === 0 && this.decided) || (i === 1 && !!this.v.phrComplete) || (i === 2 && !!this.v.invComplete) || (i === 3 && this.replyDone) || (i === 4 && this.isClosed), active: i === this.step }));
    }
    get decidedText() { return this.railSteps[0].sub; }
    get progress() { return ((this.decided ? 1 : 0) + (this.v.phrComplete ? 1 : 0) + (this.v.invComplete ? 1 : 0) + (this.replyDone ? 1 : 0) + (this.isClosed ? 1 : 0)) + ' of ' + STEPS.length + ' steps complete'; }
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
            pressed: String(this.faAsking ? id === this.faDecision : this.fa.status === id), off: this.faLocked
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
        if (id === 'Sent for Review' || this.fa.suggestion === 'Send for Review') { this.faDecision = id; this.faAsking = true; this.faReason = ''; this.faError = undefined; }
        else { this.saveFa('Not Needed', null); }
    }
    handleFaCancel() { this.faAsking = false; this.faError = undefined; }
    handleFaKey(event) { if (event.key === 'Escape') { this.handleFaCancel(); } }
    handleFaReason(event) { this.faReason = event.target.value; }
    handleFaSend() { if (!this.faCannotSend) { this.saveFa(this.faDecision, this.faReason.trim()); } }
    // the same box asks for the review's reason, or why Not Needed differs from CQ.AI's suggestion to send it
    get faSending() { return this.faDecision === 'Sent for Review'; }
    get faDialogTitle() { return this.faSending ? 'Send for Field Action Review' : 'Not Needed: Different From CQ.AI'; }
    get faDialogLabel() { return this.faSending ? 'Why Does This Need Field Action Review?' : 'Why Did You Choose Differently From CQ.AI?'; }
    get faDialogHint() { return this.faSending ? 'For example: the same lot reached more than one customer' : 'For example: the lot never left the building'; }
    get faDialogNote() { return this.faSending ? 'The reviewer sees this reason. Sending opens a Field Action Review for this complaint.' : 'CQ.AI suggested sending this for review. Your reason is kept in the Audit Trail.'; }
    get faDialogButton() { return this.faSending ? 'Send for Review' : 'Save Not Needed'; }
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
        if (this.decDiffers && !this.decReason.trim()) { return 'Say why you chose differently from CQ.AI'; }
        return null;
    }
    /** Choosing a record or a kind of problem other than CQ.AI's suggestion needs a reason (Lou, 3 Dec). */
    get decDiffers() {
        const v = this.v;
        if (!v || !v.suggestResolution || this.readOnly || !this.resolution || !this.dirty) { return false; }
        return this.resolution !== v.suggestResolution || (this.resolution === 'Complaint' && !!v.suggestType && this.ctype !== v.suggestType);
    }
    handleDecReason(event) { this.decReason = event.target.value; }
    get cantSave() { return this.saving || !!this.blocker || !this.dirty; }
    get saveLabel() { return this.saving ? 'Saving…' : 'Save Decision'; }
    get showSave() { return this.step === 0 && !this.readOnly; }
    handleRes(event) { if (!this.readOnly) { this.resolution = event.currentTarget.dataset.v; this.notice = undefined; } }
    handleType(event) { if (!this.readOnly) { this.ctype = event.currentTarget.dataset.v; this.notice = undefined; } }
    async handleSave() {
        if (this.cantSave) { return; }
        this.saving = true; this.error = undefined;
        try {
            this.v = await saveDecision({ recordId: this.recordId, resolution: this.resolution, complaintType: this.needsType ? this.ctype : null, duplicateOf: this.isDuplicate ? this.dupOf : null, reason: this.decDiffers ? this.decReason.trim() : null });
            this.decReason = '';
            this.notice = 'Saved on ' + this.v.name + ': ' + this.v.resolution + (this.v.complaintType ? ', ' + this.v.complaintType : '') + '.';
            try { await notifyRecordUpdateAvailable([{ recordId: this.recordId }]); } catch (e) { /* refreshes later */ }
        } catch (e) { this.error = this.msg(e, 'The decision was not saved.'); }
        this.saving = false;
    }

    // ---------------------------------------------------------------- step 4: Respond to Customer
    get hasCs() { return !!this.cs; }
    get replyDone() { return !!this.cs && (this.cs.replyStatus === 'Sent' || this.cs.replyStatus === 'No Reply'); }
    get replySub() {
        if (!this.cs) { return '…'; }
        if (this.cs.replyStatus === 'Sent') { return 'Sent' + (this.cs.sentOn ? ' ' + new Date(this.cs.sentOn).toLocaleDateString(undefined, { month: 'numeric', day: 'numeric' }) : ''); }
        if (this.cs.replyStatus === 'No Reply') { return 'No Reply Needed'; }
        return this.cs.saved ? 'Draft Saved' : 'Draft · Not Sent';
    }
    get showRespond() { return this.step === 3 && !!this.cs; }
    get replyTag() {
        const st = this.cs.replyStatus;
        if (st === 'Sent') { return { text: 'Sent ' + (this.cs.sentOn ? new Date(this.cs.sentOn).toLocaleDateString() : ''), cls: 'cq-pill soft pos' }; }
        if (st === 'No Reply') { return { text: 'No Reply Needed', cls: 'cq-pill soft neu' }; }
        return { text: 'Not Sent', cls: 'cq-pill soft warn' };
    }
    get replySettled() { return this.replyDone; }
    get replyOpen() { return !this.replyDone && !this.readOnly && this.cs.status !== 'Closed'; }
    get replyLocked() { return !this.replyOpen || this.replyBusy; }
    get toLine() { return this.cs.contactName ? this.cs.contactName + (this.cs.contactTitle ? ', ' + this.cs.contactTitle : '') + (this.cs.contactEmail ? ' <' + this.cs.contactEmail + '>' : '') : 'No contact on this complaint'; }
    get draftNote() { return this.cs.draftedFrom ? 'Drafted from ' + this.cs.draftedFrom + '.' : 'Drafted from the complaint.'; }
    get replyTitle() { return 'Reply to ' + (this.cs.contactName || 'the Customer'); }
    get isEdited() { return this.body !== (this.cs.body || '') || this.subj !== (this.cs.subject || ''); }
    get cantSendReply() { return this.replyLocked || !this.subj.trim() || !this.body.trim() || !this.cs.contactId; }
    get cantSaveReply() { return this.replyLocked || !this.isEdited; }
    get sentNote() { return this.cs.replyStatus === 'Sent' ? 'Sent' + (this.cs.sentBy ? ' by ' + this.cs.sentBy : '') + (this.cs.sentOn ? ' on ' + new Date(this.cs.sentOn).toLocaleString() : '') + '. The letter is kept on the complaint.' : null; }
    get noReplyNote() { return this.cs.replyStatus === 'No Reply' ? 'No reply needed: ' + this.cs.noReplyReason : null; }
    get canReopenReply() { return this.cs.replyStatus === 'No Reply' && !this.readOnly && this.cs.status !== 'Closed'; }
    handleSubj(event) { this.subj = event.target.value; }
    handleBody(event) { this.body = event.target.value; }
    async runReply(fn, okText) {
        this.replyBusy = true; this.error = undefined; this.notice = undefined;
        try {
            const r = await fn();
            const cs = r && r.state ? r.state : r;
            this.takeState(cs);
            this.notice = okText || (r && r.message);
            try { await notifyRecordUpdateAvailable([{ recordId: this.recordId }]); } catch (e) { /* refreshes later */ }
        } catch (e) { this.error = this.msg(e, 'That did not work.'); }
        this.replyBusy = false;
    }
    handleSaveReply() { if (!this.cantSaveReply) { this.runReply(() => saveReply({ recordId: this.recordId, subject: this.subj, body: this.body }), 'Draft saved on ' + this.cs.complaintName + '.'); } }
    handleWriteAgain() {
        if (this.replyLocked) { return; }
        if (this.isEdited && !this.rewriteAsk) { this.rewriteAsk = true; return; }
        this.rewriteAsk = false;
        this.runReply(() => writeAgain({ recordId: this.recordId }), 'The letter was written again from the complaint.');
    }
    handleRewriteCancel() { this.rewriteAsk = false; }
    handleSendReply() {
        if (this.cantSendReply) { return; }
        this.runReply(() => sendReply({ recordId: this.recordId, subject: this.subj, body: this.body }));
    }
    handleNoReply() { if (!this.replyLocked) { this.nrAsking = true; this.nrReason = ''; } }
    handleNrReason(event) { this.nrReason = event.target.value; }
    handleNrCancel() { this.nrAsking = false; }
    handleNrKey(event) { if (event.key === 'Escape') { this.nrAsking = false; } }
    get cantNr() { return this.replyBusy || !this.nrReason.trim(); }
    async handleNrSave() {
        if (this.cantNr) { return; }
        await this.runReply(() => noReply({ recordId: this.recordId, reason: this.nrReason }), 'Marked No Reply Needed.');
        this.nrAsking = false;
    }
    handleReopenReply() { this.runReply(() => reopenReply({ recordId: this.recordId }), 'The reply is open again.'); }

    // ---------------------------------------------------------------- step 5: Close
    get isClosed() { return !!this.cs && this.cs.closed; }
    get closeSub() {
        if (!this.cs) { return '…'; }
        if (this.cs.closed) { return 'Closed' + (this.cs.closedOn ? ' ' + new Date(this.cs.closedOn + 'T00:00:00').toLocaleDateString(undefined, { month: 'numeric', day: 'numeric' }) : ''); }
        if (this.cs.asked) { return 'With ' + (this.cs.approverName || 'Approver'); }
        return this.cs.allDone ? 'Ready to Close' : 'Not Ready';
    }
    get showClose() { return this.step === 4 && !!this.cs; }
    get showCloseForm() { return !this.cs.closed; }
    get checkRows() {
        return this.cs.checks.map((k) => ({ ...k, key: k.label, cls: 'chk' + (k.done ? ' ok' : ' todo'), mark: k.done ? '✓' : '!' }));
    }
    get doneCount() { return this.cs.checks.filter((k) => k.done).length; }
    get doneTag() {
        return this.cs.allDone ? { text: 'All Done ' + this.doneCount + ' of ' + this.cs.checks.length, cls: 'cq-pill soft pos' }
            : { text: this.doneCount + ' of ' + this.cs.checks.length + ' Done', cls: 'cq-pill soft warn' };
    }
    handleCheckGo(event) { this.go(Number(event.currentTarget.dataset.step)); }
    get codeOpts() { return (this.cs.codes || []).map((c) => ({ value: c.id, label: c.name + (c.category ? ' · ' + c.category : ''), selected: c.id === this.codeId })); }
    get approverOpts() { return (this.cs.approvers || []).map((a) => ({ value: a.id, label: a.name, selected: a.id === this.approverId })); }
    get noApprovers() { return !this.cs.approvers || this.cs.approvers.length === 0; }
    get codeHint() { return this.cs.codeSuggested && this.codeId === this.cs.codeId ? '✦ CQ.AI picked this from the report and the investigation. Change it if it is not right.' : 'CQ will not close a complaint without a Conclusion Code.'; }
    get closeLocked() { return !this.cs.canClose && !this.cs.canWork || this.closeBusy; }
    get closeIsMe() { return this.who === 'me'; }
    get whoOpts() {
        return [
            { value: 'me', label: this.cs.iAmApprover ? 'I’ll Close It' : 'I’ll Close It', desc: 'Close it now with CQ’s Close.', on: this.who === 'me' },
            { value: 'approver', label: 'Send to an Approver', desc: 'The approver closes it, or sends it back to you.', on: this.who === 'approver' }
        ].map((o) => ({ ...o, cls: 'rrow' + (o.on ? ' on' : ''), checked: String(o.on) }));
    }
    get showWho() { return this.cs.canWork && !this.cs.asked; }
    get showAsked() { return this.cs.asked; }
    get askedLine() { return this.cs.iAmApprover ? (this.cs.askedBy || 'The owner') + ' sent you ' + this.cs.complaintName + ' to close. Close it, or send it back with a reason.'
        : 'Sent to ' + this.cs.approverName + ' to close' + (this.cs.askedBy ? ' by ' + this.cs.askedBy : '') + '. They close it, or send it back to you.'; }
    get canTakeBack() { return this.cs.asked && !this.cs.iAmApprover && this.cs.canWork; }
    get canSendBack() { return this.cs.asked && (this.cs.iAmApprover || this.cs.canWork); }
    get showCloseBtn() { return this.cs.canClose && (this.who === 'me' || this.cs.asked); }
    get showSendBtn() { return this.cs.canWork && !this.cs.asked && this.who === 'approver'; }
    get cantClose() { return this.closeBusy || !this.cs.allDone || !this.summary.trim() || !this.codeId; }
    get cantSend() { return this.closeBusy || !this.cs.allDone || !this.approverId || this.noApprovers; }
    get closeBlock() {
        if (!this.cs.allDone) { return 'Finish the steps marked above first.'; }
        if (!this.summary.trim()) { return 'Write the closing summary.'; }
        if (!this.codeId) { return 'Choose a Conclusion Code.'; }
        return null;
    }
    handleSummary(event) { this.summary = event.target.value; }
    handleCode(event) { this.codeId = event.target.value; }
    handleWho(event) { if (this.cs.canWork) { this.who = event.currentTarget.dataset.v; } }
    handleApprover(event) { this.approverId = event.target.value; }
    async runClose(fn) {
        this.closeBusy = true; this.error = undefined; this.notice = undefined;
        try {
            const r = await fn();
            this.takeState(r && r.state ? r.state : r);
            this.notice = r && r.message ? r.message : undefined;
            this.signOpen = false; this.signPass = '';
            try { await notifyRecordUpdateAvailable([{ recordId: this.recordId }]); } catch (e) { /* refreshes later */ }
            this.v = await getView({ recordId: this.recordId });
        } catch (e) { this.error = this.msg(e, 'That did not work.'); this.signOpen = this.signOpen && !!this.signPass; }
        this.closeBusy = false;
    }
    handleCloseNow() {
        if (this.cantClose) { return; }
        if (this.cs.signRequired) { this.signOpen = true; this.signPass = ''; this.signComment = ''; return; }
        this.doClose();
    }
    doClose() { return this.runClose(() => closeComplaint({ recordId: this.recordId, summary: this.summary, codeId: this.codeId, password: this.signPass, comment: this.signComment })); }
    handleSignPass(event) { this.signPass = event.target.value; }
    handleSignComment(event) { this.signComment = event.target.value; }
    get signMeaning() { return this.cs.signPurpose || 'Closing ' + this.cs.complaintName; }
    get cantSign() { return this.closeBusy || !this.signPass || (this.cs.signComment && !this.signComment.trim()); }
    handleSignGo() { if (!this.cantSign) { this.doClose(); } }
    handleSignCancel() { this.signOpen = false; this.signPass = ''; }
    handleSignKey(event) { if (event.key === 'Escape') { this.handleSignCancel(); } }
    handleSendApprover() {
        if (this.cantSend) { return; }
        this.runClose(() => sendToApprover({ recordId: this.recordId, approverId: this.approverId, summary: this.summary, codeId: this.codeId, note: null }));
    }
    handleTakeBack() { this.runClose(() => takeBack({ recordId: this.recordId })); }
    handleBackAsk() { this.backAsking = true; this.backReason = ''; }
    handleBackReason(event) { this.backReason = event.target.value; }
    handleBackCancel() { this.backAsking = false; }
    handleBackKey(event) { if (event.key === 'Escape') { this.backAsking = false; } }
    get cantBack2() { return this.closeBusy || !this.backReason.trim(); }
    async handleBackSend() {
        if (this.cantBack2) { return; }
        await this.runClose(() => sendBack({ recordId: this.recordId, reason: this.backReason }));
        this.backAsking = false;
    }
    get closedLines() {
        return [
            { key: 'cb', label: 'Closed By', value: this.dash(this.cs.closedBy) },
            { key: 'co', label: 'Closed On', value: this.cs.closedOn ? new Date(this.cs.closedOn + 'T00:00:00').toLocaleDateString() : '—' },
            { key: 'cc', label: 'Conclusion Code', value: this.dash(this.cs.codeName) },
            { key: 'cr', label: 'Customer Reply', value: this.cs.replyStatus === 'Sent' ? 'Sent' : this.cs.replyStatus === 'No Reply' ? 'No reply needed' : '—' }
        ];
    }
}
