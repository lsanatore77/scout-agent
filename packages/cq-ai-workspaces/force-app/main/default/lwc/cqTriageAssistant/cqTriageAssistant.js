import { LightningElement, api, wire } from 'lwc';
import { getRecord, notifyRecordUpdateAvailable } from 'lightning/uiRecordApi';
import { NavigationMixin } from 'lightning/navigation';
import getNext from '@salesforce/apex/CqTriageNext.getNext';
import completeTriage from '@salesforce/apex/CqTriageDecide.completeTriage';
import completeTriageSigned from '@salesforce/apex/CqTriageDecide.completeTriageSigned';
import { askPolicies } from 'c/cqEsign';
import startTriage from '@salesforce/apex/CqTriageNext.startTriage';
import getImpact from '@salesforce/apex/CqTriageImpact.getImpact';
import saveLot from '@salesforce/apex/CqTriageImpact.saveLot';
import removeLot from '@salesforce/apex/CqTriageImpact.removeLot';
import addContainment from '@salesforce/apex/CqTriageImpact.addContainment';
import updateContainment from '@salesforce/apex/CqTriageImpact.updateContainment';
import removeContainment from '@salesforce/apex/CqTriageImpact.removeContainment';
import setWhere from '@salesforce/apex/CqTriageImpact.setWhere';
import markRelated from '@salesforce/apex/CqTriageImpact.markRelated';
import getUnits from '@salesforce/apex/CqNcUnits.getUnits';
import saveUnits from '@salesforce/apex/CqNcUnits.saveUnits';
import findSerial from '@salesforce/apex/CqNcUnits.findSerial';
import getRisk from '@salesforce/apex/CqTriageRisk.getRisk';
import notSameProblem from '@salesforce/apex/CqTriageRepeat.notSame';
import restoreRepeat from '@salesforce/apex/CqTriageRepeat.restore';
import saveRisk from '@salesforce/apex/CqTriageRisk.saveRisk';
import getLinks from '@salesforce/apex/CqTriageLinks.getLinks';
import getOne from '@salesforce/apex/CqTriageLinks.getOne';
import saveLinks from '@salesforce/apex/CqTriageLinks.saveLinks';
import getDraft from '@salesforce/apex/CqTriageDraft.getDraft';
import saveDraft from '@salesforce/apex/CqTriageDraft.saveDraft';
import getDispositioners from '@salesforce/apex/CqTriageNext.dispositioners';
import getInvestigators from '@salesforce/apex/CqTriageNext.investigators';
import userId from '@salesforce/user/Id';

const STEPS = ['Impact', 'Risk', 'Next Steps'];   // Data Check dropped (Lou, 29 Nov): to come back in a cleaner form
// what the record page needs to move on to the next workspace: CQ makes the investigation a few seconds after Complete Triage
const NC_NEXT = ['compliancequest__SQX_Nonconformance__c.compliancequest__SQX_Investigation__c', 'compliancequest__SQX_Nonconformance__c.compliancequest__Record_Stage__c'];
const GLANCE = 'Triage at a Glance';
const SEV = ['Negligible', 'Low', 'Moderate', 'Significant', 'Catastrophic'];
const LIK = ['Improbable', 'Remote', 'Occasional', 'Probable', 'Frequent'];
const band = (n) => (n >= 15 ? 'High' : n >= 6 ? 'Medium' : 'Low');
const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const ESCALATE = 'Escalate to CAPA';
const LINK = 'Link to Earlier CAPA';
const NOT_NEEDED = 'Not Needed';
const LINK_PAGE = 3;   // investigations a page on Next Steps (Lou, 29 Nov: 3)
// Ask CQ.AI ready questions for each triage step (no commas: the popover splits on them)
const ASK = {
    'Triage at a Glance': 'Summarize this nonconformance,What is left on this triage?,What else is open on this part?',
    Impact: 'Which other lots could have this problem?,How much of this lot is on hand or shipped?,What containment is on this NC?',
    Risk: 'How was the risk worked out?,Why is the likelihood what it is?',
    'Next Steps': 'Does this need a disposition?,Should this be investigated or logged only?,Which investigations should be linked and why?',
    'Triage complete': 'Summarize this nonconformance,What is still open on this NC?,Does this need a field action review?'
};
const LOT_ASK = 'Which relevant records share the lot?';
// CQ's action for completing triage: its signature policy decides whether Complete Triage is signed (board 28, Lou 29 Nov)
const SIGN_ACTION = 'takeownershipandinitiate';
const NC_KEY = 'compliancequest__SQX_Nonconformance__c';

/**
 * Triage Assistant: impact (lots and containment), risk, next steps. CQ.AI suggests, the triager decides.
 * The same three steps as a popup or, with inline set (Triage workspace), in the page, where work in progress is
 * remembered on the record. Triage at a Glance is not a step (Lou, 28 Nov): in the page it opens read-only in a pop-up
 * from the link at the bottom right of the header (the slotted glance), and shows in the page once triage is done.
 */
export default class CqTriageAssistant extends NavigationMixin(LightningElement) {
    @api recordId;
    @api glance;
    @api hasPhoto = false;
    @api inline = false;

    step = 0;
    maxStep = 0;
    started = false;    // triage has been started on the server this session (Draft -> Triage)
    seen = {};          // steps opened at least once: any step can be opened, but Complete Triage waits until each has been
    booted = false;
    resumed = false;
    done = false;
    moved = false;        // Complete Triage moved the NC on to Disposition / Investigate
    settingUp = false;    // waiting for CQ to make the investigation before the page switches
    ncInv; connected = false;
    finished = false;
    saving = false;
    error;
    warning;
    // step 1: Impact (CqTriageImpact)
    imp;                // the lots, their containments and CQ.AI's suggested lots
    impError;
    lotBusy = false;
    lotError;
    newLot = null;      // the + Add Lot row while it is open: { lot, qty }
    notAffected = {};   // suggested lots set aside as Not Affected (this triage only)
    cn = null;          // the containment pop-up while it is open: { editId, lotId, lotName, place, title, desc, due, assignee, saving, error }
    relBusy = false;    // a Possibly Related mark being saved
    othersOpen = false; // Other NCs on These Lots, folded until opened (board 22)
    relError;
    un = null;          // the units pop-up (board 15) while it is open: { impactedId, lot, data, picked, manual, filter, ask, notice, jump, loading, saving, error }
    added = [];         // containments added in this triage: { key, name, title, due }
    showGlance = false; // Triage at a Glance pop-up (in the page)
    rk;
    sev = 3;
    lik = 1;
    lk;
    picks = {};
    extra = [];
    sugPage = 0;
    otherPage = 0;
    linkError;
    summary = [];
    nx;                 // Next Steps: CQ.AI suggestions, default dates and approval matrices
    disp = '';          // 'req' or 'no'
    dispDue;
    dispAppr = false;
    dispNote = '';       // optional instructions for whoever disposes the lots
    dispUser;            // the dispositioner (CQ's Assignee on each disposition); blank is you, null is not chosen yet
    dispUserName;
    invNote = '';        // optional note on what the investigation should look into
    invUser;             // the investigator (owner of CQ's investigation): an analyst; starts as you when you are one
    invUserName;
    analysts = [];       // CqTriageNext.investigators: who can be the investigator
    dispositioners = []; // CqTriageNext.dispositioners: who can be the dispositioner
    dlg = null;          // the Required / Investigate popup while it is open: { kind, prev, due, appr, note, matrixId }
    inv = '';           // 'inv' or 'log'
    capa = '';          // the repeat: Escalate to CAPA, Link to Earlier CAPA or Not Needed
    capaReason = '';
    diffReason = '';     // why the risk or the path differs from CQ.AI's suggestion (Lou, 3 Dec)
    repBusy = false;
    invDue;
    invAppr = false;
    matrixId;
    signPol;             // CQ's signature policy for completing triage: { required, unknown, ... }
    sgn = false;         // the Complete Triage signature pop-up is open
    signActions = [{ action: SIGN_ACTION, label: 'Complete Triage', doing: 'Completing', signing: 'completing triage' }];

    async connectedCallback() {
        this.connected = true;
        let draft;
        if (this.inline) {
            try { const d = await getDraft({ recordId: this.recordId }); draft = d ? JSON.parse(d) : null; } catch (e) { draft = null; }
        }
        if (draft && (draft.v === 1 || draft.v === 2 || draft.v === 3)) {
            ['step', 'maxStep', 'seen', 'added', 'notAffected', 'picks', 'extra', 'disp', 'dispDue', 'dispAppr', 'dispNote', 'dispUser', 'dispUserName', 'inv', 'invDue', 'invAppr', 'invNote', 'invUser', 'invUserName', 'matrixId', 'capa', 'capaReason', 'diffReason'].forEach((k) => { if (draft[k] !== undefined) { this[k] = draft[k]; } });
            // a draft saved before steps could be opened in any order: every step up to the furthest one was seen
            if (!draft.seen) { const m = {}; for (let i = 0; i <= this.maxStep; i++) { m[i] = true; } this.seen = m; }
            // a draft from before 28 Nov had Triage at a Glance as step 1 in the page: every step moves up one
            if (draft.v === 1 && this.inline) {
                const m = {};
                Object.keys(this.seen || {}).forEach((k) => { if (Number(k) > 0) { m[Number(k) - 1] = true; } });
                this.seen = m; this.step = Math.max(0, this.step - 1); this.maxStep = Math.max(0, this.maxStep - 1);
            }
            // a draft from before Data Check was dropped (29 Nov): Risk and Next Steps move up one
            if (draft.v !== 3) {
                const m = {};
                Object.keys(this.seen || {}).forEach((k) => { const n = Number(k); if (n !== 1) { m[n > 1 ? n - 1 : n] = true; } });
                const down = (n) => (n > 1 ? n - 1 : n);
                this.seen = m; this.step = down(this.step); this.maxStep = down(this.maxStep);
            }
            if (!Array.isArray(this.added)) { this.added = []; }
            this.resumed = this.maxStep > 0;
        }
        this.seen = { ...this.seen, [this.step]: true };
        this.booted = true;
        if (this.maxStep > 0) { this.ensureStarted(); }
        this.loadImpact();
        try {
            this.rk = await getRisk({ recordId: this.recordId });
        } catch (e) {
            this.rk = { count: 0, recent: [], severity: 3, severityAssumed: true, severityWhy: 'Assumed: could not read the record', likelihood: 1, likelihoodWhy: 'Could not count recent NCs', escaped: false };
        }
        const keep = draft && (draft.v === 1 || draft.v === 2 || draft.v === 3) && draft.sev && draft.lik;
        this.sev = keep ? draft.sev : this.rk.severity;
        this.lik = keep ? draft.lik : this.rk.likelihood;
        try {
            this.lk = await getLinks({ recordId: this.recordId });
        } catch (e) {
            this.lk = { items: [] };
            this.linkError = 'Could not look for related investigations.';
        }
        try {
            this.nx = await getNext({ recordId: this.recordId });
        } catch (e) {
            this.nx = { matrices: [] };
        }
        if (!this.dispDue) { this.dispDue = this.nx.dispDue || this.inDays(5); }
        if (!this.invDue) { this.invDue = this.nx.invDue || this.inDays(60); }
        if (!this.matrixId) { this.matrixId = this.nx.defaultMatrixId; }
        try { this.analysts = (await getInvestigators()) || []; } catch (e) { this.analysts = []; }
        try { this.dispositioners = (await getDispositioners()) || []; } catch (e) { this.dispositioners = []; }
        // the dispositioner starts as you when you can complete dispositions; otherwise it is picked (required)
        if (this.dispUser && !this.dispositioners.some((a) => a.id === this.dispUser)) { this.dispUser = undefined; this.dispUserName = undefined; }
        if (!this.dispUser && !this.dispositioners.some((a) => a.me)) { this.dispUser = null; }
        // the investigator starts as you when you are an analyst; otherwise it is picked (required)
        if (!this.invUser || !this.analysts.some((a) => a.id === this.invUser)) {
            const me = this.analysts.find((a) => a.me);
            this.invUser = me ? me.id : undefined; this.invUserName = me ? me.name : undefined;
        }
        this.preselect();
        try { const p = await askPolicies(this.recordId, [SIGN_ACTION], NC_KEY, false); this.signPol = p ? p[SIGN_ACTION] : null; } catch (e) { this.signPol = { unknown: true }; }
    }
    /** CQ.AI's suggestion starts selected, so its due date and approval show from the start; the triager clicks the other to change it. */
    preselect() {
        if (!this.nx) { return; }
        if (!this.disp && this.nx.dispSuggest) { this.disp = this.nx.dispSuggest; }
        if (!this.inv && this.nx.invSuggest) { this.inv = this.nx.invSuggest; }
        if (!this.capa && this.rep) { this.capa = ESCALATE; }
    }

