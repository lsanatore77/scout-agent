import { LightningElement, api, wire } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import { getRecord, getFieldValue } from 'lightning/uiRecordApi';
import USER_ID from '@salesforce/user/Id';
import USER_NAME from '@salesforce/schema/User.Name';
import getView from '@salesforce/apex/CqDocReview.getView';
import saveChange from '@salesforce/apex/CqDocReview.saveChange';
import submit from '@salesforce/apex/CqDocReview.submit';
import replaceFile from '@salesforce/apex/CqDocReplace.replaceFile';
import act from '@salesforce/apex/CqApprovals.act';
import people from '@salesforce/apex/CqDocPeople.people';
import getState from '@salesforce/apex/CqDocReviewers.getState';
import requestReview from '@salesforce/apex/CqDocReviewers.requestReview';
import addComment from '@salesforce/apex/CqDocReviewers.addComment';
import decide from '@salesforce/apex/CqDocReviewers.decide';
import finishMine from '@salesforce/apex/CqDocReviewers.finishMine';
import completeReview from '@salesforce/apex/CqDocReviewers.complete';

const STEPS = ['What Changed', 'Content', 'Who Is Affected', 'Approve', 'Release'];
const OBJECT = 'compliancequest__SQX_Controlled_Document__c';
const msg = (e) => (e && e.body && e.body.message) || (e && e.message) || 'Something went wrong.';
const ASK = {
    'What Changed': 'What changed in this revision?,Is this a major or minor change?',
    Content: 'What is in the file?',
    'Who Is Affected': 'Who has to be trained on this document?',
    Approve: 'Who still has to approve this?',
    Release: 'When does this become current?'
};

/**
 * Review and Approve a Controlled Document (c-cq-doc-review): step 2 of document control (Lou, 3 Dec 2026). Five steps in the
 * shared frame (c-cq-ws-shell): What Changed, Content, Who Is Affected (the training the document brings), Approve (the
 * author sends it; each approver signs Approve or Send Back with the signature seat) and Release (CQ's own: Approved, then
 * Pre-Release, then Current). Opened from the Document Inbox; embedded shows Back to Inbox.
 */
export default class CqDocReview extends NavigationMixin(LightningElement) {
    @api recordId;
    @api embedded = false;
    v; loadError = ''; error = ''; step = 0; busy = false;
    change = ''; scope = '';

    @wire(getRecord, { recordId: USER_ID, fields: [USER_NAME] }) user;
    get myName() { return getFieldValue(this.user && this.user.data, USER_NAME) || 'You'; }

    connectedCallback() {
        getView({ recordId: this.recordId }).then((v) => { this.take(v); this.step = this.firstStep(v); return this.loadReview(); })
            .catch((e) => { this.loadError = msg(e); });
    }

