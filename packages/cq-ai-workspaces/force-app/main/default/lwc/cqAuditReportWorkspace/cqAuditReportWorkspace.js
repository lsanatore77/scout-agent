import { LightningElement, api } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import load from '@salesforce/apex/CqAuditReport.load';
import saveSummary from '@salesforce/apex/CqAuditReport.saveSummary';
import createReport from '@salesforce/apex/CqAuditReport.createReport';
import editReport from '@salesforce/apex/CqAuditReport.editReport';
import decideReport from '@salesforce/apex/CqAuditReport.decideReport';
import submitReport from '@salesforce/apex/CqAuditReport.submitReport';
import issueReport from '@salesforce/apex/CqAuditReport.issueReport';
import completeAudit from '@salesforce/apex/CqAuditReport.completeAudit';
import setDueDate from '@salesforce/apex/CqAuditReport.setDueDate';
import verifyFinding from '@salesforce/apex/CqAuditReport.verifyFinding';
import closeAudit from '@salesforce/apex/CqAuditReport.closeAudit';

// the Report workspace's steps (Lou, 29 Dec 2026)
const STEPS = ['Summary', 'Report and Approval', 'Responses', 'Verify and Close'];
const S_SUMMARY = 0, S_REPORT = 1, S_RESPONSES = 2, S_VERIFY = 3;
const TONE = { Critical: 'crit', Major: 'crit', Minor: 'warn' };
const SIGN_KEY = 'compliancequest__SQX_Audit__c';
const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/**
 * Audit Workspace, Report: after the closing meeting. In the CQ.AI frame (c-cq-ws-shell), beside the Conduct workspace
 * on the audit page (c-cq-audit-workspaces switches between them). Everything is CQ's own records: the audit's
 * Executive Summary, its Audit Report (approval, issue), each finding's due date and Finding Response, and closing.
 */
export default class CqAuditReportWorkspace extends NavigationMixin(LightningElement) {
    @api recordId;
    data;
    loadError;
    error;
    step;
    saving = false;
    summaryDraft = '';
    summaryDirty = false;

    connectedCallback() { this.refresh(); }
    async refresh() {
        try {
            this.take(await load({ auditId: this.recordId }));
            this.loadError = undefined;
            if (this.step === undefined) { this.step = this.firstOpenStep(); }
        } catch (e) { this.loadError = this.msg(e); }
    }
    take(d) {
        this.data = d;
        if (!this.summaryDirty) { this.summaryDraft = d.summary || ''; }
    }
    get ready() { return !!this.data; }

    // ------------------------------------------------------------------ the frame
    get recordName() { return this.data ? this.data.name : ''; }
    get headerFields() {
        const d = this.data;
        const s = d.score;
        return [
            { key: 'title', label: 'Title', value: d.title },
            { key: 'loc', label: 'Location', value: d.location },
            { key: 'dates', label: 'Dates', value: this.dates },
            { key: 'lead', label: 'Lead Auditor', value: d.lead },
            { key: 'status', label: 'Status', value: d.status },
            { key: 'stage', label: 'Stage', value: d.stage },
            { key: 'score', label: 'Audit Score', value: s === null || s === undefined ? null : this.fmt(s),
                tone: s === null || s === undefined ? undefined : s >= 90 ? 'pos' : s >= 75 ? 'warn' : 'crit' }
        ];
    }
    get latestReport() { return this.data && this.data.reports.length ? this.data.reports[0] : null; }
    get needResponse() { return this.data.findings.filter((f) => f.responseRequired && !f.closed); }
    get openFindings() { return this.data.findings.filter((f) => !f.closed); }
    get stepDone() {
        const d = this.data;
        const r = this.latestReport;
        return [
            !!(d.summary && d.summary.trim()),
            !!(r && r.issued),
            this.needResponse.every((f) => f.responseApproved),
            d.findings.length > 0 ? this.openFindings.length === 0 && (d.status === 'Closed') : d.status === 'Closed'
        ];
    }
    firstOpenStep() {
        if (!this.data.closingHeld) { return S_SUMMARY; }
        const i = this.stepDone.findIndex((x) => !x);
        return i < 0 ? S_VERIFY : i;
    }
    get railSteps() {
        const d = this.data;
        const r = this.latestReport;
        const overdue = d.findings.filter((f) => f.overdue).length;
        const waiting = this.needResponse.filter((f) => !f.responseApproved).length;
        const subs = [
            d.summary && d.summary.trim() ? 'Written' : 'Not Written',
            !r ? 'No Report Yet' : r.issued ? 'Issued' : r.approval === 'Approved' ? 'Approved, Not Issued' : r.approval === 'Rejected' ? 'Rejected' : r.submitted ? 'In Approval' : 'Draft',
            overdue ? `${overdue} Overdue` : waiting ? `${waiting} Awaiting Response` : 'All Responded',
            d.status === 'Closed' ? 'Closed' : this.openFindings.length ? `${this.openFindings.length} Open` : 'Ready to Close'
        ];
        const done = this.stepDone;
        return STEPS.map((label, i) => ({ label, sub: subs[i], done: done[i], active: i === this.step,
            alert: i === S_RESPONSES && overdue > 0, locked: !d.closingHeld }));
    }
    get progress() { return this.stepDone.filter((x) => x).length + ' of ' + STEPS.length + ' review steps done'; }
    get stepName() { return STEPS[this.step]; }
    get cantBack() { return this.step === 0 || !this.data.closingHeld; }
    get cantNext() { return this.step >= STEPS.length - 1 || !this.data.closingHeld; }
    handleStep(e) { this.go(Number(e.detail)); }
    handleBack() { if (this.step > 0) { this.go(this.step - 1); } }
    handleNext() { if (this.step < STEPS.length - 1) { this.go(this.step + 1); } }
    go(i) { if (!this.data.closingHeld) { return; } this.step = i; this.error = undefined; }
    handleShellOpen(e) { this.navTo(e.detail); }
    get locked() { return !this.data.closingHeld; }
    get onSummary() { return !this.locked && this.step === S_SUMMARY; }
    get onReport() { return !this.locked && this.step === S_REPORT; }
    get onResponses() { return !this.locked && this.step === S_RESPONSES; }
    get onVerify() { return !this.locked && this.step === S_VERIFY; }
    get blocker() {
        if (!this.onVerify || !this.data.editable || this.data.status === 'Closed') { return null; }
        const n = this.openFindings.length;
        return n ? `${this.plural(n, 'finding', 'findings')} still open before the audit can close.` : null;
    }
    get canCloseAudit() { return this.onVerify && this.data.editable && this.data.status !== 'Closed'; }
    get cantCloseAudit() { return this.saving || this.openFindings.length > 0; }

