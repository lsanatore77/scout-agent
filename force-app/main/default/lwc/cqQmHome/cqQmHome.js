import { LightningElement, wire } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import { getRecord, getFieldValue } from 'lightning/uiRecordApi';
import USER_ID from '@salesforce/user/Id';
import USER_NAME from '@salesforce/schema/User.Name';
import loadHome from '@salesforce/apex/CqQmHome.load';
import myApprovals from '@salesforce/apex/CqApprovals.mine';
import act from '@salesforce/apex/CqApprovals.act';
import docCounts from '@salesforce/apex/CqDocInbox.counts';
import CqNcReportModal from 'c/cqNcReportModal';
import CqComplaintReportModal from 'c/cqComplaintReportModal';
import CqAuditCreateModal from 'c/cqAuditCreateModal';
import CqAuditProgramCreateModal from 'c/cqAuditProgramCreateModal';
import auditsWaiting from '@salesforce/apex/CqAuditHome.waitingOnMe';
import loadPrograms from '@salesforce/apex/CqAuditProgramHome.load';
import triageSignoffs from '@salesforce/apex/CqTriageSignoff.mine';
import verifyItems from '@salesforce/apex/CqVerifyInbox.mine';
import scorecardSummary from '@salesforce/apex/CqQmHomeScorecard.summary';
import verifyStep from '@salesforce/apex/CqComplaintSteps.verify';
import sendBackStep from '@salesforce/apex/CqComplaintSteps.sendBack';

const INBOX = 'Triage_Inbox';
const SUB_MAX = 42;   // the approval detail line: cut at a whole word, then the full text on hover
const SOON = [
    { key: 'capa', name: 'CAPA', desc: 'Corrective and preventive actions and effectiveness checks.', icon: 'standard:record_update' },
    { key: 'training', name: 'Training', desc: 'Training assigned to you and your team.', icon: 'standard:education' },
    { key: 'personnel', name: 'Personnel', desc: 'People, roles and qualifications.', icon: 'standard:user' }
];

/**
 * The Quality Management home (decided with Lou 25 Nov 2026; mockup "Triage Inbox Mockup", board Home).
 * A card per process. Nonconformance (card 5A, Lou 29 Nov): how much is waiting on the person, a line with overdue and
 * what they reported still open, and Open Inbox, which opens the first Inbox view with something in it. The processes
 * not built yet show as Coming Soon.
 * Waiting for Your Approval lists CQ approval steps assigned to the person: Approve and Reject open the signature seat
 * (c-cq-sign-seat, docs/esignature.md) in a popup. Needs You lists the records that most need the person.
 */
export default class CqQmHome extends NavigationMixin(LightningElement) {
    home;
    approvals = [];
    docs = { approvals: 0, drafts: 0 };
    programs = { active: 0, programs: [] };   // the Audit Programs card (Lou, 7 Dec 2026)
    audits = 0;     // the Audits card (Lou, 7 Dec 2026): open audits where the person leads or holds a checklist
    loading = true;
    error;
    apError;
    msg;            // { tone, text }
    acting;         // { item, action }
    soon = SOON;
    scorecard;      // the Site Scorecard card (Lou, 27 Dec 2026): only with the scorecard package and access to it

    @wire(getRecord, { recordId: USER_ID, fields: [USER_NAME] }) user;
    get myName() { return getFieldValue(this.user && this.user.data, USER_NAME) || 'You'; }

    connectedCallback() { this.refresh(); }

    async refresh() {
        this.error = undefined; this.apError = undefined;
        const [h, a, dc, au, pg, ts, vf, sc] = await Promise.all([
            loadHome().catch((e) => { this.error = this.errText(e); return null; }),
            myApprovals().catch((e) => { this.apError = this.errText(e); return []; }),
            docCounts().catch(() => null),
            auditsWaiting().catch(() => 0),
            loadPrograms().catch(() => null),
            triageSignoffs().catch(() => []),
            verifyItems().catch((e) => { this.verifyError = this.errText(e); return []; }),
            scorecardSummary().catch(() => null)
        ]);
        try { this.scorecard = sc ? JSON.parse(sc) : undefined; } catch (e) { this.scorecard = undefined; }
        this.signoffs = ts || [];
        this.verifies = vf || [];
        this.audits = au || 0;
        if (pg) { this.programs = pg; }
        this.home = h;
        if (dc) { this.docs = dc; }
        this.approvals = a || [];
        this.loading = false;
    }