    // ---- the repeat: the same problem happened before on the part after a CAPA closed
    get rep() { return this.rk && this.rk.repeat && this.rk.repeat.found ? this.rk.repeat : null; }
    md(iso) { if (!iso) { return ''; } const p = String(iso).split('-'); return MONTHS[Number(p[1]) - 1] + ' ' + Number(p[2]); }
    href(id) { return '/lightning/r/' + id + '/view'; }
    get repBox() {
        const r = this.rep;
        if (!r) { return null; }
        const cause = r.causeNote ? ', traced to ' + r.causeNote.charAt(0).toLowerCase() + r.causeNote.slice(1) : '';
        return {
            ncName: r.ncName, ncHref: this.href(r.ncId), capaName: r.capaName, capaHref: this.href(r.capaId),
            text1: ' had the same problem in ' + this.md(r.ncDay).split(' ')[0] + cause + '. ',
            text2: ' (' + (r.capaTitle || 'CAPA') + ') closed' + (r.capaClosed ? ' on ' + this.md(r.capaClosed) : '') + ', but the problem came back' + (r.startDate ? ' on ' + this.md(r.startDate) : '') + '.',
            efrName: r.efrName, efrHref: r.efrId ? this.href(r.efrId) : null,
            efrText: r.efrId ? (r.effective ? ' marked ' + r.capaName + ' ' + r.efrResolution + ' on ' + this.md(r.efrDate) + ', yet the same problem came back.'
                : ' rated ' + r.capaName + ' ' + r.efrResolution + ' on ' + this.md(r.efrDate) + '.') : null,
            efrCls: r.effective ? 'lh redtext' : 'lh',
            noReview: !r.efrId,
            changes: this.rk.repeatRaised ? 'the risk suggestion goes up one likelihood step, and Next Steps suggests Escalate to CAPA.'
                : 'Next Steps suggests Escalate to CAPA (the likelihood is already at its highest).'
        };
    }
    get repDismissed() {
        const d = this.rk && this.rk.repeat ? this.rk.repeat.dismissed || [] : [];
        return d.map((x) => ({ key: x.id, id: x.id, name: x.name }));
    }
    get hasRepDismissed() { return !this.rep && this.repDismissed.length > 0; }
    get showRepGlance() { return !this.done && !!this.repBox; }
    get showRepDismissed() { return !this.done && this.hasRepDismissed; }
    /** Not the same problem, or put back: the risk and next-step suggestions are worked out again. */
    async refreshAfterRepeat(call) {
        if (this.repBusy) { return; }
        this.repBusy = true;
        const wasSuggested = this.rk && this.sev === this.rk.severity && this.lik === this.rk.likelihood;
        try {
            await call();
            this.rk = await getRisk({ recordId: this.recordId });
            this.nx = await getNext({ recordId: this.recordId });
            if (wasSuggested) { this.sev = this.rk.severity; this.lik = this.rk.likelihood; }
            this.inv = this.nx.invSuggest || this.inv;
            this.capa = this.rep ? (this.capa || ESCALATE) : '';
            if (!this.rep) { this.capaReason = ''; }
            this.persist();
        } catch (e) {
            this.error = (e && e.body && e.body.message) || 'It was not saved.';
        }
        this.repBusy = false;
    }
    handleNotSame() {
        const r = this.rep;
        if (!r) { return; }
        this.refreshAfterRepeat(() => notSameProblem({ recordId: this.recordId, targetId: r.ncId, targetName: r.ncName }));
    }
    handleRepRestore(event) {
        const id = event.currentTarget.dataset.id;
        this.refreshAfterRepeat(() => restoreRepeat({ recordId: this.recordId, dismissedId: id }));
    }
    get likRaised() { return this.rk && this.rk.repeatRaised ? '(raised from ' + this.rk.baseLikelihood + ')' : ''; }
    get repRiskLine() {
        const r = this.rep;
        if (!r) { return ''; }
        const how = 'the same problem came back after ' + r.capaName + (r.effective ? ' was marked effective (' + r.efrName + ')' : ' closed') + '.';
        return this.rk.repeatRaised ? 'Raised one step: ' + how : 'Already at the highest likelihood; ' + how;
    }
    get capaOpts() {
        const r = this.rep;
        if (!r) { return []; }
        // board 27 (Lou, 29 Nov): radio rows, each saying what it does
        const desc = {
            [ESCALATE]: 'Opens a new CAPA through CQ’s Initiate CAPA and records ' + r.ncName + ' as what this repeats.',
            [LINK]: 'Sets ' + r.capaName + ' as this NC’s Related CAPA. No new CAPA; a closed CAPA is not reopened.',
            [NOT_NEEDED]: 'No CAPA. You say why.'
        };
        return [[ESCALATE, ESCALATE], [LINK, 'Link to ' + r.capaName], [NOT_NEEDED, NOT_NEEDED]].map(([id, label]) => ({ id, label, desc: desc[id],
            ai: id === ESCALATE, checked: this.capa === id ? 'true' : 'false', cls: 'rrow' + (this.capa === id ? ' on' : '') }));
    }
    handleCapa(event) { this.capa = event.currentTarget.dataset.id; this.persist(); }
    get capaWhy() { return this.nx && this.nx.capaWhy ? this.nx.capaWhy : ''; }
    get capaNeedsReason() { return !!this.rep && !!this.capa && this.capa !== ESCALATE; }
    /** A risk or a path other than CQ.AI's needs a reason, kept in the Audit Trail (Lou, 3 Dec). */
    get pathChanged() { return !!this.nx && !!this.inv && this.inv !== this.nx.invSuggest; }
    get riskDiffers() { return !!this.rk && this.risk !== this.suggestedRisk; }
    get needsDiffReason() { return this.riskDiffers || this.pathChanged; }
    get diffWhat() {
        const bits = [];
        if (this.riskDiffers) { bits.push('the risk (' + this.risk + ', CQ.AI suggested ' + this.suggestedRisk + ')'); }
        if (this.pathChanged) { bits.push('the path (' + this.invSugText + ' was suggested)'); }
        return 'You changed ' + bits.join(' and ') + '. Your reason is kept in the Audit Trail beside CQ.AI\'s suggestion.';
    }
    get capaReasonOff() { return !this.capaNeedsReason; }
    get capaLinkName() { return this.rep ? this.rep.capaName : ''; }

    // tells the page which step is open, so Ask CQ.AI can answer for it
    renderedCallback() {
        if (this.dlgFocus && this.dlg) {
            const el = this.template.querySelector('.modal input.date');
            if (el) { el.focus(); this.dlgFocus = false; }
        }
        // the units pop-up (board 15): the scan box is ready as it opens; the reason box when a serial is not in the ERP
        if (this.un && this.un.data && this.un.focus) {
            const el = this.template.querySelector('input.scanbox');
            if (el) { el.focus(); this.un.focus = false; }
        }
        const ask = this.un && this.un.ask ? this.un.ask.serial : null;
        if (ask && ask !== this._askFor) {
            const el = this.template.querySelector('input.reasonbox');
            if (el) { el.focus(); this._askFor = ask; }
        } else if (!ask) { this._askFor = null; }
        const now = this.done ? 'Triage complete' : this.showGlance ? GLANCE : STEPS[this.step] || '';
        if (now !== this._toldStep) {
            this._toldStep = now;
            this.dispatchEvent(new CustomEvent('stepchange', { detail: { step: now } }));
        }
    }

    inDays(n) {
        const d = new Date(Date.now() + n * 86400000);
        const p = (n) => String(n).padStart(2, '0');
        return d.getFullYear() + '-' + p(d.getMonth() + 1) + '-' + p(d.getDate());
    }

    // ---- in the page (Triage workspace) or as a popup
    get off() { return 0; }
    get cur() { return this.step - this.off; }
    get last() { return STEPS.length - 1 + this.off; }
    get veilCls() { return 'veil' + (this.inline ? ' inline' : ''); }
    get boxCls() { return 'box' + (this.inline ? ' inline' : ''); }
    get dlgRole() { return this.inline ? undefined : 'dialog'; }
    get dlgModal() { return this.inline ? undefined : 'true'; }
    get heading() { return this.inline ? 'CQ.AI Triage' : 'Triage Assistant'; }
    get popup() { return !this.inline; }
    get topNav() { return false; }
    get footNav() { return !this.done; }
    get stepsTitle() { return this.inline ? 'CQ.AI Triage Steps' : 'Triage Steps'; }
    get showResumed() { return this.resumed && this.live; }
    get canRestart() { return this.inline && (this.done || this.maxStep > 0) && !this.saving; }

    // work in progress is kept on the record (workspace only) and cleared on Complete triage
    persist() {
        if (!this.inline || this.done) { return; }
        const s = {};
        ['step', 'maxStep', 'seen', 'added', 'notAffected', 'sev', 'lik', 'picks', 'extra', 'disp', 'dispDue', 'dispAppr', 'dispNote', 'dispUser', 'dispUserName', 'inv', 'invDue', 'invAppr', 'invNote', 'invUser', 'invUserName', 'matrixId', 'capa', 'capaReason', 'diffReason'].forEach((k) => { s[k] = this[k]; });
        saveDraft({ recordId: this.recordId, draft: JSON.stringify({ v: 3, ...s }) }).catch(() => {});
    }
    handleRestart() {
        this.step = 0; this.maxStep = 0; this.seen = { 0: true }; this.done = false; this.finished = false; this.resumed = false;
        this.error = undefined; this.warning = undefined;
        this.added = []; this.notAffected = {}; this.newLot = null; this.cn = null; this.lotError = undefined;
        if (this.rk) { this.sev = this.rk.severity; this.lik = this.rk.likelihood; }
        this.picks = {}; this.extra = []; this.summary = []; this.sugPage = 0; this.otherPage = 0;
        this.disp = ''; this.dispAppr = false; this.dispNote = ''; this.dispUser = this.dispositioners.some((a) => a.me) ? undefined : null; this.dispUserName = undefined; this.inv = ''; this.invAppr = false; this.invNote = ''; this.invUser = undefined; this.invUserName = undefined; this.dlg = null; this.capa = ''; this.capaReason = ''; this.diffReason = '';
        if (this.nx) { this.dispDue = this.nx.dispDue; this.invDue = this.nx.invDue; this.matrixId = this.nx.defaultMatrixId; }
        this.preselect();
        if (this.inline) { saveDraft({ recordId: this.recordId, draft: null }).catch(() => {}); }
    }