    // ------------------------------------------------------------------ Summary
    get findingCounts() {
        const d = this.data;
        const by = (key) => {
            const m = {};
            d.findings.forEach((f) => { const k = f[key] || 'Not set'; m[k] = (m[k] || 0) + 1; });
            return Object.keys(m).map((k) => ({ key: key + k, text: `${m[k]} ${k}` }));
        };
        return { types: by('findingType'), outcomes: by('outcome') };
    }
    get hasFindings() { return this.data.findings.length > 0; }
    get findingTotal() { return this.plural(this.data.findings.length, 'finding', 'findings'); }
    get scoreText() { return this.data.score === null || this.data.score === undefined ? '—' : this.fmt(this.data.score); }
    get scoreCls() {
        const s = this.data.score;
        return 'bigscore ' + (s === null || s === undefined ? 'neu' : s >= 90 ? 'pos' : s >= 75 ? 'warn' : 'crit');
    }
    summaryInput(e) { this.summaryDraft = e.target.value; this.summaryDirty = true; }
    get cantSaveSummary() { return this.saving || !this.summaryDirty || !this.data.editable; }
    get summaryLocked() { return !this.data.editable || this.saving; }
    async saveSummaryClick() {
        await this.run(() => saveSummary({ auditId: this.recordId, summary: this.summaryDraft }), 'Summary saved.');
        this.summaryDirty = false;
        if (this.data) { this.summaryDraft = this.data.summary || ''; }
    }