    // ------------------------------------------------------------ the Site Scorecard card (Lou, 27 Dec 2026)
    // Each site's score, which way it is moving, and what is wrong, worst first; records with no site. Managers only:
    // the scorecard answers nothing to people without access, and nothing when its package is not installed.
    get hasScorecard() { return !!(this.scorecard && this.scorecard.sites && this.scorecard.sites.length); }
    get scorecardSites() {
        const pill = { Green: 'cq-pill pos', Yellow: 'cq-pill warn', Red: 'cq-pill crit' };
        const arrow = { up: '▲', down: '▼', flat: '▶' };
        const word = { up: 'better than last month', down: 'worse than last month', flat: 'the same as last month' };
        return (this.hasScorecard ? this.scorecard.sites : []).map((s) => ({
            key: s.key,
            area: s.area || '',
            name: s.name,
            score: s.score,
            band: s.band,
            pillCls: pill[s.color] || 'cq-pill neu',
            hasTrend: !!s.trend,
            arrow: arrow[s.trend] || '',
            trendCls: 'trend ' + (s.trend || ''),
            trendTitle: s.trend ? 'This month so far ' + s.thisMonth + ', ' + word[s.trend] + ' (' + s.lastMonth + ')' : '',
            // "and 1 more" never splits across lines (Lou, 27 Dec 2026)
            issue: (s.issue || '').replace(/ and (\d+) more$/, '\u00a0and\u00a0$1\u00a0more'),
            issueCls: 'cq-sub block' + (s.offTrack > 0 ? ' crit' : s.atRisk > 0 ? ' warn' : ''),
            // the pill's colour is the band; the word stays in the tooltip and for screen readers (Lou, 27 Dec 2026)
            label: 'Open ' + s.name + ' in the Site Scorecard: ' + s.score + ', ' + s.band
        }));
    }
    get scorecardMore() { return this.scorecard && this.scorecard.more > 0 ? '+' + this.scorecard.more + ' more' : ''; }
    get scorecardNoSite() { return this.scorecard && this.scorecard.noSite; }
    get scorecardYear() {
        if (!this.scorecard) { return ''; }
        return 'Year to date, ' + this.scorecard.year + (this.scorecard.dropBestWorst ? ' · best and worst month dropped' : '');
    }
    /** Opens the Site Scorecard on that site, in the area its warning is about (c__area), when there is one. */
    openScorecard(site, area) {
        const apiName = (this.scorecard && this.scorecard.tab) || 'Site_Scorecard';
        const state = {};
        if (site) { state.c__site = site; }
        if (site && area) { state.c__area = area; }
        this[NavigationMixin.Navigate]({ type: 'standard__navItemPage', attributes: { apiName }, state });
    }
    handleScorecardSite(event) { this.openScorecard(event.currentTarget.dataset.key, event.currentTarget.dataset.area); }
    handleScorecard() { this.openScorecard(); }

    // ------------------------------------------------------------ the Nonconformance card