    // ---- the record header, drawn by the shared frame (c-cq-ws-shell)
    dash(x) { return x === undefined || x === null || x === '' ? '—' : String(x); }
    get headerFields() {
        const g = this.g;
        return [
            { key: 'title', label: 'Title', value: this.dash(g.title) },
            g.partId ? { key: 'part', label: 'Part', value: g.partNumber, id: g.partId } : { key: 'part', label: 'Part', value: '—' },
            { key: 'lot', label: 'Lot', value: this.lotHeader },
            { key: 'type', label: 'Type', value: this.dash(g.ncType) },
            { key: 'sev', label: 'Severity', value: this.dash(g.severity) },
            { key: 'status', label: 'Status', value: this.dash(g.status) },
            { key: 'owner', label: 'Owner', value: this.dash(g.owner) },
            // who the step is with (Lou 29 Nov): in triage, the person triaging, or the queue it waits in
            { key: 'asg', label: 'Assignee', value: this.dash(g.owner) },
            { key: 'occ', label: 'Occurred', value: g.occurred ? new Date(g.occurred + 'T00:00:00').toLocaleDateString() : '—' }
        ];
    }
    /** The part link opens in a new tab, as it did before the shared frame. */
    handleShellOpen(event) { window.open('/lightning/r/' + event.detail + '/view', '_blank'); }
    handleEdit() {
        this[NavigationMixin.Navigate]({ type: 'standard__recordPage',
            attributes: { recordId: this.recordId, objectApiName: 'compliancequest__SQX_Nonconformance__c', actionName: 'edit' } });
    }
    // Ask CQ.AI: the Quality agent, told which triage step is open (in the page only)
    get agentName() { return this.inline ? 'CQAI_Quality' : null; }
    get askStep() { return this.done ? 'Triage complete' : this.showGlance ? GLANCE : STEPS[this.step] || GLANCE; }
    get askSuggestions() {
        const base = ASK[this.askStep] || ASK[GLANCE];
        return this.g.lot && (this.askStep === GLANCE || this.askStep === 'Impact') ? base + ',' + LOT_ASK : base;
    }
    /** Triage at a Glance: a link at the bottom right of the header (in the page only), opening it read-only in a pop-up. */
    get glanceLink() { return this.inline && !this.finished ? GLANCE : null; }
    handleGlance() { this.showGlance = true; }
    handleGlanceClose() { this.showGlance = false; }
    handleGlanceKey(event) { if (event.key === 'Escape') { this.showGlance = false; } }
    get glanceCls() { return !this.isGlance ? 'glancehide' : this.finished ? 'glancein' : 'cq-modal-back'; }
    get glanceBoxCls() { return this.finished ? '' : 'cq-modal glancebox'; }

    // ---- facts from the glance
    get g() { return this.glance || {}; }
    card(id) { return (this.g.cards || []).find((c) => c.id === id) || { facts: [] }; }
    fact(cardId, k) { return (this.card(cardId).facts || []).find((f) => f.k === k); }
    get title() { return (this.g.name || '') + (this.g.title ? ' · ' + this.g.title : ''); }
    // risk: CQ's Severity x Probability; CQ.AI fills both, the triager can move the cell
    get escaped() { return !!(this.rk && this.rk.escaped); }
    get suggestedScore() { return this.rk ? this.rk.severity * this.rk.likelihood : 0; }
    get suggestedRisk() { return this.escaped ? 'High' : band(this.suggestedScore); }
    get score() { return this.sev * this.lik; }
    get risk() { return this.escaped ? 'High' : band(this.score); }

    // ---- step rail (same pattern as the PHR workspace): a step ticks only when it has a valid answer
    get valid() {
        const v = [
            !!this.imp && !this.pendingLot && !this.unpickedLot,
            !!this.seen[1 + this.off],
            this.done
        ];
        return v;
    }
    get steps() {
        const subs = [
            this.impactSub,
            this.seen[1 + this.off] || this.done ? this.risk + ' · score ' + this.score + (this.riskChanged ? ' (changed)' : '') : 'CQ.AI suggests ' + this.suggestedRisk,
            this.nextSub
        ];
        const valid = this.valid;
        return STEPS.map((label, i) => {
            const stepDone = this.done || valid[i];
            const unseen = !this.done && !this.seen[i];
            return { i, n: i + 1, label, sub: unseen ? 'Not Reviewed' : subs[i], done: stepDone, notDone: !stepDone,
                cls: 'step' + (!this.done && i === this.step ? ' active' : '') + (stepDone ? ' done' : ''), locked: this.done };
        });
    }
    /** The rail as the shared frame (c-cq-ws-shell) draws it. */
    get railSteps() { return this.steps.map((s) => ({ label: s.label, sub: s.sub, done: s.done, active: s.cls.includes('active'), locked: s.locked })); }
    get progress() { return this.steps.filter((x) => x.done).length + ' of ' + this.steps.length + ' steps complete'; }
    get live() { return this.booted && !this.done; }
    /** The glance shows in a pop-up from the header link, and in the page once triage is done. */
    get isGlance() { return this.showGlance || (this.done && this.finished); }
    get showSummary() { return this.done && !this.finished; }
    handleFinish() {
        if (this.moved) { this.openNext(); return; }
        this.finished = true;
    }

    @wire(getRecord, { recordId: '$recordId', optionalFields: NC_NEXT })
    wiredNc({ data }) {
        if (data && data.fields && data.fields.compliancequest__SQX_Investigation__c) { this.ncInv = data.fields.compliancequest__SQX_Investigation__c.value; }
    }
    disconnectedCallback() { this.connected = false; }

    /**
     * After Complete Triage (Lou, 28 Nov: the page had to be refreshed by hand): wait for CQ to make the investigation, then
     * refresh the record so the page shows the next workspace. If the page has not switched by itself, reload it.
     */
    async openNext() {
        if (this.settingUp) { return; }
        this.settingUp = true;
        this.warning = 'Opening the next step. CQ is setting it up; this takes a few seconds.';
        const wait = (ms) => new Promise((resolve) => { setTimeout(resolve, ms); }); // eslint-disable-line @lwc/lwc/no-async-operation
        for (let i = 0; i < 10; i++) {
            try { await notifyRecordUpdateAvailable([{ recordId: this.recordId }]); } catch (e) { /* tries again */ }
            if (!this.invReq || this.ncInv) { break; }
            await wait(1500);
        }
        await wait(1200);
        if (this.connected) { window.location.reload(); }
    }
    get isImpact() { return this.live && this.cur === 0; }
    get isRisk() { return this.live && this.cur === 1; }
    get isNext() { return this.live && this.cur === 2; }
    get working() { return !this.done; }