    // ---------------------------------------------------------------- reviews: the author asks, reviewers comment, the author resolves
    rs; pplist = []; picked = []; askNote = ''; spot = null; newText = ''; noteFor = ''; decideNote = ''; finishNote = '';
    loadReview() {
        return getState({ recordId: this.recordId }).then((s) => {
            this.rs = s;
            if (s.myStatus === 'Open' && !this.v.canEdit) { this.step = 1; }
            if (s.canAsk && !this.pplist.length) { return people().then((p) => { this.pplist = p; }); }
            return null;
        }).catch((e) => { this.error = msg(e); });
    }
    async runR(call, after) {
        this.busy = true; this.error = '';
        try { this.rs = await call(); if (after) { after(); } this.take(await getView({ recordId: this.recordId })); } catch (e) { this.error = msg(e); }
        this.busy = false;
    }
    get hasRs() { return !!this.rs; }
    get reviewNone() { return this.rs && this.rs.status === 'none'; }
    get reviewLive() { return this.rs && this.rs.status === 'In Progress'; }
    get reviewDone() { return this.rs && this.rs.status === 'Completed'; }
    get showAsk() { return !!(this.rs && this.rs.canAsk); }
    get showReviewBox() { return !!(this.rs && this.rs.status !== 'none'); }
    get commenting() { return !!(this.rs && this.rs.canComment); }
    get pins() { return this.rs ? this.rs.comments : []; }
    get pickable() { return this.pplist.filter((p) => !this.picked.includes(p.id)); }
    get pickedRows() { return this.pplist.filter((p) => this.picked.includes(p.id)).map((p) => ({ ...p, key: p.id })); }
    get hasPicked() { return this.picked.length > 0; }
    get cantAsk() { return this.busy || !this.hasPicked; }
    handlePick(event) {
        const id = event.target.value;
        if (id) { this.picked = [...this.picked, id]; }
        event.target.value = '';
    }
    handleUnpick(event) { const id = event.currentTarget.dataset.id; this.picked = this.picked.filter((x) => x !== id); }
    handleAskNote(event) { this.askNote = event.target.value; }
    handleAsk() {
        this.runR(() => requestReview({ recordId: this.recordId, reviewerIds: this.picked, note: this.askNote || null, allowedDays: null }));
    }
    handleNoReviewers() { this.go(3); }
    get reviewerRows() {
        return (this.rs ? this.rs.reviewers : []).map((r) => ({
            ...r, key: r.id, tagCls: 'cq-pill soft ' + (r.status === 'Completed' ? 'pos' : 'warn'), tag: r.status === 'Completed' ? 'Finished' : 'Reviewing'
        }));
    }
    get statusLine() {
        if (!this.rs) { return ''; }
        const open = this.rs.openCount;
        if (this.rs.status === 'In Progress') { return 'In review. ' + open + ' open ' + (open === 1 ? 'comment' : 'comments') + '.'; }
        if (this.rs.status === 'Completed') { return 'Review complete. ' + open + ' open ' + (open === 1 ? 'comment' : 'comments') + ' to merge or not accept.'; }
        return 'Review ' + this.rs.status + '.';
    }
    handleSpot(event) { this.spot = event.detail; this.newText = ''; }
    handleNewText(event) { this.newText = event.target.value; }
    get hasSpot() { return !!this.spot; }
    get spotLabel() { return this.spot ? 'Comment on page ' + this.spot.page : ''; }
    get cantAdd() { return this.busy || !this.newText.trim(); }
    handleCancelSpot() { this.spot = null; this.newText = ''; }
    handleAddComment() {
        const s = this.spot;
        this.runR(() => addComment({ recordId: this.recordId, page: s.page, x: s.x, y: s.y, text: this.newText }), () => { this.spot = null; this.newText = ''; });
    }
    handlePin(event) {
        const el = this.template.querySelector('[data-cmt="' + event.detail.id + '"]');
        if (el) { el.scrollIntoView({ block: 'nearest' }); }
    }
    get commentRows() {
        const canDecide = !!(this.rs && this.rs.canDecide);
        return this.pins.map((c) => ({
            ...c, key: c.id, where: c.page ? 'Page ' + c.page : 'General',
            tagCls: 'cq-pill soft ' + (c.resolved ? 'pos' : 'warn'), tag: c.resolved ? 'Resolved' : 'Open',
            decide: canDecide && !c.resolved, asking: this.noteFor === c.id, hasDecision: !!c.decision
        }));
    }
    get hasComments() { return this.pins.length > 0; }
    handleMerged(event) { this.runR(() => decide({ recordId: this.recordId, commentId: event.currentTarget.dataset.id, merged: true, note: null })); }
    handleNotAccepted(event) { this.noteFor = event.currentTarget.dataset.id; this.decideNote = ''; }
    handleDecideNote(event) { this.decideNote = event.target.value; }
    handleConfirmNo(event) {
        const id = event.currentTarget.dataset.id;
        this.runR(() => decide({ recordId: this.recordId, commentId: id, merged: false, note: this.decideNote }), () => { this.noteFor = ''; this.decideNote = ''; });
    }
    handleCancelNo() { this.noteFor = ''; this.decideNote = ''; }
    get iAmReviewer() { return !!(this.rs && this.rs.myStatus === 'Open'); }
    handleFinishMine() { this.runR(() => finishMine({ recordId: this.recordId, note: this.finishNote || null })); }
    handleFinishNote(event) { this.finishNote = event.target.value; }
    get canComplete() { return !!(this.rs && this.rs.canComplete); }
    handleComplete() { this.runR(() => completeReview({ recordId: this.recordId, note: null })); }
    take(v) { this.v = v; this.change = v.whatChanged || ''; this.scope = v.changeScope || ''; }
    firstStep(v) { return v.inApproval && v.mySign ? 3 : 0; }
    get ready() { return !!this.v; }
    dash(x) { return x === undefined || x === null || x === '' ? '—' : String(x); }
    day(d) { return d ? new Date(d + 'T00:00:00').toLocaleDateString() : '—'; }