    get roleLine() { return this.home ? this.home.roleLine : ''; }
    get ncLines() {
        return ((this.home && this.home.nc) || []).map((l) => ({
            ...l,
            aria: l.role + ': ' + l.stats.map((s) => s.n + ' ' + s.label).join(', '),
            statList: l.stats.map((s, i) => ({ key: l.key + i, n: s.n, label: s.label, cls: 'sn' + (s.warn ? ' cq-marktext warn' : '') }))
        }));
    }
    /** + on the Nonconformance card: the Report a Nonconformance popup. Opening an NC from it goes there; else the counts refresh. */
    async handleNew() {
        let result;
        try { result = await CqNcReportModal.open({ size: 'small', description: 'Report a Nonconformance' }); } catch (e) { result = null; }
        if (result && result.recordId) {
            this[NavigationMixin.Navigate]({ type: 'standard__recordPage', attributes: { recordId: result.recordId, actionName: 'view' } });
            return;
        }
        loadHome().then((h) => { this.home = h; }).catch(() => {});
    }
    /** + on the Complaints card (Lou, 7 Dec 2026): the Report a Complaint popup. Opening a complaint from it goes there; else the counts refresh. */
    async handleComplaintNew() {
        let result;
        try { result = await CqComplaintReportModal.open({ size: 'small', description: 'Report a Complaint' }); } catch (e) { result = null; }
        if (result && result.recordId) {
            this[NavigationMixin.Navigate]({ type: 'standard__recordPage', attributes: { recordId: result.recordId, actionName: 'view' } });
            return;
        }
        loadHome().then((h) => { this.home = h; }).catch(() => {});
    }
    // card 5A: the one number and the line under it (overdue; reported by you still open)
    get waitingOnYou() { return (this.home && this.home.waitingOnYou) || 0; }
    get overdueText() { const n = (this.home && this.home.overdue) || 0; return n ? n + ' overdue' : ''; }
    get overdueCls() { return 'cq-marktext warn sn'; }
    get reportedText() { const n = (this.home && this.home.reportedOpen) || 0; return n ? n + ' reported by you still open' : ''; }
    get cardSub() { return !!(this.overdueText || this.reportedText); }
    get cardSubPre() { return ''; }
    get cardSubPost() { return this.overdueText && this.reportedText ? ' · ' + this.reportedText : this.overdueText ? '' : this.reportedText; }
    // the Complaints card (Lou, 3 Dec): complaints you own and investigations on complaints named to you
    get complaintsWaiting() { return (this.home && this.home.complaintsWaiting) || 0; }
    get complaintsUndecided() { return (this.home && this.home.complaintsUndecided) || 0; }
    get complaintsUndecidedText() { const n = this.complaintsUndecided; return n ? n + (n === 1 ? ' needs a decision' : ' need a decision') : ''; }
    // the Field Action card (Lou, 3 Dec): reviews waiting on you
    get faWaiting() { return (this.home && this.home.faWaiting) || 0; }
    get faOverdueText() { const n = (this.home && this.home.faOverdue) || 0; return n ? n + ' overdue' : ''; }
    // the Controlled Documents card (Lou, 3 Dec): approvals waiting on you and your own drafts; it opens the Document Inbox
    get docWaiting() { return (this.docs.approvals || 0) + (this.docs.drafts || 0); }
    get docLine() {
        const a = this.docs.approvals || 0; const d = this.docs.drafts || 0;
        return [a ? a + ' to approve' : '', d ? d + (d === 1 ? ' draft' : ' drafts') : ''].filter((x) => x).join(' · ');
    }
    /** + on the Controlled Documents card: the first step (new, revise or template), not the inbox. */
    handleDocStart() { this[NavigationMixin.Navigate]({ type: 'standard__navItemPage', attributes: { apiName: 'Document_Start' } }); }
    /** Open Inbox on the Controlled Documents card (Lou, 6 Dec 2026: one Inbox): the Documents process, on approvals when there are any. */
    handleDocs() { this.go((this.docs.approvals || 0) > 0 ? 'approval' : 'mine', 'doc'); }
    /** Open Reviews on the Field Action card (Lou, 6 Dec 2026): the Inbox on the Field Actions process, not the standard list. */
    handleFieldAction() { this.go('mine', 'fa'); }
    /** Open Inbox on the Complaints card (Lou, 6 Dec 2026): My Records, with the Complaints process chosen. */
    handleComplaints() { this.go('mine', 'complaint'); }
    handleLine(event) { this.go(event.currentTarget.dataset.view, 'nc'); }
    /** Open Inbox: the first view with something in it (CqQmHome.defaultView). */
    handleNc() { this.go((this.home && this.home.defaultView) || 'mine', 'nc'); }
    go(view, process) {
        this[NavigationMixin.Navigate]({ type: 'standard__navItemPage', attributes: { apiName: INBOX }, state: process ? { c__view: view, c__process: process } : { c__view: view } });
    }