    // ------------------------------------------------------------------ Report and Approval
    get reportRows() {
        return this.data.reports.map((r) => ({
            ...r,
            statusCls: 'cq-pill soft ' + (r.issued ? 'pos' : r.approval === 'Rejected' ? 'crit' : r.submitted ? 'ready' : 'neu'),
            statusText: r.issued ? 'Issued' : r.status || 'Draft',
            approvalText: r.approval && r.approval !== '-' ? r.approval : 'Not submitted',
            canSubmit: this.data.editable && r.draft,
            canDecide: !!r.myStepId,
            waitingText: r.submitted && !r.issued && !r.myStepId ? (r.waitingFor ? `Waiting for ${r.waitingFor} to approve.` : 'Waiting for approval.') : null,
            fileId: r.draft ? null : r.fileId,   // a draft is previewed as it is now; the PDF is what was sent
            canIssue: this.data.editable && !r.issued && (r.approval === 'Approved' || r.status === 'Complete')
        }));
    }
    get hasReports() { return this.data.reports.length > 0; }
    get canCreateReport() {
        const r = this.latestReport;
        return this.data.editable && (!r || r.approval === 'Rejected');
    }
    reportOpen = false;
    rdraft = {};
    openReport() {
        this.rdraft = { description: this.data.summary || '', approverId: null, contactId: this.data.contactId || null, distribute: true };
        this.reportOpen = true; this.error = undefined;
    }
    editReport(e) {
        const r = this.data.reports.find((x) => x.id === e.currentTarget.dataset.id);
        this.rdraft = { id: r.id, description: r.description || '', approverId: r.approverId || null, contactId: r.contactId || null, distribute: r.distribute };
        this.reportOpen = true; this.error = undefined;
    }
    get reportTitle() { return this.rdraft.id ? 'Edit Report' : 'Create Report'; }
    get reportSave() { return this.rdraft.id ? 'Save' : 'Create Report'; }
    closeReport() { this.reportOpen = false; this.error = undefined; }
    rDescription(e) { this.rdraft = { ...this.rdraft, description: e.target.value }; }
    rApprover(e) { this.rdraft = { ...this.rdraft, approverId: (e.detail && e.detail.recordId) || null }; }
    rContact(e) { this.rdraft = { ...this.rdraft, contactId: (e.detail && e.detail.recordId) || null }; }
    rDistribute(e) { this.rdraft = { ...this.rdraft, distribute: e.target.checked }; }
    get cantSaveReport() { return this.saving || !this.rdraft.approverId || !this.rdraft.description || !this.rdraft.description.trim(); }
    async saveReport() {
        const { id, description, approverId, contactId, distribute } = this.rdraft;
        const ok = await this.run(() => (id ? editReport({ reportId: id, description, approverId, contactId, distribute })
            : createReport({ auditId: this.recordId, description, approverId, contactId, distribute })), id ? 'Report saved.' : 'Report created.');
        if (ok) { this.reportOpen = false; }
    }
    submitClick(e) {
        const id = e.currentTarget.dataset.id;
        this.run(() => submitReport({ reportId: id }), 'Report submitted for approval.');
    }
    /** The report as it would look now, over the page like Open PDF (Lou, 29 Dec 2026). */
    preview;
    previewClick(e) { this.preview = this.data.reports.find((x) => x.id === e.currentTarget.dataset.id); }
    closePreview() { this.preview = undefined; }
    get previewTitle() { return `${this.preview.name} ${this.data.name} Audit Report (preview)`; }
    /** The PDF that was sent for approval. */
    openFile(e) {
        this[NavigationMixin.Navigate]({ type: 'standard__namedPage', attributes: { pageName: 'filePreview' },
            state: { selectedRecordId: e.currentTarget.dataset.id } });
    }
    // the approver's decision, signed in a pop-up when CQ's policy asks (docs/esignature.md)
    // CQ's own signature actions for an audit report; the decision itself is approve or reject
    decideFor;
    signKey = SIGN_KEY;
    decideActions = [
        { action: 'approvereport', label: 'Approve', doing: 'Approving', signing: 'approving' },
        { action: 'rejectreport', label: 'Reject', doing: 'Rejecting', signing: 'rejecting', needsComment: true, commentWhy: 'Say why you are rejecting it.' }
    ];
    openDecide(e) { this.decideFor = this.data.reports.find((x) => x.id === e.currentTarget.dataset.id); this.error = undefined; }
    closeDecide() { this.decideFor = undefined; }
    get decideText() { return `${this.decideFor.name}: ${this.data.title || this.data.name}`; }
    decideSubmit = async (detail) => {
        const action = detail.action === 'approvereport' ? 'approve' : 'reject';
        const d = await decideReport({ reportId: this.decideFor.id, stepId: this.decideFor.myStepId, action,
            comment: detail.comment, password: detail.password });
        this.take(d);
        this.decideFor = undefined;
        this.dispatchEvent(new ShowToastEvent({ title: action === 'approve' ? 'Report approved.' : 'Report rejected.', variant: 'success' }));
    };
    issueClick(e) {
        const id = e.currentTarget.dataset.id;
        // two saves, as CQ does it: the report first, then completing the audit issues it and opens the findings
        this.run(async () => { await issueReport({ reportId: id }); return completeAudit({ reportId: id }); }, 'Report issued. The audit is complete and its findings are open for response.');
    }

