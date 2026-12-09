import { LightningElement, api, wire } from 'lwc';
import { CurrentPageReference } from 'lightning/navigation';
import { notifyRecordUpdateAvailable } from 'lightning/uiRecordApi';
import { askPolicies } from 'c/cqEsign';
import getView from '@salesforce/apex/CqComplaintWorkspace.getView';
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
import loadSteps from '@salesforce/apex/CqComplaintSteps.load';
import verifyStep from '@salesforce/apex/CqComplaintSteps.verify';
import sendStepBack from '@salesforce/apex/CqComplaintSteps.sendBack';
import reassignStep from '@salesforce/apex/CqComplaintSteps.reassign';

// After triage (Lou, 8 Dec 2026): the owner's Overview, Respond to Customer, and Verification with the close inside it
const STEPS = ['Overview', 'Respond to Customer', 'Verification'];
const GLANCE = 'Complaint at a Glance';
const ASK = {
    'Overview': 'Where does this complaint stand?,What is still open?,What else is open on this lot?',
    'Verification': 'Is anything missing before I close this?,Summarize what each step found',
    'Complaint at a Glance': 'Summarize this complaint,What else is open on this lot?'
};
// Verify is our own action on the complaint, signed when CQ's policy asks (CqComplaintSteps)
const SIGN_KEY = 'compliancequest__SQX_Complaint__c';
const VERIFY = 'verifystep';

/**
 * CQ.AI Complaint workspace after triage (Lou, 8 Dec 2026). While CQ has the complaint in Triage, c-cq-complaint-triage
 * shows instead (the decision, reportability and who does each step are made there). After it, three steps in the shared
 * frame (c-cq-ws-shell): Overview, the owner's page with every CQ step in one table (c-cq-complaint-steps: open any step,
 * reassign one that is not complete); Respond to Customer, the reply; and Verification, the same table once every step is
 * complete, where the owner verifies each step or sends it back, then closes the complaint below it.
 */
export default class CqComplaintWorkspace extends LightningElement {
    @api recordId;
    v;
    st;              // the steps (CqComplaintSteps.View)
    loadError;
    error;
    notice;
    step = 0;
    seen = { 0: true };
    placed = false;
    glanceOpen = false;
    stepBusy = false;
    // steps: reassign, verify and send back
    reStepId;
    reWho = '';
    backStepId;
    backStepWhy = '';
    verifyStepId;
    verifyOpen = false;
    // Respond and Close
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