    // ------------------------------------------------------------ the Audits card
    /** + on the Audits card (Lou, 7 Dec 2026): the Create an Audit popup. Creating one opens it; else the count refreshes. */
    async handleAuditNew() {
        let result;
        try { result = await CqAuditCreateModal.open({ size: 'medium', description: 'Create an Audit' }); } catch (e) { result = null; }
        if (result && result.recordId) {
            this[NavigationMixin.Navigate]({ type: 'standard__recordPage', attributes: { recordId: result.recordId, actionName: 'view' } });
            return;
        }
        auditsWaiting().then((n) => { this.audits = n || 0; }).catch(() => {});
    }

    // ------------------------------------------------------------ the Audit Programs card
    get programCount() { return this.programs.active || 0; }
    get programRows() {
        return (this.programs.programs || []).slice(0, 3).map((p) => ({
            ...p, url: '/' + p.id, label: p.title || p.name,
            line: p.name + ' \u00b7 ' + p.audits + (p.audits === 1 ? ' audit' : ' audits') + ' \u00b7 ' + p.open + ' open' + (p.status === 'Draft' ? ' \u00b7 Draft' : '')
        }));
    }
    get hasPrograms() { return this.programRows.length > 0; }
    get moreProgramsText() { const n = (this.programs.programs || []).length - 3; return n > 0 ? '+' + n + ' more' : ''; }
    /**
     * + on the Audit Programs card (Lou, 8 Dec 2026): the Create an Audit Program popup, in place of Salesforce's New page. Creating
     * one opens it (CQ's program page until our own is built, mockup board Main); else the card refreshes.
     */
    async handleProgramNew() {
        let result;
        try { result = await CqAuditProgramCreateModal.open({ size: 'medium', description: 'Create an Audit Program' }); } catch (e) { result = null; }
        if (result && result.recordId) {
            this[NavigationMixin.Navigate]({ type: 'standard__recordPage', attributes: { recordId: result.recordId, actionName: 'view' } });
        }
    }

    // ------------------------------------------------------------ Needs You

    get needs() {
        return ((this.home && this.home.needs) || []).map((n) => ({
            ...n, url: '/' + n.id, tone: n.warn ? 'warn' : '', whyCls: n.warn ? 'why cq-marktext warn' : 'why cq-sub'
        }));
    }
    get hasNeeds() { return this.needs.length > 0; }

    // ------------------------------------------------------------ approvals

    get approvalRows() {
        return this.approvals.map((a) => ({
            ...a,
            url: a.recordId ? '/' + a.recordId : null,
            asked: this.ago(a.requestedOn),
            sub: [a.objectLabel, a.recordTitle].filter((x) => x).join(' · '),
            subShort: this.cut([a.objectLabel, a.recordTitle].filter((x) => x).join(' · '), SUB_MAX)
        }));
    }
    get hasApprovals() { return this.approvals.length > 0; }
    get approvalCount() { return this.approvals.length; }

    // ------------------------------------------------------------ triage sign-offs
    /**
     * Waiting for Your Triage Sign-off (Lou, 8 Dec 2026): the complaints you own still in Triage (CqTriageSignoff). Each opens
     * on its triage screen, where Finish Triage is signed when CQ's policy asks.
     */
    signoffs = [];
    get signoffRows() {
        return this.signoffs.map((s) => ({ ...s, url: '/' + s.id, asked: this.ago(s.since),
            sub: [s.part, s.title].filter((x) => x).join(' · '), subShort: this.cut([s.part, s.title].filter((x) => x).join(' · '), SUB_MAX) }));
    }
    get hasSignoffs() { return this.signoffs.length > 0; }
    get signoffCount() { return this.signoffs.length; }