    // ------------------------------------------------------------------ Responses
    get responseRows() {
        return this.needResponse.map((f) => ({
            ...f,
            typeCls: 'cq-pill soft ' + (TONE[f.findingType] || 'neu'),
            dueText: f.dueDate || '',
            respText: f.responseId ? `${f.responseName} · ${f.responseStatus || 'Draft'}${f.responseApproval && f.responseApproval !== '-' ? ' · ' + f.responseApproval : ''}` : 'No response yet',
            respCls: f.responseApproved ? 'cq-pill soft pos' : f.overdue ? 'cq-pill soft crit' : 'cq-pill soft neu',
            respTag: f.responseApproved ? 'Approved' : f.overdue ? 'Overdue' : f.responseId ? 'Responded' : 'Waiting',
            dateLocked: !this.data.editable || this.saving
        }));
    }
    get hasResponseRows() { return this.needResponse.length > 0; }
    dueChange(e) {
        const id = e.target.dataset.id;
        const v = e.target.value || null;
        this.run(() => setDueDate({ findingId: id, dueDate: v }), 'Due date saved.');
    }

    // ------------------------------------------------------------------ Verify and Close
    get verifyRows() {
        return this.data.findings.map((f) => ({
            ...f,
            typeCls: 'cq-pill soft ' + (TONE[f.findingType] || 'neu'),
            canVerify: this.data.editable && !f.closed && !this.saving,
            closedText: f.closed ? `Closed · ${f.resolution || 'Effective'}` : f.resolution === 'Ineffective' ? 'Ineffective: sent back' : '',
            closedCls: f.closed ? 'cq-pill soft pos' : 'cq-pill soft crit'
        }));
    }
    verifyFor; verifyEffective; verifyComment = '';
    pickVerify(e) {
        this.verifyFor = e.currentTarget.dataset.id;
        this.verifyEffective = e.currentTarget.dataset.value === 'effective';
        this.verifyComment = ''; this.error = undefined;
    }
    get verifyTitle() { return this.verifyEffective ? 'The Fix Works' : 'The Fix Did Not Work'; }
    get verifyLabel() { return this.verifyEffective ? 'What showed it works' : 'Why it did not work'; }
    get verifyFromText() {
        const f = this.data.findings.find((x) => x.id === this.verifyFor);
        return f ? `${f.name}: ${f.title || ''}` : '';
    }
    get verifyNote() {
        return this.verifyEffective ? 'The finding is closed in CQ: Resolution Effective, closed today, with this as the closure comment.'
            : 'The finding stays open (Resolution Ineffective) and the auditee is asked for another response.';
    }
    verifyInput(e) { this.verifyComment = e.target.value; }
    get cantSaveVerify() { return this.saving || !this.verifyComment || !this.verifyComment.trim(); }
    closeVerify() { this.verifyFor = undefined; this.error = undefined; }
    async saveVerify() {
        const ok = await this.run(() => verifyFinding({ findingId: this.verifyFor, effective: this.verifyEffective, comment: this.verifyComment }),
            this.verifyEffective ? 'Finding closed.' : 'Finding sent back for another response.');
        if (ok) { this.verifyFor = undefined; }
    }
    closeAuditClick() { this.run(() => closeAudit({ auditId: this.recordId }), 'Audit closed.'); }

    // ------------------------------------------------------------------ pop-ups and helpers
    get anyModal() { return this.reportOpen || !!this.verifyFor || !!this.decideFor; }
    get shellError() { return this.anyModal ? undefined : this.error; }
    handleModalKey(e) {
        if (e.key === 'Escape' && !this.saving) { this.reportOpen = false; this.verifyFor = undefined; this.decideFor = undefined; this.preview = undefined; this.error = undefined; }
    }
    async run(fn, done) {
        this.saving = true; this.error = undefined;
        try {
            this.take(await fn());
            if (done) { this.dispatchEvent(new ShowToastEvent({ title: done, variant: 'success' })); }
            this.saving = false;
            return true;
        } catch (err) { this.error = this.msg(err); }
        this.saving = false;
        return false;
    }
    openRecord(e) { this.navTo(e.currentTarget.dataset.id); }
    navTo(id) {
        if (id) { this[NavigationMixin.Navigate]({ type: 'standard__recordPage', attributes: { recordId: id, actionName: 'view' } }); }
    }
    get dates() {
        const d = this.data;
        if (!d || !d.startDate) { return ''; }
        return d.endDate && d.endDate !== d.startDate ? `${this.day(d.startDate)} – ${this.day(d.endDate)}` : this.day(d.startDate);
    }
    plural(n, one, many) { return `${n} ${n === 1 ? one : many}`; }
    fmt(n) { return Number.isInteger(n) ? String(n) : Number(n).toFixed(1); }
    day(d) { const p = String(d).split('-'); return `${Number(p[2])} ${MONTHS[Number(p[1]) - 1]} ${p[0]}`; }
    msg(e) { return (e && e.body && e.body.message) || (e && e.message) || 'Something went wrong.'; }
}