    // ---- step 1: Impact. The lots with the problem, how many of each, and what holds each one (CqTriageImpact).
    async loadImpact() {
        try { this.imp = await getImpact({ recordId: this.recordId }); this.impError = undefined; }
        catch (e) { this.impError = this.errText(e, 'Could not read the lots.'); this.imp = this.imp || null; }
    }
    errText(e, fallback) { return (e && e.body && e.body.message) || (e && e.message) || fallback; }
    get impReady() { return !!this.imp; }
    get impLoading() { return !this.imp && !this.impError; }
    get lotsEditable() { return !!this.imp && this.imp.editable && !this.done; }
    /** The reported lot when it is not stored yet: it needs a quantity before triage can complete. */
    get pendingLot() { return this.imp ? (this.imp.lots || []).find((l) => l.pending) : null; }
    get storedLots() { return this.imp ? (this.imp.lots || []).filter((l) => !l.pending) : []; }
    get lotRows() {
        if (!this.imp) { return []; }
        const all = this.imp.allLots || [];
        return (this.imp.lots || []).map((l, i) => {
            const key = l.id || 'pending';
            const own = (l.containments || []).map((c) => ({ key: key + c.id, id: c.id, name: c.name, titleText: c.title, titleTip: c.title }));
            const every = all.map((c) => ({ key: key + c.id, id: c.id, name: c.name, titleText: c.title + ' (all lots)', titleTip: c.title + ' (all lots)' }));
            const cns = [...own, ...every];
            const place = l.whereIs || '';
            const places = [{ value: '', label: 'Choose…', selected: !place }].concat((this.imp.whereOptions || []).map((o) => ({ value: o, label: o, selected: o === place })));
            const n = l.units || 0;
            const fromErp = l.serialized && l.whereFrom === 'ERP';
            return { ...l, key, i, part: l.part || '—',
                qtyText: l.qty == null ? '' : String(l.qty), cns, hasCn: cns.length > 0,
                canAddCn: !l.pending && this.lotsEditable, needQty: l.pending && !l.serialized, qtyOff: !this.lotsEditable || this.lotBusy,
                plainQty: !l.serialized,
                unitsText: n ? n + (n === 1 ? ' unit' : ' units') : (this.lotsEditable ? 'Pick Units' : 'No units'),
                unitsOf: n && l.lotUnits ? 'of ' + l.lotUnits : '',
                unitsTip: 'Scan, type or pick the serial numbers of the units with the problem',
                unitsOff: !this.lotsEditable && !n,
                whereErp: fromErp, whereText: fromErp ? l.whereIs : '', whereSplitTip: l.whereSplit || 'Where the ERP says the picked units are',
                places, whereOff: l.pending || !this.lotsEditable || this.lotBusy,
                whereTip: l.pending ? (l.serialized ? 'Pick the units first' : 'Save the quantity first') : 'Where the lot is now: it decides the containment CQ.AI suggests',
                showRemove: l.canRemove && this.lotsEditable };
        });
    }
    get hasLots() { return this.lotRows.length > 0; }
    get lotHeader() {
        const lots = this.imp ? (this.imp.lots || []).map((l) => l.lot) : [];
        if (!lots.length) { return this.dash(this.g.lot); }
        return lots[0] + (lots.length > 1 ? ' +' + (lots.length - 1) : '');
    }
    get cnCount() {
        if (!this.imp) { return 0; }
        return (this.imp.allLots || []).length + (this.imp.lots || []).reduce((n, l) => n + (l.containments || []).length, 0);
    }
    get impactSub() {
        if (!this.imp) { return 'Not checked'; }
        if (this.pendingLot) { return 'Lot ' + this.pendingLot.lot + (this.pendingLot.serialized ? ' needs its units' : ' needs a quantity'); }
        if (this.unpickedLot) { return 'Lot ' + this.unpickedLot.lot + ' needs its units'; }
        const n = this.storedLots.length, c = this.cnCount;
        if (!n) { return c ? c + (c === 1 ? ' containment' : ' containments') : 'No lot'; }
        // serialized lots: how many units are picked (board 15)
        const u = this.storedLots.filter((l) => l.serialized).reduce((t, l) => t + (l.units || 0), 0);
        const units = u ? ' · ' + u + (u === 1 ? ' unit' : ' units') : '';
        return n + (n === 1 ? ' lot' : ' lots') + units + (c ? ' · ' + c + (c === 1 ? ' containment' : ' containments') : '');
    }
    get contained() { return this.cnCount > 0; }
    /** Board 22 (Lou, 29 Nov): the Lots card's tag. Complete when every lot has its quantity or units and a containment. */
    get lotsTag() {
        const lots = (this.imp && this.imp.lots) || [];
        const all = ((this.imp && this.imp.allLots) || []).length > 0;
        const uncontained = all ? 0 : lots.filter((l) => !(l.containments || []).length).length;
        // board 33 (Lou, 1 Dec): an NC with no lot and nothing half-entered is complete, as the step list already says
        const ok = !lots.length ? !this.newLot : this.storedLots.length > 0 && !this.pendingLot && !this.unpickedLot && !uncontained;
        return { text: ok ? 'Complete' : 'Pending', cls: 'cq-pill soft ' + (ok ? 'pos' : 'warn'),
            count: this.impactSub + (uncontained ? ' · ' + (uncontained === 1 ? 'containment missing' : uncontained + ' without a containment') : '') };
    }
    get impactInstr() {
        return this.imp && this.imp.serialized
            ? 'Confirm each lot with the problem, then scan or pick the serial numbers of the affected units, and add a containment for every lot.'
            : 'Confirm each lot with the problem and how many units are affected, then add a containment for every lot.';
    }
    /** Saves a quantity: the reported lot's first one (it is stored then), or a change to a stored lot's. */
    async handleQty(event) {
        const key = event.target.dataset.key;
        const raw = event.target.value;
        const l = (this.imp.lots || []).find((x) => (x.id || 'pending') === key);
        if (!l) { return; }
        const qty = raw === '' ? null : Number(raw);
        if (!l.pending && qty === (l.qty == null ? null : Number(l.qty))) { return; }
        if (qty === null || !(qty > 0)) { this.lotError = 'Lot ' + l.lot + ': enter how many units have the problem.'; return; }
        await this.lotCall(() => saveLot({ recordId: this.recordId, impactedId: l.id || null, lot: l.lot, quantity: qty }));
    }
    /** The reported lot's quantity, when it is not stored yet: Save Quantity stores what is in its box. */
    async handleSavePending() {
        const box = this.template.querySelector('input.qty[data-key="pending"]');
        const l = this.pendingLot;
        if (!box || !l) { return; }
        const qty = box.value === '' ? null : Number(box.value);
        if (qty === null || !(qty > 0)) { this.lotError = 'Lot ' + l.lot + ': enter how many units have the problem.'; return; }
        await this.lotCall(() => saveLot({ recordId: this.recordId, impactedId: null, lot: l.lot, quantity: qty }));
    }
    async lotCall(call) {
        if (this.lotBusy) { return false; }
        this.lotBusy = true; this.lotError = undefined;
        this.ensureStarted();
        let ok = false;
        try { await call(); ok = true; await this.loadImpact(); this.dispatchEvent(new CustomEvent('changed')); }
        catch (e) { this.lotError = this.errText(e, 'The lot was not saved.'); }
        this.lotBusy = false;
        return ok;
    }
    // + Add Lot: a row at the foot of the table, filled in from a suggested lot or typed
    get addingLot() { return !!this.newLot; }
    handleAddLot() { this.newLot = { lot: '', qty: '' }; this.lotError = undefined; }
    handleAddSuggested(event) { this.newLot = { lot: event.currentTarget.dataset.lot, qty: '' }; this.lotError = undefined; }
    handleNewLot(event) { this.newLot = { ...this.newLot, [event.target.dataset.f]: event.target.value }; }
    handleNewLotCancel() { this.newLot = null; }
    get cantSaveLot() { return this.lotBusy || !this.newLot || !String(this.newLot.lot).trim() || !(Number(this.newLot.qty) > 0); }
    async handleNewLotSave() {
        if (this.cantSaveLot) { return; }
        const n = this.newLot;
        const ok = await this.lotCall(() => saveLot({ recordId: this.recordId, impactedId: null, lot: String(n.lot).trim(), quantity: Number(n.qty) }));
        if (ok) { this.newLot = null; }
    }
    handleNewLotKey(event) { if (event.key === 'Enter') { this.handleNewLotSave(); } else if (event.key === 'Escape') { this.newLot = null; } }
    // ---- Units (board 15): a lot of a serialized part is scoped by serial number, picked from the ERP's units of the lot
    /** A stored lot of a serialized part with no units picked yet: triage can't complete until it has them. */
    get unpickedLot() { return this.imp ? (this.imp.lots || []).find((l) => l.serialized && !l.pending && !l.units) : null; }
    /** The column says Units when every lot on the NC is scoped by serial number (board 15). */
    get qtyHead() { const l = this.imp ? this.imp.lots || [] : []; return l.length && l.every((x) => x.serialized) ? 'Units' : 'Quantity'; }
    get newLotSerialized() { return !!this.imp && this.imp.serialized; }
    get cantPickNew() { return this.lotBusy || !this.newLot || !String(this.newLot.lot).trim(); }
    handleNewLotPick() { if (!this.cantPickNew) { this.openUnits(null, String(this.newLot.lot).trim()); } }
    handleUnitsOpen(event) { this.openUnits(event.currentTarget.dataset.id || null, event.currentTarget.dataset.lot); }
    async openUnits(impactedId, lot) {
        this.un = { impactedId, lot, data: null, picked: {}, manual: [], filter: 'all', ask: null, notice: '', jump: null, loading: true, saving: false, error: undefined, focus: true };
        try {
            const data = await getUnits({ recordId: this.recordId, impactedId, lot });
            const picked = {};
            (data.units || []).forEach((u) => { if (u.id && u.picked) { picked[u.id] = true; } });
            const manual = (data.units || []).filter((u) => u.notInErp).map((u) => ({ serial: u.serial, reason: u.reason || '', decided: u.decided }));
            this.un = { ...this.un, data, lot: data.lot, picked, manual, loading: false };
        } catch (e) {
            this.un = { ...this.un, loading: false, error: this.errText(e, 'Could not read the units.') };
        }
    }
    get unOpen() { return !!this.un; }
    get unTitle() { return 'Units on Lot ' + (this.un ? this.un.lot : ''); }
    get unSub() {
        const d = this.un && this.un.data;
        if (!d) { return this.un && this.un.loading ? 'Reading the units…' : ''; }
        const part = this.imp && this.imp.partName ? this.imp.partName + ' · ' : '';
        const when = d.asOf ? ' · as of ' + new Date(d.asOf).toLocaleString(undefined, { month: 'short', day: 'numeric', hour: 'numeric', minute: '2-digit' }) : '';
        return part + d.total + (d.total === 1 ? ' unit' : ' units') + ' in the ERP' + when;
    }
    get unReady() { return !!(this.un && this.un.data); }
    get unEditable() { return !!(this.un && this.un.data && this.un.data.editable) && this.lotsEditable; }
    get unErpUnits() { return this.un && this.un.data ? (this.un.data.units || []).filter((u) => !!u.id) : []; }
    get unCount() { return this.un ? Object.keys(this.un.picked).filter((k) => this.un.picked[k]).length + this.un.manual.length : 0; }
    get unCountText() { const n = this.unCount; return n + (n === 1 ? ' unit' : ' units'); }
    get unManualNote() { const m = this.un ? this.un.manual.length : 0; return m ? ' · ' + m + ' not in the ERP' : ''; }
    get unSaveLabel() { if (this.un && this.un.saving) { return 'Saving…'; } const n = this.unCount; return 'Save ' + n + (n === 1 ? ' Unit' : ' Units'); }
    get cantSaveUnits() { return !this.un || this.un.saving || this.un.loading || !this.unCount || !this.unEditable || !!this.un.ask; }
    /** The filter chips: all, each place the ERP has units, picked, not in the ERP. */
    get unFilters() {
        if (!this.un || !this.un.data) { return []; }
        const erp = this.unErpUnits;
        const by = {};
        erp.forEach((u) => { const k = u.status || 'Unknown'; by[k] = (by[k] || 0) + 1; });
        const order = ['In Stock', 'In Production', 'At Receiving', 'In Finished Goods', 'Shipped', 'Returned', 'Scrapped', 'Unknown'];
        const list = [{ id: 'all', label: 'All ' + erp.length }];
        order.concat(Object.keys(by).filter((k) => !order.includes(k))).forEach((k) => { if (by[k]) { list.push({ id: 's:' + k, label: k + ' ' + by[k] }); } });
        list.push({ id: 'picked', label: 'Picked ' + this.unCount });
        if (this.un.manual.length) { list.push({ id: 'manual', label: 'Not in the ERP ' + this.un.manual.length }); }
        return list.map((f) => ({ ...f, cls: 'fchip' + (this.un.filter === f.id ? ' on' : ''), pressed: String(this.un.filter === f.id) }));
    }
    handleUnFilter(event) { this.un = { ...this.un, filter: event.currentTarget.dataset.id }; }
    /** The rows shown: units added that the ERP does not know first, then the ERP's units, filtered. */
    get unRows() {
        if (!this.un || !this.un.data) { return []; }
        const f = this.un.filter;
        const editable = this.unEditable;
        const manual = (f === 'all' || f === 'picked' || f === 'manual') ? this.un.manual.map((m) => ({
            key: 'm:' + m.serial, serial: m.serial, manual: true, checked: true, off: !editable || m.decided,
            whereText: 'Not in the ERP', reasonText: m.reason ? '"' + m.reason + '"' : '', other: '', canEdit: editable && !m.decided,
            rowCls: 'pk' + (this.un.jump === m.serial ? ' jump' : '')
        })) : [];
        if (f === 'manual') { return manual; }
        const erp = this.unErpUnits.filter((u) => f === 'all' || (f === 'picked' ? !!this.un.picked[u.id] : f === 's:' + (u.status || 'Unknown')));
        return manual.concat(erp.slice(0, 500).map((u) => {
            const on = !!this.un.picked[u.id];
            return { key: u.id, id: u.id, serial: u.serial, manual: false, checked: on, off: !editable || (on && u.decided),
                whereText: (u.status || '—') + (u.place ? ' · ' + u.place : ''), reasonText: '', other: u.otherNc ? 'On ' + u.otherNc : '',
                canEdit: false, rowCls: (on ? 'pk' : u.otherNc ? 'oth' : '') + (this.un.jump === u.serial ? ' jump' : '') };
        }));
    }
    get unMoreText() {
        if (!this.un || !this.un.data) { return ''; }
        const shown = this.unErpUnits.length;
        if (this.un.data.more) { return 'Showing the first ' + shown + ' of ' + this.un.data.total + ' units: scan or type a serial to find one not listed.'; }
        return '';
    }
    get unNoRows() { return this.unReady && this.unRows.length === 0; }
    get unAllChecked() { const r = this.unRows.filter((x) => !x.off); return r.length > 0 && r.every((x) => x.checked); }
    handleUnToggle(event) {
        const id = event.target.dataset.id;
        const serial = event.target.dataset.serial;
        if (!this.un || !this.unEditable) { return; }
        if (!id) { this.un = { ...this.un, manual: this.un.manual.filter((m) => m.serial !== serial || m.decided) }; return; }
        this.un = { ...this.un, picked: { ...this.un.picked, [id]: event.target.checked }, jump: null };
    }
    handleUnToggleAll(event) {
        if (!this.un || !this.unEditable) { return; }
        const on = event.target.checked;
        const picked = { ...this.un.picked };
        this.unRows.forEach((r) => { if (r.id && !r.off) { picked[r.id] = on; } });
        this.un = { ...this.un, picked };
    }
    handleUnPickStock() {
        if (!this.un || !this.unEditable) { return; }
        const picked = { ...this.un.picked };
        this.unErpUnits.forEach((u) => { if (u.status === 'In Stock') { picked[u.id] = true; } });
        this.un = { ...this.un, picked };
    }
    handleUnClear() {
        if (!this.un || !this.unEditable) { return; }
        const picked = {};
        this.unErpUnits.forEach((u) => { if (u.decided && this.un.picked[u.id]) { picked[u.id] = true; } });
        this.un = { ...this.un, picked, manual: this.un.manual.filter((m) => m.decided) };
    }
    /** Scan or type (the same box): Enter ticks each serial; a pasted list ticks them all. One the ERP does not have asks to add it. */
    async handleUnScanKey(event) {
        if (event.key !== 'Enter') { return; }
        event.preventDefault();
        const box = event.target;
        const raw = String(box.value || '');
        const serials = raw.split(/[\s,;]+/).map((x) => x.trim()).filter(Boolean);
        if (!serials.length || !this.un || !this.un.data || !this.unEditable) { return; }
        box.value = '';
        const byKey = {};
        this.unErpUnits.forEach((u) => { byKey[u.serial.toUpperCase()] = u; });
        const picked = { ...this.un.picked };
        const unknown = [];
        let jump = null;
        serials.forEach((sn) => {
            const u = byKey[sn.toUpperCase()];
            if (u) { picked[u.id] = true; jump = u.serial; }
            else if (!this.un.manual.some((m) => m.serial.toUpperCase() === sn.toUpperCase())) { unknown.push(sn); }
        });
        this.un = { ...this.un, picked, jump, notice: '', filter: jump ? 'all' : this.un.filter };
        if (!unknown.length) { this.scrollToJump(); return; }
        const first = unknown[0];
        let elsewhere = null;
        try { elsewhere = await findSerial({ serial: first }); } catch (e) { elsewhere = null; }
        const rest = unknown.length > 1 ? ' Also not in this lot: ' + unknown.slice(1).join(', ') + '.' : '';
        if (elsewhere && elsewhere.toUpperCase() !== String(this.un.lot).toUpperCase()) {
            this.un = { ...this.un, notice: first + ' is in lot ' + elsewhere + ' in the ERP, not lot ' + this.un.lot + '.' + rest };
            return;
        }
        this.un = { ...this.un, ask: { serial: first, reason: '', edit: false }, notice: rest.trim() };
    }
    scrollToJump() {
        Promise.resolve().then(() => {
            const row = this.template.querySelector('tr.jump');
            if (row && row.scrollIntoView) { row.scrollIntoView({ block: 'nearest' }); }
        });
    }
    get unAskText() { return this.un && this.un.ask ? this.un.ask.serial : ''; }
    get unAskLot() { return this.un ? this.un.lot : ''; }
    get unAskEdit() { return !!(this.un && this.un.ask && this.un.ask.edit); }
    get unAskBtn() { return this.unAskEdit ? 'Save Reason' : 'Add Unit'; }
    get cantAddManual() { return !this.un || !this.un.ask || !String(this.un.ask.reason).trim(); }
    handleUnReason(event) { this.un = { ...this.un, ask: { ...this.un.ask, reason: event.target.value } }; }
    handleUnAskKey(event) { if (event.key === 'Enter') { this.handleUnAdd(); } else if (event.key === 'Escape') { this.handleUnAskCancel(); } }
    handleUnAdd() {
        if (this.cantAddManual) { return; }
        const a = this.un.ask;
        const reason = String(a.reason).trim();
        const manual = a.edit ? this.un.manual.map((m) => (m.serial === a.serial ? { ...m, reason } : m)) : [{ serial: a.serial, reason, decided: false }, ...this.un.manual];
        this.un = { ...this.un, manual, ask: null, jump: a.serial };
        this.scrollToJump();
    }
    handleUnAskCancel() { this.un = { ...this.un, ask: null }; }
    handleUnEditReason(event) {
        const serial = event.currentTarget.dataset.serial;
        const m = this.un.manual.find((x) => x.serial === serial);
        if (m) { this.un = { ...this.un, ask: { serial, reason: m.reason, edit: true } }; }
    }
    handleUnCancel() { if (this.un && !this.un.saving) { this.un = null; } }
    handleUnKey(event) { if (event.key === 'Escape' && !(this.un && this.un.ask)) { this.handleUnCancel(); } }
    async handleUnSave() {
        if (this.cantSaveUnits) { return; }
        const u = this.un;
        this.un = { ...u, saving: true, error: undefined };
        this.ensureStarted();
        try {
            await saveUnits({ recordId: this.recordId, impactedId: u.impactedId, lot: u.lot,
                lotUnitIds: Object.keys(u.picked).filter((k) => u.picked[k]),
                manualJson: JSON.stringify(u.manual.map((m) => ({ serial: m.serial, reason: m.reason }))) });
            this.un = null;
            if (this.newLot && !u.impactedId) { this.newLot = null; }
            await this.loadImpact();
            this.dispatchEvent(new CustomEvent('changed'));
        } catch (e) {
            this.un = { ...u, saving: false, error: this.errText(e, 'The units were not saved.') };
        }
    }