    // ---------------------------------------------------------------- the frame
    get headerFields() {
        return [
            { key: 'cat', label: 'Category', value: this.dash(this.v.category) },
            { key: 'st', label: 'Status', value: this.v.status + (this.v.approvalStatus ? ' · ' + this.v.approvalStatus : '') },
            { key: 'ow', label: 'Author', value: this.dash(this.v.owner) },
            { key: 'mx', label: 'Approval', value: this.dash(this.v.matrix) }
        ];
    }
    get recordTitle() { return this.v.name + ' · ' + this.dash(this.v.title); }
    get approved() { return ['Approved', 'Pre-Release', 'Current'].includes(this.v.status); }
    get sent() { return this.v.inApproval || this.approved || !!this.v.approvalStatus; }
    get written() { return !!(this.v.whatChanged && this.v.whatChanged.trim()); }
    get subs() {
        const v = this.v;
        return [
            this.written ? (v.changeScope || 'Written') : (v.prevId ? 'Not Written' : 'First Revision'),
            v.hasFile ? 'File Attached' : 'No File',
            v.reqs.length ? v.reqs.length + (v.reqs.length === 1 ? ' Role' : ' Roles') : 'No Training',
            this.approved ? 'Approved' : v.inApproval ? 'In Approval' : v.approvalStatus === 'Rejected' ? 'Sent Back' : 'Not Sent',
            v.status
        ];
    }
    get doneFlags() { return [this.written || !this.v.prevId, this.v.hasFile, true, this.approved, this.v.status === 'Current']; }
    get railSteps() { return STEPS.map((label, i) => ({ label, sub: this.subs[i], done: this.doneFlags[i] && (i < 2 || this.sent || i === 2), active: i === this.step })); }
    get progress() { return this.doneFlags.filter((x, i) => x && (i < 2 || this.sent || i === 2)).length + ' of ' + STEPS.length + ' steps complete'; }
    get askStep() { return STEPS[this.step]; }
    get askSuggestions() { return ASK[STEPS[this.step]]; }
    get nextLabel() { return this.step < STEPS.length - 1 ? 'Next: ' + STEPS[this.step + 1] : 'Next'; }
    get cantBack() { return this.step === 0; }
    get cantNext() { return this.step >= STEPS.length - 1; }
    go(i) { this.step = i; this.error = ''; }
    handleStep(event) { this.go(Number(event.detail)); }
    handleBack() { if (this.step > 0) { this.go(this.step - 1); } }
    handleNext() { if (this.step < STEPS.length - 1) { this.go(this.step + 1); } }
    handleClose() { this.dispatchEvent(new CustomEvent('close')); }
    handleOpenRecord() {
        this[NavigationMixin.Navigate]({ type: 'standard__recordPage', attributes: { recordId: this.recordId, objectApiName: OBJECT, actionName: 'view' } });
    }
    handleOpenPrev() {
        this[NavigationMixin.Navigate]({ type: 'standard__recordPage', attributes: { recordId: this.v.prevId, objectApiName: OBJECT, actionName: 'view' } });
    }
    // Replace File: the author swaps in the edited PDF or Word file; the viewer and the comparison are rebuilt for the new version.
    swapping = false; swapBusy = false;
    get fileAccept() { return '.pdf,.docx'; }
    get showViewer() { return this.v.hasFile && !this.swapping; }
    handleReplaced(event) {
        const files = event.detail.files || [];
        if (!files.length) { return; }
        this.error = ''; this.swapBusy = true; this.swapping = true;
        replaceFile({ recordId: this.recordId, versionId: files[0].contentVersionId })
            .then(() => getView({ recordId: this.recordId }))
            .then((v) => { this.v = v; })
            .catch((e) => { this.error = msg(e); })
            .then(() => { this.swapBusy = false; this.swapping = false; });
    }
    handleOpenFile() {
        this[NavigationMixin.Navigate]({ type: 'standard__namedPage', attributes: { pageName: 'filePreview' }, state: { selectedRecordId: this.v.fileId } });
    }

    get showChange() { return this.step === 0; }
    get showContent() { return this.step === 1; }
    get showWho() { return this.step === 2; }
    get showApprove() { return this.step === 3; }
    get showRelease() { return this.step === 4; }

    // ---------------------------------------------------------------- 1 What Changed
    get firstRev() { return !this.v.prevId; }
    get sugScope() { return this.firstRev ? 'Major Change' : null; }
    get sugWhy() {
        return this.firstRev ? 'This is the first revision of ' + this.v.docNumber + ', so there is nothing earlier to compare it with.'
            : 'Compare it with ' + this.v.prevName + ' (' + this.v.prevStatus + ') and say what is different.';
    }
    get changeNote() { return this.firstRev ? 'Optional for a first revision. A line such as "Initial release" is enough.' : 'Required before it can be sent for approval.'; }
    get scopeOpts() {
        return ['Major Change', 'Minor Change'].map((s) => ({
            id: s, label: s, cls: 'cq-chip' + (this.sugScope === s ? ' ai' : ''), pressed: String(this.scope === s), off: !this.v.canEdit
        }));
    }
    get locked() { return !this.v.canEdit; }
    get unsaved() { return this.change !== (this.v.whatChanged || '') || this.scope !== (this.v.changeScope || ''); }
    get cantSave() { return this.busy || !this.unsaved || this.locked; }
    handleChange(event) { this.change = event.target.value; }
    handleScope(event) { if (this.v.canEdit) { const s = event.currentTarget.dataset.id; this.scope = this.scope === s ? '' : s; } }
    handleSave() {
        this.run(() => saveChange({ recordId: this.recordId, whatChanged: this.change, changeScope: this.scope || null }));
    }
    async run(call) {
        this.busy = true; this.error = '';
        try { this.take(await call()); } catch (e) { this.error = msg(e); }
        this.busy = false;
    }