    /**
     * c__step=triage in the link (the Inbox sets it when it opens a complaint in Triage, Lou 8 Dec 2026): the triage screen
     * starts loading at once instead of after this component has read the stage, which saves one wait. Once the stage is
     * read it decides, so a stale link still lands on the right screen.
     */
    triageHint = false;
    @wire(CurrentPageReference) setRef(ref) { this.triageHint = !!ref && !!ref.state && ref.state.c__step === 'triage'; }
    connectedCallback() { this.load(); }
    // A textarea's value is set here: binding value={...} on a textarea can leave it blank when the text arrives after first paint.
    renderedCallback() {
        const put = (el, text) => {
            if (el && el.value !== (text || '') && this.template.activeElement !== el) { el.value = text || ''; }
        };
        put(this.template.querySelector('textarea.letter'), this.body);
        put(this.template.querySelector('textarea.closesum'), this.summary);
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
    async loadSteps() {
        try { this.st = await loadSteps({ recordId: this.recordId }); }
        catch (e) { this.error = this.msg(e, 'Could not read the steps.'); }
    }
    async load() {
        try {
            this.v = await getView({ recordId: this.recordId });
            this.loadError = undefined;
            if (this.v.stage === 'Triage') { return; }
            await Promise.all([this.cs ? Promise.resolve() : this.loadState(), this.loadSteps()]);
            // the page opens on Verification once CQ has every step complete, and after the close
            if (!this.placed) {
                this.placed = true;
                if (this.v.stage === 'Verification' || (this.st && this.st.closed)) { this.go(2); }
            }
        } catch (e) { this.loadError = this.msg(e, 'Could not read this complaint.'); }
    }
    msg(e, f) { return (e && e.body && e.body.message) || (e && e.message) || f; }
    dash(x) { return x === undefined || x === null || x === '' ? '—' : String(x); }
    href(id) { return '/lightning/r/' + id + '/view'; }

    get ready() { return !!this.v; }
    /** Triage (Lou, 7 Dec 2026): c-cq-complaint-triage shows while CQ has the complaint in Triage; finishing it reloads into the Overview. */
    get isTriage() { return this.v ? this.v.stage === 'Triage' : this.triageHint && !this.loadError; }
    get showWorkspace() { return !!this.v && this.v.stage !== 'Triage'; }
    async handleTriageDone() { await this.load(); this.go(0); }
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
    get hasSt() { return !!this.st; }
    get stepCount() { return this.st ? this.st.rows.length : 0; }
    get overviewDone() { return !!this.st && this.st.allComplete; }
    get overviewSub() {
        if (!this.st) { return '…'; }
        if (!this.stepCount) { return 'No Steps'; }
        return this.st.completeCount + ' of ' + this.stepCount + ' Complete';
    }
    get verifySub() {
        if (this.isClosed) { return this.closeSub; }
        if (!this.st) { return '…'; }
        if (!this.st.inVerification) { return 'After Every Step'; }
        if (this.cs && this.cs.asked) { return this.closeSub; }
        return this.st.verifiedCount + ' of ' + this.stepCount + ' Verified';
    }
    get railSteps() {
        const subs = [this.overviewSub, this.replySub, this.verifySub];
        const done = [this.overviewDone, this.replyDone, this.isClosed];
        return STEPS.map((label, i) => ({ label, sub: subs[i], done: done[i], active: i === this.step }));
    }
    get reportedLine() { return this.dash(this.v.accountName) + (this.v.awareDate ? ' · ' + new Date(this.v.awareDate + 'T00:00:00').toLocaleDateString(undefined, { month: 'short', day: 'numeric' }) : ''); }
    get hasRelated() { return this.v.related && this.v.related.length > 0; }
    get relatedRows() { return (this.v.related || []).map((r) => ({ ...r, href: this.href(r.id), line: r.kind + (r.title ? ': ' + r.title : '') })); }
    get decidedText() { return this.v.resolution ? this.v.resolution + (this.v.complaintType ? ' · ' + this.v.complaintType : '') : 'Not Decided'; }
    get progress() { return [this.overviewDone, this.replyDone, this.isClosed].filter((x) => x).length + ' of ' + STEPS.length + ' steps complete'; }
    get blocker() { return null; }
    get nextLabel() { return 'Next'; }
    get cantBack() { return this.step === 0; }
    get cantNext() { return this.step >= STEPS.length - 1; }
    get askStep() { return this.glanceOpen ? GLANCE : STEPS[this.step]; }
    get askSuggestions() { return ASK[this.askStep]; }
    get glanceLink() { return GLANCE; }
    handleGlance() { this.glanceOpen = true; }
    handleGlanceClose() { this.glanceOpen = false; }
    handleGlanceKey(event) { if (event.key === 'Escape') { this.glanceOpen = false; } }
    go(i) { this.treeStepId = undefined; this.step = i; this.seen = { ...this.seen, [i]: true }; this.error = undefined; this.notice = undefined; }
    handleStep(event) { this.go(Number(event.detail)); }
    handleBack() { if (this.step > 0) { this.go(this.step - 1); } }
    handleNext() { if (this.step < STEPS.length - 1) { this.go(this.step + 1); } }

    // ---------------------------------------------------------------- step 1: Overview
    get showOverview() { return this.step === 0; }
    // a decision tree step opens here, in place of the Overview's table; Back or finishing returns to the table
    treeStepId;
    get showTree() { return this.step === 0 && !!this.treeStepId; }
    get showOverviewBody() { return this.step === 0 && !this.treeStepId; }
    handleOpenTree(event) { this.go(0); this.treeStepId = event.detail; }
    handleTreeBack() { this.treeStepId = undefined; }
    async handleTreeDone() {
        this.treeStepId = undefined;
        this.notice = 'Decision tree saved. CQ completed the step.';
        await this.loadSteps();
        try { await notifyRecordUpdateAvailable([{ recordId: this.recordId }]); } catch (e) { /* refreshes later */ }
        this.v = await getView({ recordId: this.recordId });
        this.loadState();
    }
    get hasStandsOut() { return !!this.v.standsOut; }
    get stepRows() { return this.st ? this.st.rows : []; }
    get canWorkSteps() { return !!this.st && this.st.canWork; }
    get overviewTag() {
        if (!this.st) { return { text: '…', cls: 'cq-pill soft neu' }; }
        return this.st.allComplete ? { text: 'All Complete', cls: 'cq-pill soft pos' } : { text: this.overviewSub, cls: 'cq-pill soft warn' };
    }
    get overviewNote() {
        if (!this.st) { return ''; }
        if (this.st.allComplete && this.stepCount) { return 'Every step is complete. Verify each one on the Verification page, then close the complaint there.'; }
        return 'Open a step to work on it, as its assignee would. When every step is complete, CQ moves the complaint to Verification.';
    }
    /** Product History Review: completed here (c-cq-phr-complete), as before, while its step is open */
    get phrOpen() { return !!this.v.phrId && !this.v.phrComplete; }
    handleStepOpen(event) { window.location.assign(this.href(event.detail)); }
    async runStep(fn, okText) {
        this.stepBusy = true; this.error = undefined; this.notice = undefined;
        try {
            this.st = await fn();
            this.notice = okText;
            try { await notifyRecordUpdateAvailable([{ recordId: this.recordId }]); } catch (e) { /* refreshes later */ }
            this.loadState();
            return true;
        } catch (e) { this.error = this.msg(e, 'That did not work.'); return false; }
        finally { this.stepBusy = false; }
    }
    rowOf(id) { return (this.stepRows || []).find((r) => r.id === id) || {}; }
    get peopleOpts() { return ((this.st && this.st.people) || []).map((p) => ({ value: p.value, label: p.label, selected: p.value === this.reWho })); }
    get reOpen() { return !!this.reStepId; }
    get reTitle() { return 'Reassign ' + (this.rowOf(this.reStepId).name || 'Step'); }
    get cantRe() { return this.stepBusy || !this.reWho; }
    handleReassign(event) { this.reStepId = event.detail; this.reWho = this.rowOf(event.detail).assigneeId || ''; }
    handleReWho(event) { this.reWho = event.target.value; }
    handleReCancel() { this.reStepId = undefined; }
    handleReKey(event) { if (event.key === 'Escape') { this.reStepId = undefined; } }
    async handleReSave() {
        if (this.cantRe) { return; }
        const name = this.rowOf(this.reStepId).name;
        if (await this.runStep(() => reassignStep({ stepId: this.reStepId, userId: this.reWho }), name + ' reassigned.')) { this.reStepId = undefined; }
    }

    // ---------------------------------------------------------------- step 3: Verification
    get showVerification() { return this.step === 2 && !!this.cs && !!this.st; }
    get inVerification() { return !!this.st && this.st.inVerification; }
    get notYetVerification() { return !!this.st && !this.st.inVerification && !this.st.closed; }
    get waitLine() {
        return 'Verification opens when every step is complete. ' + this.st.completeCount + ' of ' + this.stepCount + ' steps are complete so far.';
    }
    get verifyPills() {
        if (!this.st) { return []; }
        const out = [{ k: 'c', text: this.st.completeCount + ' complete', cls: 'cq-pill soft ' + (this.st.allComplete ? 'pos' : 'warn') }];
        out.push({ k: 'v', text: this.st.verifiedCount + ' verified', cls: 'cq-pill soft ' + (this.st.allVerified ? 'pos' : 'neu') });
        const left = this.stepCount - this.st.verifiedCount;
        if (left > 0 && this.st.allComplete) { out.push({ k: 'l', text: left + ' to verify', cls: 'cq-pill soft warn' }); }
        return out;
    }
    get verifySignKey() { return SIGN_KEY; }
    get verifyActions() { return [{ action: VERIFY, label: 'Verify', doing: 'Verifying', signing: 'verifying ' + (this.rowOf(this.verifyStepId).name || 'the step') }]; }
    get verifyFor() { return this.rowOf(this.verifyStepId).name || ''; }
    async handleVerify(event) {
        const id = event.detail;
        this.verifyStepId = id;
        let p = {};
        try { p = ((await askPolicies(this.recordId, [VERIFY], SIGN_KEY)) || {})[VERIFY] || {}; } catch (e) { p = { unknown: true }; }
        if (p.required || p.unknown) { this.verifyOpen = true; return; }
        await this.runStep(() => verifyStep({ stepId: id, comment: null, password: null }), this.rowOf(id).name + ' verified.');
    }
    /** The seat signs and verifies in one request; a refusal is thrown back so the seat shows it. */
    verifySubmit = async (detail) => {
        const name = this.rowOf(this.verifyStepId).name;
        this.st = await verifyStep({ stepId: this.verifyStepId, comment: detail.comment, password: detail.password });
        this.verifyOpen = false;
        this.notice = name + ' verified.';
        this.loadState();
    };
    handleVerifyClose() { this.verifyOpen = false; }
    handleVerifyKey(event) { if (event.key === 'Escape') { this.verifyOpen = false; } }
    get stepBackOpen() { return !!this.backStepId; }
    get stepBackTitle() { return 'Send Back ' + (this.rowOf(this.backStepId).name || 'Step'); }
    get stepBackWho() { return this.rowOf(this.backStepId).assignee || 'its assignee'; }
    get cantStepBack() { return this.stepBusy || !this.backStepWhy.trim(); }
    handleStepBack(event) { this.backStepId = event.detail; this.backStepWhy = ''; }
    handleStepBackWhy(event) { this.backStepWhy = event.target.value; }
    handleStepBackCancel() { this.backStepId = undefined; }
    handleStepBackKey(event) { if (event.key === 'Escape') { this.backStepId = undefined; } }
    async handleStepBackSend() {
        if (this.cantStepBack) { return; }
        const name = this.rowOf(this.backStepId).name;
        if (await this.runStep(() => sendStepBack({ stepId: this.backStepId, reason: this.backStepWhy }), name + ' was sent back to ' + this.stepBackWho + '.')) {
            this.backStepId = undefined;
            this.v = await getView({ recordId: this.recordId });
        }
    }

    // ---------------------------------------------------------------- step 2: Respond to Customer
    get hasCs() { return !!this.cs; }
    get replyDone() { return !!this.cs && (this.cs.replyStatus === 'Sent' || this.cs.replyStatus === 'No Reply'); }
    get replySub() {
        if (!this.cs) { return '…'; }
        if (this.cs.replyStatus === 'Sent') { return 'Sent' + (this.cs.sentOn ? ' ' + new Date(this.cs.sentOn).toLocaleDateString(undefined, { month: 'numeric', day: 'numeric' }) : ''); }
        if (this.cs.replyStatus === 'No Reply') { return 'No Reply Needed'; }
        return this.cs.saved ? 'Draft Saved' : 'Draft · Not Sent';
    }
    get showRespond() { return this.step === 1 && !!this.cs; }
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

    // ---------------------------------------------------------------- Close, on the Verification step
    get isClosed() { return !!this.cs && this.cs.closed; }
    get closeSub() {
        if (!this.cs) { return '…'; }
        if (this.cs.closed) { return 'Closed' + (this.cs.closedOn ? ' ' + new Date(this.cs.closedOn + 'T00:00:00').toLocaleDateString(undefined, { month: 'numeric', day: 'numeric' }) : ''); }
        if (this.cs.asked) { return 'With ' + (this.cs.approverName || 'Approver'); }
        return this.cs.allDone ? 'Ready to Close' : 'Not Ready';
    }
    get showCloseForm() { return !this.cs.closed && this.inVerification; }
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
            this.loadSteps();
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