    // ------------------------------------------------------------ complaint steps to verify
    /**
     * Verify Complaint (Lou, 8 Dec 2026): one row per step on the complaints you own in Verification (CqVerifyInbox). Verify
     * signs in a popup when CQ's policy asks (CqComplaintSteps.verify, action verifystep); Send Back asks for the reason and
     * runs CQ's Redo (CqComplaintSteps.sendBack). Either way the list is read again.
     */
    verifies = [];
    verifyError;
    verifying;        // the step being verified
    stepBack;         // the step being sent back
    stepBackWhy = '';
    stepBackBusy = false;
    stepBackError;
    get verifyRows() {
        return this.verifies.map((s) => {
            const sub = [s.assignee ? 'Done by ' + s.assignee : '', s.part, s.title].filter((x) => x).join(' \u00b7 ');
            return { ...s, url: '/' + s.complaintId, asked: this.ago(s.completedOn),
                what: s.step + (s.recordName ? ' \u00b7 ' + s.recordName : ''), sub, subShort: this.cut(sub, SUB_MAX) };
        });
    }
    get hasVerifies() { return this.verifies.length > 0; }
    get verifyCount() { return this.verifies.length; }
    get complaintKey() { return 'compliancequest__SQX_Complaint__c'; }
    verifyActions = [{ action: 'verifystep', label: 'Verify', doing: 'Verifying', signing: 'verifying this step' }];
    handleVerifyOpen(event) { this.verifying = this.verifies.find((s) => s.id === event.currentTarget.dataset.id); this.msg = undefined; }
    handleVerifyClose() { this.verifying = undefined; }
    handleVerifyKey(event) { if (event.key === 'Escape') { this.verifying = undefined; } }
    /** The seat signs and verifies in one request; a refusal is thrown back so the seat shows it. */
    verifySubmit = async ({ ref, comment, password }) => {
        const item = this.verifying;
        await verifyStep({ stepId: ref, comment, password });
        this.verifying = undefined;
        this.msg = { tone: 'pos', text: item ? item.complaintName + ': ' + item.step + ' verified.' : 'Verified.' };
        this.reloadVerifies();
    };
    handleStepBackOpen(event) {
        this.stepBack = this.verifies.find((s) => s.id === event.currentTarget.dataset.id);
        this.stepBackWhy = ''; this.stepBackError = undefined; this.msg = undefined;
    }
    get stepBackWho() { return (this.stepBack && this.stepBack.assignee) || 'its assignee'; }
    handleStepBackWhy(event) { this.stepBackWhy = event.target.value; }
    get cantStepBack() { return this.stepBackBusy || !this.stepBackWhy.trim(); }
    handleStepBackClose() { if (!this.stepBackBusy) { this.stepBack = undefined; } }
    handleStepBackKey(event) { if (event.key === 'Escape') { this.handleStepBackClose(); } }
    async handleStepBackSend() {
        if (this.cantStepBack) { return; }
        const item = this.stepBack;
        this.stepBackBusy = true; this.stepBackError = undefined;
        try {
            await sendBackStep({ stepId: item.id, reason: this.stepBackWhy.trim() });
            this.stepBack = undefined;
            this.msg = { tone: 'pos', text: item.complaintName + ': ' + item.step + ' sent back to ' + this.stepBackWhoOf(item) + '.' };
            this.reloadVerifies();
        } catch (e) {
            this.stepBackError = this.errText(e);
        } finally {
            this.stepBackBusy = false;
        }
    }
    stepBackWhoOf(item) { return (item && item.assignee) || 'its assignee'; }
    reloadVerifies() {
        verifyItems().then((v) => { this.verifies = v || []; this.verifyError = undefined; }).catch((e) => { this.verifyError = this.errText(e); });
        loadHome().then((h) => { this.home = h; }).catch(() => {});
    }

    // Approvals, Triage Sign-off and Verify Complaint share one card as tabs (Lou, 8 Dec 2026)
    apTab = 'approvals';
    get showApprovals() { return this.apTab === 'approvals'; }
    get showSignoffs() { return this.apTab === 'signoff'; }
    get showVerifies() { return this.apTab === 'verify'; }
    get apSelected() { return String(this.showApprovals); }
    get tsSelected() { return String(this.showSignoffs); }
    get vcSelected() { return String(this.showVerifies); }
    get apTabCls() { return 'aptab' + (this.showApprovals ? ' on' : ''); }
    get tsTabCls() { return 'aptab' + (this.showSignoffs ? ' on' : ''); }
    get vcTabCls() { return 'aptab' + (this.showVerifies ? ' on' : ''); }
    handleApTab(event) { this.apTab = event.currentTarget.dataset.tab; }
    handleTriage(event) {
        event.preventDefault();
        const id = event.currentTarget.dataset.id;
        if (id) { this[NavigationMixin.Navigate]({ type: 'standard__recordPage', attributes: { recordId: id, actionName: 'view' }, state: { c__step: 'triage' } }); }
    }