    async handleRemoveLot(event) {
        const id = event.currentTarget.dataset.id;
        await this.lotCall(() => removeLot({ recordId: this.recordId, impactedId: id }));
    }
    /** Where Is It? (board 11): saved on the lot straight away. */
    async handleWhere(event) {
        const id = event.target.dataset.id;
        const value = event.target.value;
        if (!id) { return; }
        await this.lotCall(() => setWhere({ recordId: this.recordId, impactedId: id, value }));
    }
    // Other NCs on These Lots (board 11): every other NC with one of these lots; Possibly Related marks one to look at
    get otherRows() {
        const list = (this.imp && this.imp.others) || [];
        return list.map((o) => ({ ...o, url: '/' + o.id, lot: o.lot || '—', title: o.title || '—', owner: o.owner || '—',
            when: this.dateText(o.reported), canMark: this.lotsEditable,
            thereTip: o.name + ' marked this NC Possibly Related',
            rowCls: o.related || o.relatedThere ? 'rel' : '' }));
    }
    get hasOthers() { return this.otherRows.length > 0; }
    /** Board 33 (Lou, 1 Dec): the card only shows once the NC has a lot (or something to list). */
    get showOthersCard() { return this.hasOthers || ((this.imp && this.imp.lots) || []).length > 0; }
    get showOthers() { return this.hasOthers && this.othersOpen; }
    get othersToggleText() { return this.othersOpen ? 'Hide' : 'Show'; }
    get othersOpenText() { return String(this.othersOpen); }
    handleOthersToggle() { this.othersOpen = !this.othersOpen; }
    get othersLine() {
        const list = (this.imp && this.imp.others) || [];
        if (!list.length) { return 'None'; }
        const open = list.filter((o) => o.open).length;
        const rel = list.filter((o) => o.related || o.relatedThere).length;
        return list.length + ' found · ' + open + ' open' + (rel ? ' · ' + rel + ' possibly related' : '');
    }
    dateText(d) { return d ? new Date(String(d).length === 10 ? d + 'T00:00:00' : d).toLocaleDateString(undefined, { month: 'short', day: 'numeric' }) : '—'; }
    async handleRelated(event) {
        const id = event.currentTarget.dataset.id;
        const on = event.currentTarget.dataset.on === 'true';
        if (this.relBusy || !id) { return; }
        this.relBusy = true; this.relError = undefined;
        this.ensureStarted();
        try {
            await markRelated({ recordId: this.recordId, otherId: id, marked: on });
            this.imp = { ...this.imp, others: (this.imp.others || []).map((o) => (o.id === id ? { ...o, related: on } : o)) };
        } catch (e) {
            this.relError = this.errText(e, 'The mark was not saved.');
        }
        this.relBusy = false;
    }
    // CQ.AI's suggested lots: other lots of the part worth checking; Add Lot or Not Affected
    get suggestionRows() {
        if (!this.imp || !this.lotsEditable) { return []; }
        return (this.imp.suggestions || []).filter((s) => !this.notAffected[s.lot]).map((s) => ({ ...s, key: s.lot, statusText: s.status || '—' }));
    }
    get hasSuggestions() { return this.suggestionRows.length > 0; }
    handleNotAffected(event) { this.notAffected = { ...this.notAffected, [event.currentTarget.dataset.lot]: true }; this.persist(); }
    get allLotCns() { return this.imp ? (this.imp.allLots || []).map((c) => ({ ...c, key: c.id, url: '/' + c.id })) : []; }
    get canAddAll() { return this.lotsEditable; }
    // Add Containment: a pop-up for one lot (or all lots); created in CQ straight away, linked to the lot
    /** What CQ.AI suggests depends on where the lot is (board 11): in stock, in production, at receiving, shipped... */
    get cnSuggestions() {
        const lot = this.cn && this.cn.lotName;
        const the = lot ? 'lot ' + lot : 'every lot of this part';
        const by = {
            'In Stock': ['Quarantine ' + the + ' in the warehouse', 'Block ' + the + ' in the ERP', 'Tag and segregate ' + the],
            'In Production': ['Stop the line running ' + the, 'Hold the work order for ' + the, '100% inspect ' + the + ' before it moves on'],
            'At Receiving': ['Hold ' + the + ' at receiving', 'Reject ' + the + ' and tell the supplier', '100% inspect ' + the + ' at receiving'],
            'Shipped': ['Stop further shipments of ' + the, 'Identify the customers who received ' + the, 'Quarantine what is left of ' + the],
            'In Finished Goods': ['Hold the finished goods made with ' + the, 'Identify the finished goods lots that used ' + the, 'Stop shipments of those finished goods'],
            'Unknown': ['Locate ' + the, 'Hold ' + the + ' wherever it is found', 'Check shipments of ' + the]
        };
        const defs = by[this.cn && this.cn.place] || [lot ? 'Hold lot ' + lot : 'Hold all lots of this part on hand', lot ? '100% inspect what is left of lot ' + lot : '100% inspect remaining stock of this part', 'Stop the process until the cause is known'];
        return defs.map((t, i) => ({ key: 'c' + i, text: t, pressed: this.cn && this.cn.title === t ? 'true' : 'false', cls: 'cq-chip' + (i === 0 ? ' ai' : '') }));
    }
    get cnSuggestLabel() { return this.cn && this.cn.place ? 'CQ.AI Suggests for a Lot ' + this.cn.place : 'CQ.AI Suggests'; }
    placeOf(lotId) {
        const l = this.imp && (this.imp.lots || []).find((x) => x.id === lotId);
        if (l) { return l.whereIs || null; }
        // all lots: the place when every lot shares one
        const set = new Set((this.imp ? this.imp.lots || [] : []).map((x) => x.whereIs || ''));
        return set.size === 1 ? [...set][0] || null : null;
    }
    openCn(lotId, lotName) {
        this.cn = { editId: null, lotId: lotId || null, lotName: lotName || null, place: this.placeOf(lotId || null), title: '', desc: '', due: this.inDays(1), assignee: userId, saving: false, error: undefined };
    }
    handleAddCn(event) { this.openCn(event.currentTarget.dataset.id, event.currentTarget.dataset.lot); }
    handleAddAllCn() { this.openCn(null, null); }
    /** Clicking a containment opens it in this pop-up to change or remove (never CQ's own containment page). */
    handleCnOpen(event) {
        const id = event.currentTarget.dataset.id;
        if (!this.imp) { return; }
        let ref; let lot;
        (this.imp.lots || []).forEach((l) => { (l.containments || []).forEach((c) => { if (c.id === id) { ref = c; lot = l; } }); });
        if (!ref) { ref = (this.imp.allLots || []).find((c) => c.id === id); }
        if (!ref) { return; }
        this.cn = { editId: ref.id, name: ref.name, status: ref.status, lotId: lot ? lot.id : null, lotName: lot ? lot.lot : null,
            place: this.placeOf(lot ? lot.id : null), title: ref.title || '', desc: ref.description || '', due: ref.due || this.inDays(1),
            assignee: ref.assigneeId || userId, saving: false, error: undefined, readOnly: !this.lotsEditable };
    }
    get cnCanRemove() { return !!this.cn && !!this.cn.editId && this.lotsEditable && this.cn.status !== 'Completed'; }
    get cnRemoveLabel() { return this.cn && this.cn.removing ? 'Removing…' : 'Remove'; }
    async handleCnRemove() {
        const c = this.cn;
        if (!c || !c.editId || c.saving) { return; }
        this.cn = { ...c, saving: true, removing: true, error: undefined };
        try {
            await removeContainment({ recordId: this.recordId, containmentId: c.editId });
            this.added = this.added.filter((a) => a.name !== c.name);
            this.cn = null;
            this.persist();
            await this.loadImpact();
            this.dispatchEvent(new CustomEvent('changed'));
        } catch (e) {
            this.cn = { ...c, saving: false, removing: false, error: this.errText(e, 'Could not remove the containment.') };
        }
    }
    get cnTitle() {
        if (this.cn && this.cn.editId) { return 'Containment ' + this.cn.name; }
        return this.cn && this.cn.lotName ? 'Add Containment for Lot ' + this.cn.lotName : 'Add Containment for All Lots';
    }
    get cnSub() { return (this.g.name || '') + (this.cn && this.cn.lotName ? ' · Lot ' + this.cn.lotName : ' · Every lot on this NC') + (this.imp && this.imp.partName ? ' · ' + this.imp.partName : ''); }
    handleCnPick(event) { this.cn = { ...this.cn, title: event.currentTarget.dataset.t }; }
    handleCnInput(event) { this.cn = { ...this.cn, [event.target.dataset.f]: event.target.value }; }
    handleCnAssignee(event) { this.cn = { ...this.cn, assignee: (event.detail && event.detail.recordId) || null }; }
    handleCnCancel() { if (this.cn && !this.cn.saving) { this.cn = null; } }
    handleCnKey(event) { if (event.key === 'Escape') { this.handleCnCancel(); } }
    get cantCn() { return !this.cn || this.cn.saving || !String(this.cn.title).trim() || !this.cn.due; }
    get cnSaveLabel() {
        if (this.cn && this.cn.editId) { return this.cn.saving && !this.cn.removing ? 'Saving…' : 'Save Changes'; }
        return this.cn && this.cn.saving ? 'Adding…' : 'Add Containment';
    }
    async handleCnSave() {
        if (this.cantCn) { return; }
        const c = this.cn;
        this.cn = { ...c, saving: true, error: undefined };
        this.ensureStarted();
        if (c.editId) {
            try {
                await updateContainment({ recordId: this.recordId, containmentId: c.editId, title: String(c.title).trim(), description: c.desc, dueDate: c.due, assigneeId: c.assignee });
                this.cn = null;
                await this.loadImpact();
                this.dispatchEvent(new CustomEvent('changed'));
            } catch (e) {
                this.cn = { ...c, saving: false, error: this.errText(e, 'Could not save the containment.') };
            }
            return;
        }
        try {
            const name = await addContainment({ recordId: this.recordId, impactedId: c.lotId, title: String(c.title).trim(), description: c.desc, dueDate: c.due, assigneeId: c.assignee });
            this.added = [...this.added, { key: name, name, title: String(c.title).trim(), due: c.due, lot: c.lotName }];
            this.cn = null;
            this.persist();
            await this.loadImpact();
            this.dispatchEvent(new CustomEvent('changed'));
        } catch (e) {
            this.cn = { ...c, saving: false, error: this.errText(e, 'Could not add the containment.') };
        }
    }
    /** The earliest due date of the containments added here, for the NC's own Containment Due. */
    get cnDue() {
        const d = this.added.map((a) => a.due).filter(Boolean).sort();
        return d.length ? d[0] : null;
    }
    // ---- step 2: risk heat map
    get heatRows() {
        const r = this.rk || {};
        return [5, 4, 3, 2, 1].map((sv) => ({
            key: 's' + sv, num: String(sv), rest: ' - ' + SEV[sv - 1],
            cells: [1, 2, 3, 4, 5].map((lk) => {
                const n = sv * lk;
                const on = sv === this.sev && lk === this.lik;
                const sug = sv === r.severity && lk === r.likelihood;
                const base = !!r.repeatRaised && sv === r.severity && lk === r.baseLikelihood;
                const sevText = sv + ' - ' + SEV[sv - 1] + ' Severity';
                const likText = lk + ' - ' + LIK[lk - 1] + ' Likelihood';
                return { key: sv + '-' + lk, s: sv, l: lk, n, text: band(n), sug, pressed: on ? 'true' : 'false',
                    lvlCls: 'lvl ' + band(n).toLowerCase(), tipSev: sevText, tipLik: likText,
                    aria: band(n) + ', score ' + n + ' of 25, ' + sevText + ' x ' + likText,
                    cls: 'cell ' + (sug ? 'sug' : band(n).toLowerCase()) + (on ? ' on' : '') + (base ? ' base' : '') };
            })
        }));
    }
    get heatCols() { return LIK.map((l, i) => ({ key: 'l' + i, num: String(i + 1), word: l })); }
    get sevLabel() { return this.sev + ' - ' + SEV[this.sev - 1]; }
    get likLabel() { return this.lik + ' - ' + LIK[this.lik - 1]; }
    get riskReady() { return !!this.rk; }
    get sevHead() { return this.rk ? this.rk.severity + ' - ' + SEV[this.rk.severity - 1] : ''; }
    get likHead() { return this.rk ? this.rk.likelihood + ' - ' + LIK[this.rk.likelihood - 1] : ''; }
    get sevWhy() {
        const r = this.rk || {};
        return r.severityAssumed ? 'No severity is recorded on the NC, its failure code or the part, so Moderate is assumed.' : 'Taken from: ' + r.severityWhy + '.';
    }
    get likWhy() {
        const n = (this.rk && this.rk.count) || 0;
        return (n === 1 ? '1 other nonconformance' : n + ' other nonconformances') + ' on this part in the last 14 days.';
    }
    get recentList() { return this.rk && this.rk.recent && this.rk.recent.length ? this.rk.recent.join(', ') : ''; }
    get escapedWhy() { return this.rk ? this.rk.escapedWhy : ''; }
    get riskCls() { return 'lvl ' + this.risk.toLowerCase(); }
    get sugCls() { return 'lvl ' + this.suggestedRisk.toLowerCase(); }
    /** Board 23 (Lou, 29 Nov): the Risk Matrix card's tag. */
    get riskTag() {
        const c = this.riskChanged;
        return { text: c ? 'Changed' : 'As Suggested', cls: 'cq-pill soft ' + (c ? 'warn' : 'ready'), count: this.risk + ' · score ' + this.score + ' of 25' };
    }
    get riskChanged() { return !!this.rk && (this.sev !== this.rk.severity || this.lik !== this.rk.likelihood); }
    handleCell(event) {
        this.sev = Number(event.currentTarget.dataset.s);
        this.lik = Number(event.currentTarget.dataset.l);
    }