    // ---------------------------------------------------------------- 2 Content
    get fileLine() { return this.v.hasFile ? this.v.fileName : 'No file is attached yet.'; }
    get hasPrev() { return !!this.v.prevId; }
    get prevLine() { return this.v.prevName + ' · ' + this.v.prevStatus; }

    // ---------------------------------------------------------------- 3 Who Is Affected
    get reqRows() {
        return this.v.reqs.map((r) => ({ ...r, key: r.id, tag: r.optional ? 'Optional' : 'Required', tagCls: 'cq-pill soft ' + (r.optional ? 'neu' : 'warn'), more: r.refresher ? 'Refresher required' : '' }));
    }
    get hasReqs() { return this.v.reqs.length > 0; }
    get pendingLine() { return this.v.pendingTraining ? this.v.pendingTraining + ' training ' + (this.v.pendingTraining === 1 ? 'assignment is' : 'assignments are') + ' pending for this document.' : ''; }
    get whoWhy() {
        return this.hasReqs ? 'These job functions are trained on this document when it is released.'
            : 'No job function is linked to this document, so nobody is assigned training when it is released.';
    }

    // ---------------------------------------------------------------- 4 Approve
    get canSend() { return this.v.canEdit; }
    get hasBlockers() { return this.v.blockers.length > 0; }
    get blockerRows() { return this.v.blockers.map((b) => ({ key: b, text: b })); }
    get cantSend() { return this.busy || this.hasBlockers; }
    handleSend() { this.run(() => submit({ recordId: this.recordId })); }
    get stepRows() {
        return this.v.steps.map((s) => ({
            ...s, key: s.id, seatLine: s.seat || 'Approver', who: this.dash(s.person),
            tagCls: 'cq-pill soft ' + (s.status === 'Open' ? 'warn' : s.status === 'Approved' ? 'pos' : s.status === 'Rejected' ? 'crit' : 'neu'),
            tag: s.status === 'Open' ? 'Waiting' : s.status === 'Rejected' ? 'Sent Back' : s.status
        }));
    }
    get hasSteps() { return this.v.steps.length > 0; }
    get signedRows() {
        return this.v.signed.map((s, i) => ({ ...s, key: 's' + i, when: new Date(s.at).toLocaleString(), what: s.action === 'reject' ? 'Sent Back' : s.action === 'approve' ? 'Approved' : s.action }));
    }
    get hasSigned() { return this.v.signed.length > 0; }
    get mySign() { return this.v.mySign; }
    get signActions() {
        return [
            { action: 'approve', label: 'Approve', doing: 'Approving', signing: 'approving' },
            { action: 'reject', label: 'Send Back', doing: 'Sending back', signing: 'sending it back', needsComment: true, commentWhy: 'Say what needs more work before it can be approved.' }
        ];
    }
    get signMeaning() { return 'approve this ' + (this.v.myStepWhat || 'release').toLowerCase(); }
    signSubmit = async ({ ref, action, comment, password }) => {
        await act({ stepId: ref, action, comment, password });
        this.take(await getView({ recordId: this.recordId }));
        this.step = this.v.status === 'Draft' ? 3 : 4;
    };

    // ---------------------------------------------------------------- 5 Release
    get releaseLine() {
        switch (this.v.status) {
            case 'Draft': return this.v.inApproval ? 'Waiting for approval. Nothing is released until every approver has signed.' : 'A draft. It is not released until it is approved.';
            case 'Approved': return 'Approved. CQ releases it on its effective date.';
            case 'Pre-Release': return 'Approved and waiting for its effective date. CQ’s scheduler makes it Current.';
            case 'Current': return 'Current. This is the revision people work from.';
            default: return this.v.status;
        }
    }
    get relRows() {
        return [
            { key: 'st', label: 'Status', value: this.v.status },
            { key: 'ap', label: 'Approved On', value: this.day(this.v.dateApproved) },
            { key: 'ef', label: 'Effective', value: this.day(this.v.effectiveDate) },
            { key: 'nr', label: 'Next Review', value: this.day(this.v.nextReview) }
        ];
    }
}