    handleRecord(event) {
        event.preventDefault();
        const id = event.currentTarget.dataset.id;
        if (id) { this[NavigationMixin.Navigate]({ type: 'standard__recordPage', attributes: { recordId: id, actionName: 'view' } }); }
    }
    handleApprove(event) { this.openSign(event.currentTarget.dataset.id, 'approve'); }
    handleReject(event) { this.openSign(event.currentTarget.dataset.id, 'reject'); }
    openSign(stepId, action) {
        const item = this.approvals.find((a) => a.stepId === stepId);
        if (item) { this.acting = { item, action }; this.msg = undefined; }
    }
    get showSign() { return !!this.acting; }
    get signTitle() {
        if (!this.acting) { return ''; }
        return (this.acting.action === 'approve' ? 'Approve ' : 'Reject ') + this.acting.item.recordName;
    }
    get signItem() { return this.acting ? this.acting.item : {}; }
    get signActions() {
        if (!this.acting) { return []; }
        return this.acting.action === 'approve'
            ? [{ action: this.acting.item.approveCode || 'approve', label: 'Approve', doing: 'Approving', signing: 'approving' }]
            : [{ action: this.acting.item.rejectCode || 'reject', label: 'Reject', doing: 'Rejecting', signing: 'rejecting', needsComment: true,
                commentWhy: 'Add a comment saying why you are rejecting it.' }];
    }
    get signMeaning() {
        if (!this.acting) { return ''; }
        const what = (this.acting.item.what || 'approval').toLowerCase();
        return (this.acting.action === 'approve' ? 'approve this ' : 'reject this ') + what;
    }
    get signHint() { return this.acting && this.acting.action === 'reject' ? 'Required: say why you are rejecting it.' : 'Optional.'; }
    get signSeat() { return this.acting ? (this.acting.item.seat || 'Approver') : ''; }
    get signSub() { return this.acting && this.acting.item.delegated ? 'Delegated to you' : ''; }
    handleSignClose() { this.acting = undefined; }
    handleModalKey(event) { if (event.key === 'Escape') { this.acting = undefined; } }

    /** The seat signs and acts in one request: CqApprovals.act signs through CqEsign first when CQ's policy asks. */
    signSubmit = async ({ ref, comment, password }) => {
        const { item, action } = this.acting;   // the decision; the seat's own action is CQ's signature code for it
        this.approvals = (await act({ stepId: ref, action, comment, password })) || [];
        this.acting = undefined;
        this.msg = { tone: 'pos', text: (item ? item.recordName + ': ' : '') + (action === 'approve' ? 'approved.' : 'rejected.') };
        loadHome().then((h) => { this.home = h; }).catch(() => {});
    };
    handleMsgClose() { this.msg = undefined; }
    get msgCls() { return 'cq-msg msgline ' + (this.msg ? this.msg.tone : ''); }

    // ------------------------------------------------------------ helpers

    ago(d) {
        if (!d) { return ''; }
        const ms = Date.now() - new Date(d).getTime();
        const h = Math.floor(ms / 3600000);
        if (h < 1) { return 'just now'; }
        if (h < 24) { return h + (h === 1 ? ' hour' : ' hours'); }
        const days = Math.floor(h / 24);
        return days + (days === 1 ? ' day' : ' days');
    }
    /** Shortens text to max characters at a whole word, with no stray punctuation before the ellipsis. */
    cut(s, max) {
        if (!s || s.length <= max) { return s; }
        let t = s.slice(0, max + 1);
        const sp = t.lastIndexOf(' ');
        t = (sp > 0 ? t.slice(0, sp) : t.slice(0, max)).replace(/[\s,;:.·-]+$/, '');
        return t + '…';
    }
    errText(e) {
        return (e && e.body && e.body.message) || (e && e.message) || 'Something went wrong.';
    }
}