    // ---- step 3: investigation links (optional, research only; never replaces the NC's own investigation)
    get linksReady() { return !!this.lk; }
    get ownLine() {
        const l = this.lk || {};
        if (l.ownName) { return 'This NC has its own investigation: ' + l.ownName + '.'; }
        return 'This NC gets its own investigation.';
    }
    get linkItems() {
        const base = (this.lk && this.lk.items) || [];
        return [...base, ...this.extra].map((v) => {
            const on = v.linked || !!this.picks[v.id];
            return { ...v, on, pressed: on ? 'true' : 'false', tick: on ? '✓' : '',
                meta: [v.ncName ? 'From ' + v.ncName : '', v.status, v.linked ? 'Already linked' : v.why].filter(Boolean).join(' · '),
                cls: 'act inv' + (on ? ' on' : v.suggested ? ' sug' : '') };
        });
    }
    get sugItems() { return this.linkItems.filter((v) => v.suggested || v.linked || v.mine); }
    get otherItems() { return this.linkItems.filter((v) => !(v.suggested || v.linked || v.mine)); }
    get hasSug() { return this.sugItems.length > 0; }
    get hasOther() { return this.otherItems.length > 0; }
    get noLinks() { return this.linksReady && !this.linkItems.length; }
    /** One page of a list, and its page links: all of them up to 7 pages, otherwise the first, the last and two either side of the current one. */
    pager(list, page, w) {
        const n = Math.max(1, Math.ceil(list.length / LINK_PAGE));
        const cur = Math.min(page, n - 1);
        const keep = [];
        for (let i = 0; i < n; i++) { if (n <= 7 || i === 0 || i === n - 1 || Math.abs(i - cur) <= 2) { keep.push(i); } }
        const items = [];
        keep.forEach((i, k) => {
            if (k > 0 && i - keep[k - 1] > 1) { items.push({ key: w + 'g' + i, text: '…', cls: 'pg gap', off: true, label: 'More pages' }); }
            const on = i === cur;
            items.push({ key: w + 'p' + i, p: String(i), text: String(i + 1), cls: 'pg' + (on ? ' on' : ''), off: on, current: on ? 'page' : 'false', label: 'Page ' + (i + 1) });
        });
        return { w, cur, n, has: list.length > LINK_PAGE, shown: list.slice(cur * LINK_PAGE, (cur + 1) * LINK_PAGE), items, prevOff: cur === 0, nextOff: cur >= n - 1 };
    }
    get sugPg() { return this.pager(this.sugItems, this.sugPage, 'sug'); }
    get otherPg() { return this.pager(this.otherItems, this.otherPage, 'other'); }
    handleLinkPage(event) {
        const d = event.currentTarget.dataset;
        const pg = d.w === 'sug' ? this.sugPg : this.otherPg;
        const p = d.p === 'prev' ? pg.cur - 1 : d.p === 'next' ? pg.cur + 1 : Number(d.p);
        this[d.w + 'Page'] = Math.max(0, Math.min(pg.n - 1, p));
    }
    get otherLabel() { return 'Other Investigations on This Part (' + this.otherItems.length + ')'; }
    get chosenLinks() { return this.linkItems.filter((v) => v.on && !v.linked); }
    get linkCount() { return this.chosenLinks.length; }
    handleLink(event) {
        const id = event.currentTarget.dataset.id;
        const v = this.linkItems.find((x) => x.id === id);
        if (!v || v.linked) { return; }
        this.picks = { ...this.picks, [id]: !this.picks[id] };
    }
    async handlePick(event) {
        const id = event.detail && event.detail.recordId;
        const picker = event.target;
        if (!id) { return; }
        this.linkError = undefined;
        const have = this.linkItems.find((x) => x.id === id || x.id.substring(0, 15) === id.substring(0, 15));
        if (have) {
            if (!have.linked) { this.picks = { ...this.picks, [have.id]: true }; }
        } else {
            try {
                const v = await getOne({ recordId: this.recordId, investigationId: id });
                if (v.ncName && v.ncName === this.g.name) {
                    this.linkError = v.name + " is this NC's own investigation, so it is not linked.";
                } else {
                    this.extra = [...this.extra, { ...v, mine: true }];
                    this.picks = { ...this.picks, [v.id]: true };
                    this.sugPage = Math.ceil(this.sugItems.length / LINK_PAGE) - 1;   // show the one just added
                }
            } catch (e) {
                this.linkError = (e && e.body && e.body.message) || 'Could not add that investigation.';
            }
        }
        if (picker && picker.clearSelection) { picker.clearSelection(); }
    }

    handleInput(event) { this[event.target.dataset.f] = event.target.value; }

    // ---- step 3: next steps (disposition, investigation, approvals). CQ.AI suggests, the triager decides.
    get nextReady() { return !!this.nx && !!this.lk; }
    get dispReq() { return this.disp === 'req'; }
    get invReq() { return this.inv === 'inv'; }
    get dispOpts() { return this.choiceOpts([['req', 'Required'], ['no', 'Not Required']], this.disp, this.nx && this.nx.dispSuggest); }
    get invOpts() { return this.choiceOpts([['inv', 'Investigate'], ['log', 'Log Only']], this.inv, this.nx && this.nx.invSuggest); }
    choiceOpts(defs, chosen, sug) {
        return defs.map(([id, label]) => ({ id, label, pressed: chosen === id ? 'true' : 'false',
            cls: 'cq-chip wide' + (id === sug ? ' ai' : '') }));
    }
    get dispSugText() { return this.nx ? (this.nx.dispSuggest === 'req' ? 'Required' : 'Not Required') : ''; }
    get invSugText() { return this.nx ? (this.nx.invSuggest === 'inv' ? 'Investigate' : 'Log Only') : ''; }
    get dispApprCls() { return 'cq-chip'; }
    get invApprCls() { return 'cq-chip'; }
    get dispApprPressed() { return this.dispAppr ? 'true' : 'false'; }
    get invApprPressed() { return this.invAppr ? 'true' : 'false'; }
    get needMatrix() { return (this.dispReq && this.dispAppr) || (this.invReq && this.invAppr); }
    get matrixList() {
        const needD = this.dispReq && this.dispAppr;
        const needI = this.invReq && this.invAppr;
        return ((this.nx && this.nx.matrices) || []).filter((m) => (!needD || m.disp) && (!needI || m.inv));
    }
    get matrixOk() { return this.matrixList.some((m) => m.id === this.matrixId); }
    get matrixOpts() {
        const list = this.matrixList.map((m) => ({ value: m.id, label: m.name, selected: m.id === this.matrixId }));
        return this.matrixOk ? list : [{ value: '', label: 'Choose', selected: true }, ...list];
    }
    get noMatrix() { return this.needMatrix && this.matrixList.length === 0; }
    get matrixName() { const m = ((this.nx && this.nx.matrices) || []).find((x) => x.id === this.matrixId); return m ? m.name : ''; }
    /** Board 24 (Lou, 29 Nov): the Decisions card's tag. Field Action Review is optional, so it is not counted. */
    get decTag() {
        const list = [!!this.disp && !(this.dispReq && this.dispUser === null), !!this.inv && !(this.invReq && !this.invUser)];
        if (this.rep) { list.push(!!this.capa && !(this.capaNeedsReason && !this.capaReason.trim())); }
        const ok = !this.stepBlocker(2);
        return { text: ok ? 'Complete' : 'Pending', cls: 'cq-pill soft ' + (ok ? 'pos' : 'warn'),
            count: list.filter(Boolean).length + ' of ' + list.length + ' decided' };
    }
    get linksCount() {
        const n = this.sugItems.length;
        if (!this.linkItems.length) { return 'None found'; }
        return n + ' suggested · ' + this.linkCount + ' ticked';
    }
    get nextSub() {
        if (!this.disp && !this.inv) { return this.done ? 'Decided' : 'Not decided'; }
        return [this.disp ? (this.dispReq ? 'Disposition' : 'No disposition') : '', this.inv ? (this.invReq ? 'Investigate' : 'Log Only') : '']
            .filter(Boolean).join(' · ');
    }
    // Required and Investigate open a popup for the due date, approval and an optional note; the other choice is one click
    handleDisp(event) { const id = event.currentTarget.dataset.id; if (id === 'req') { this.openDlg('disp'); } else { this.disp = id; } }
    handleInv(event) { const id = event.currentTarget.dataset.id; if (id === 'inv') { this.openDlg('inv'); } else { this.inv = id; } }
    handleDlgEdit(event) { this.openDlg(event.currentTarget.dataset.kind); }
    /** The chip shows as chosen while its popup is open; Cancel puts it back to what it was. */
    openDlg(kind) {
        this.dlg = { kind, prev: this[kind], due: this[kind + 'Due'], appr: this[kind + 'Appr'], note: this[kind + 'Note'] || '', matrixId: this.matrixId,
                     user: kind === 'disp' ? (this.dispUser || (this.dispUser === null ? undefined : userId)) : this.invUser, userName: kind === 'disp' ? this.dispUserName : this.invUserName, userWarn: undefined };
        this[kind] = kind === 'disp' ? 'req' : 'inv';
        this.dlgFocus = true;
    }
    handleDlgCancel() { if (this.dlg) { this[this.dlg.kind] = this.dlg.prev; this.dlg = null; } }
    handleDlgKey(event) { if (event.key === 'Escape') { this.handleDlgCancel(); } }
    handleDlgInput(event) { this.dlg = { ...this.dlg, [event.target.dataset.f]: event.target.value }; }
    handleDlgAppr() { this.dlg = { ...this.dlg, appr: !this.dlg.appr }; }
    handleDlgMatrix(event) { this.dlg = { ...this.dlg, matrixId: event.target.value || undefined }; }
    /** The dispositioner: people who can complete dispositions (CqTriageNext.dispositioners), like the investigator. */
    handleDlgDispositioner(event) {
        const id = event.target.value || undefined;
        const a = this.dispositioners.find((x) => x.id === id);
        this.dlg = { ...this.dlg, user: id, userName: a ? a.name : undefined };
    }
    get dispositionerOpts() { return this.personOpts(this.dispositioners, 'Choose a dispositioner'); }
    get noDispositioners() { return this.dispositioners.length === 0; }
    /** The investigator: analysts only (CqTriageNext.investigators). */
    handleDlgInvestigator(event) {
        const id = event.target.value || undefined;
        const a = this.analysts.find((x) => x.id === id);
        this.dlg = { ...this.dlg, user: id, userName: a ? a.name : undefined };
    }
    get investigatorOpts() { return this.personOpts(this.analysts, 'Choose an investigator'); }
    personOpts(people, prompt) {
        const cur = this.dlg ? this.dlg.user : undefined;
        const list = people.map((a) => ({ value: a.id, label: a.name + (a.me ? ' (you)' : ''), selected: a.id === cur }));
        return cur && list.some((o) => o.selected) ? list : [{ value: '', label: prompt, selected: true }, ...list];
    }
    get noAnalysts() { return this.analysts.length === 0; }
    handleDlgSave() {
        const d = this.dlg;
        if (!d || this.dlgCantSave) { return; }
        this[d.kind + 'Due'] = d.due; this[d.kind + 'Appr'] = d.appr; this[d.kind + 'Note'] = (d.note || '').trim();
        if (d.kind === 'disp') { const me = d.user === userId; this.dispUser = me ? undefined : d.user; this.dispUserName = me ? undefined : d.userName; }
        else { this.invUser = d.user; this.invUserName = d.userName; }
        if (d.appr) { this.matrixId = d.matrixId; }
        this.dlg = null;
        this.persist();
    }
    get dlgIsDisp() { return !!this.dlg && this.dlg.kind === 'disp'; }
    get dlgTitle() { return this.dlgIsDisp ? 'Disposition Required' : 'Investigate'; }
    get dlgDueLabel() { return this.dlgIsDisp ? 'Disposition Due' : 'Investigation Due'; }
    get dlgNoteLabel() { return this.dlgIsDisp ? 'Instructions' : 'What to Look Into'; }
    get dlgNoteHint() { return this.dlgIsDisp ? 'Optional. For whoever disposes the lots.' : 'Optional. For whoever investigates.'; }
    get dlgNotePh() { return this.dlgIsDisp ? 'For example: hold the lot in quarantine until engineering has looked at it' : 'For example: check whether the fixture change lines up with the first failures'; }
    get dlgApprPressed() { return this.dlg && this.dlg.appr ? 'true' : 'false'; }
    get dlgShowMatrix() { return !!this.dlg && this.dlg.appr; }
    /** Matrices that cover this popup's approval, and the other decision's approval when that is on too. */
    get dlgMatrixList() {
        const k = this.dlgIsDisp;
        const needD = k || (this.dispReq && this.dispAppr);
        const needI = !k || (this.invReq && this.invAppr);
        return ((this.nx && this.nx.matrices) || []).filter((m) => (!needD || m.disp) && (!needI || m.inv));
    }
    get dlgMatrixOk() { return !!this.dlg && this.dlgMatrixList.some((m) => m.id === this.dlg.matrixId); }
    get dlgMatrixOpts() {
        const list = this.dlgMatrixList.map((m) => ({ value: m.id, label: m.name, selected: !!this.dlg && m.id === this.dlg.matrixId }));
        return this.dlgMatrixOk ? list : [{ value: '', label: 'Choose', selected: true }, ...list];
    }
    get dlgNoMatrix() { return this.dlgShowMatrix && this.dlgMatrixList.length === 0; }
    get dlgCantSave() { return !this.dlg || !this.dlg.due || (this.dlg.appr && !this.dlgMatrixOk) || !this.dlg.user; }
    get invWho() { return !this.invUser ? '' : this.invUser === userId ? 'You' : this.invUserName || 'someone else'; }
    get dispWho() { return this.dispUser === null ? 'not chosen' : !this.dispUser || this.dispUser === userId ? 'you' : this.dispUserName || 'someone else'; }
    /** The state under each card's name, so a card never grows when something is chosen. */
    shortDate(v) {
        if (!v) { return ''; }
        const p = String(v).split('-');
        const m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][Number(p[1]) - 1];
        return m ? m + ' ' + Number(p[2]) : v;
    }
    get dispState() {
        if (!this.disp) { return 'Not set'; }
        return this.dispReq ? 'Required · due ' + this.shortDate(this.dispDue) + ' · Dispositioner: ' + (this.dispWho === 'you' ? 'You' : this.dispWho) + (this.dispAppr ? ' · needs approval' : '') : 'Not required';
    }
    get invState() {
        if (!this.inv) { return 'Not set'; }
        if (!this.invReq) { return 'Log only'; }
        const own = this.lk && this.lk.ownName ? this.lk.ownName + ' · ' : '';
        return own + 'due ' + this.shortDate(this.invDue) + ' · Investigator: ' + (this.invWho || 'not chosen') + (this.invAppr ? ' · needs approval' : '');
    }

    // ---- navigation: any step opens from the list, Back and Next always move; Complete Triage waits for every step
    names() { return STEPS; }
    /** What is missing on one triage step (0 Impact, 1 Risk, 2 Next Steps), or ''. */
    stepBlocker(c) {
        if (c === 0) {
            if (!this.imp) { return this.impError ? 'The lots could not be read' : 'Reading the lots'; }
            if (this.pendingLot) { return 'Lot ' + this.pendingLot.lot + (this.pendingLot.serialized ? ': pick its units' : ': enter how many units have the problem'); }
            if (this.unpickedLot) { return 'Lot ' + this.unpickedLot.lot + ': pick its units'; }
        }
        if (c === 1 && !this.rk) { return 'Working out the risk'; }
        if (c === 2) {
            if (!this.lk || !this.nx) { return 'Working out the next steps'; }
            if (!this.disp) { return 'Is a disposition needed?'; }
            if (this.dispReq && !this.dispDue) { return 'Set the disposition due date'; }
            if (this.dispReq && this.dispUser === null) { return 'Choose the dispositioner'; }
            if (!this.inv) { return 'Investigate or Log Only?'; }
            if (this.needsDiffReason && !this.diffReason.trim()) { return 'Say why you chose differently from CQ.AI'; }
            if (this.invReq && !this.invDue) { return 'Set the investigation due date'; }
            if (this.invReq && !this.invUser) { return 'Choose the investigator'; }
            if (this.needMatrix && !this.matrixOk) { return 'Choose an approval matrix'; }
            if (this.rep && !this.capa) { return 'Escalate to CAPA?'; }
            if (this.capaNeedsReason && !this.capaReason.trim()) { return 'Say why it is not escalated'; }
        }
        return '';
    }
    /** Shown only beside Complete Triage: steps not opened yet, then the first step with something missing. */
    get blocker() {
        if (!this.booted) { return 'Loading'; }
        if (this.step !== this.last) { return ''; }
        const unseen = this.names().filter((n, i) => !this.seen[i]);
        if (unseen.length) {
            const list = unseen.length === 1 ? unseen[0] : unseen.slice(0, -1).join(', ') + ' and ' + unseen[unseen.length - 1];
            return 'Open ' + list + ' first';
        }
        for (let c = 0; c < STEPS.length; c++) {
            const b = this.stepBlocker(c);
            if (b) { return c === this.cur ? b : STEPS[c] + ': ' + b; }
        }
        return '';
    }
    get cantNext() { return !!this.blocker || this.saving; }
    get cantBack() { return this.step === 0 || this.saving; }
    /** Only Impact names the next step (board 11, Lou 29 Nov: Next: Risk); Risk has the arrows only (Lou, 29 Nov). */
    get nextLabel() { return this.saving ? 'Saving…' : this.step === this.last ? 'Complete Triage' : this.step === 0 ? 'Next: Risk' : 'Next'; }
    /**
     * In the workspace, the first step past the glance is the start of triage: a Draft NC moves to Triage through
     * CQ's own Submit (the server leaves any other stage alone). Looking at the glance changes nothing.
     */
    async ensureStarted() {
        if (!this.inline || this.started || this.done) { return; }
        this.started = true;
        try {
            const s = await startTriage({ recordId: this.recordId });
            if (s && s.moved) { this.dispatchEvent(new CustomEvent('changed')); }
            if (s && s.warning) { this.error = s.warning; }
        } catch (e) { this.started = false; }
    }
    go(i) {
        if (i > 0) { this.ensureStarted(); }
        this.step = i;
        this.seen = { ...this.seen, [i]: true };
        this.maxStep = Math.max(this.maxStep, i);
        this.resumed = false;
        this.persist();
    }
    handleBack() { if (this.step > 0) { this.go(this.step - 1); } }
    handleStep(event) {
        const i = Number(event.detail);
        if (!this.done) { this.go(i); }
    }
    handleClose() {
        if (this.done && this.moved) { this.openNext(); return; }
        this.dispatchEvent(new CustomEvent('close'));
    }

    buildSummary() {
        return [
            { k: 'Lots', v: this.storedLots.length ? this.storedLots.map((l) => l.lot + ' (' + l.qty + ')').join(', ') : 'None' },
            { k: 'Containment', v: this.contained ? this.lotRows.reduce((a, r) => a.concat(r.cns.filter((c) => !a.some((x) => x.id === c.id))), []).map((c) => c.name + ' ' + c.titleText).join('; ') : 'None' },
            { k: 'Risk', v: this.risk + ' · score ' + this.score + ' (' + this.sevLabel + ' severity x ' + this.likLabel + ' likelihood)'
                + (this.escaped ? ' · High because of complaints on the lot' : '')
                + (this.riskChanged ? ' · changed from CQ.AI ' + this.suggestedRisk : ' · as CQ.AI suggested') },
            { k: 'Disposition', v: this.dispReq ? 'Required, due ' + this.dispDue + ', dispositioner ' + (this.dispWho === 'you' ? 'you' : this.dispWho) + (this.dispAppr ? ', needs approval' : '') : 'Not required' },
            { k: 'Investigation', v: !this.invReq ? 'Log only'
                : (this.lk && this.lk.ownName ? 'Continues with ' + this.lk.ownName : 'Needs its own investigation') + ', due ' + this.invDue + ', investigator ' + (this.invWho === 'You' ? 'you' : this.invWho) + (this.invAppr ? ', needs approval' : '') },
            ...(this.needMatrix ? [{ k: 'Approval Matrix', v: this.matrixName }] : []),
            ...(this.rep ? [{ k: 'Repeat of ' + this.rep.ncName, v: this.capa === ESCALATE ? 'Escalate to CAPA (CQ Initiate CAPA)'
                : (this.capa === LINK ? 'Linked to ' + this.rep.capaName : 'Not escalated') + ': ' + this.capaReason.trim() }] : []),
            { k: 'Links', v: this.invReq && this.linkCount ? this.chosenLinks.map((v) => v.name).join(', ') + ' (research only)' : 'None' }
        ];
    }

    /** Board 28 (Lou, 29 Nov): what triage will record, beside the signature in the Complete Triage pop-up. */
    get signRows() {
        const lots = this.storedLots.map((l) => l.lot + (l.serialized ? ' (' + (l.units || 0) + (l.units === 1 ? ' unit)' : ' units)') : ' (' + l.qty + ')'));
        const rows = [
            { k: 'Lots', v: lots.length ? lots.join(', ') + (this.cnCount ? ' · ' + this.cnCount + (this.cnCount === 1 ? ' containment' : ' containments') : '') : 'None' },
            { k: 'Risk', v: this.risk + ' · score ' + this.score },
            { k: 'Disposition', v: this.dispReq ? 'Required · due ' + this.shortDate(this.dispDue) + ' · Dispositioner: ' + (this.dispWho === 'you' ? 'You' : this.dispWho) : 'Not required' },
            { k: 'Investigation', v: this.invReq ? 'Investigate · due ' + this.shortDate(this.invDue) + ' · Investigator: ' + (this.invWho || 'not chosen') : 'Log only' }
        ];
        if (this.rep) {
            const c = this.capa === ESCALATE ? 'Escalate to CAPA' : this.capa === LINK ? 'Link to ' + this.rep.capaName : 'Not needed';
            rows.push({ k: 'CAPA', v: c + ' (repeat of ' + this.rep.ncName + ')' });
        }
        return rows.map((r) => ({ ...r, key: r.k }));
    }
    get signFor() { return (this.g.name || '') + (this.g.title ? ' · ' + this.g.title : ''); }
    handleSignCancel() { if (!this.saving) { this.sgn = false; } }
    handleSignKey(event) { if (event.key === 'Escape') { this.handleSignCancel(); } }
    /** The seat's submit: signs and completes in one request; a refusal shows in the seat and nothing is changed. */
    signSubmit = async (detail) => {
        const ok = await this.finishTriage({ comment: detail.comment, password: detail.password });
        if (ok) { this.sgn = false; }
    };

    async handleNext() {
        if (this.blocker || this.saving) { return; }
        this.resumed = false;
        if (this.step < this.last) { this.go(this.step + 1); return; }
        // CQ's policy asks for a signature (or could not be asked): sign in the pop-up; otherwise complete straight away
        if (this.signPol && (this.signPol.required || this.signPol.unknown)) { this.sgn = true; return; }
        await this.finishTriage(null);
    }

    /** Complete Triage, signed when sig is given. With a signature, a refusal is thrown back to the seat. */
    async finishTriage(sig) {
        if (this.saving) { return false; }
        this.saving = true;
        this.error = undefined;
        const rows = this.buildSummary();
        let riskWarning;
        let ok = false;
        let sigError;
        try {
            try { await saveRisk({ recordId: this.recordId, severity: this.sev, likelihood: this.lik }); }
            catch (e) { riskWarning = (e && e.body && e.body.message) || 'CQ did not accept Severity and Probability.'; }
            const call = sig ? (p) => completeTriageSigned({ ...p, comment: sig.comment, password: sig.password }) : completeTriage;
            const t = await call({ recordId: this.recordId, payload: JSON.stringify({
                risk: this.risk,
                notes: rows.map((r) => r.k + ': ' + r.v).join('\n'),
                severity: this.sev,
                containment: this.contained,
                containmentTitles: [],
                containmentDue: this.cnDue,
                disposition: this.dispReq,
                dispositionDue: this.dispDue,
                dispositionApproval: this.dispReq && this.dispAppr,
                dispositionNote: this.dispReq ? this.dispNote : null,
                dispositionerId: this.dispReq ? (this.dispUser || null) : null,
                investigate: this.invReq,
                investigationDue: this.invDue,
                investigationApproval: this.invReq && this.invAppr,
                investigationNote: this.invReq ? this.invNote : null,
                investigatorId: this.invReq ? (this.invUser || null) : null,
                matrixId: this.needMatrix ? this.matrixId : null,
                repeatOfId: this.rep ? this.rep.ncId : null,
                repeatCapaId: this.rep ? this.rep.capaId : null,
                repeatDecision: this.rep ? this.capa : null,
                repeatReason: this.capaNeedsReason ? this.capaReason.trim() : null,
                reason: this.needsDiffReason ? this.diffReason.trim() : null
            }) });
            if (t && t.created && t.created.length) { rows.push({ k: 'Created', v: t.created.join(', ') }); }
            if (t && t.moved) { rows.push({ k: 'Next', v: 'Moved to Disposition / Investigate' }); this.moved = true; }
            let linkWarning;
            const ids = this.invReq ? this.chosenLinks.map((v) => v.id) : [];
            if (ids.length) {
                try {
                    const names = await saveLinks({ recordId: this.recordId, investigationIds: ids });
                    if (names && names.length) { rows.push({ k: 'Linked', v: names.join(', ') }); }
                } catch (e) { linkWarning = (e && e.body && e.body.message) || 'CQ did not accept the investigation links.'; }
            }
            this.summary = rows.map((r) => ({ ...r, key: r.k }));
            this.warning = [t && t.warning, riskWarning, linkWarning].filter(Boolean).join(' ') || undefined;
            this.done = true;      // Complete Triage cleared the work in progress in its own save; no second save here
            ok = true;
            this.dispatchEvent(new CustomEvent('done'));
        } catch (e) {
            const msg = (e && e.body && e.body.message) || 'Could not save the triage.';
            if (sig) { sigError = msg; } else { this.error = msg; }
        }
        this.saving = false;
        if (sigError) { throw new Error(sigError); }
        return ok;
    }
}
