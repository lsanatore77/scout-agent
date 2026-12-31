import { LightningElement, api, wire } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { getObjectInfo, getPicklistValues } from 'lightning/uiObjectInfoApi';
import CHECKLIST from '@salesforce/schema/compliancequest__SQX_Audit_Checklist__c';
import RESULT from '@salesforce/schema/compliancequest__SQX_Audit_Checklist__c.compliancequest__Result__c';
import FINDING from '@salesforce/schema/compliancequest__SQX_Finding__c';
import FINDING_TYPE from '@salesforce/schema/compliancequest__SQX_Finding__c.compliancequest__Finding_Type__c';
import FINDING_SEVERITY from '@salesforce/schema/compliancequest__SQX_Finding__c.compliancequest__Severity__c';
import load from '@salesforce/apex/CqAuditConduct.load';
import answer from '@salesforce/apex/CqAuditConduct.answer';
import raiseFinding from '@salesforce/apex/CqAuditConduct.raiseFinding';
import addFinding from '@salesforce/apex/CqAuditConduct.addFinding';
import gradeFinding from '@salesforce/apex/CqAuditConduct.gradeFinding';
import saveMeeting from '@salesforce/apex/CqAuditConduct.saveMeeting';
import recordMeeting from '@salesforce/apex/CqAuditConduct.recordMeeting';
import submitAnswers from '@salesforce/apex/CqAuditConduct.submitAnswers';
import reopenAnswers from '@salesforce/apex/CqAuditConduct.reopenAnswers';
import discardFiles from '@salesforce/apex/CqAuditConduct.discardFiles';
import reload from '@salesforce/apex/CqAuditConduct.reload';
import settleFinding from '@salesforce/apex/CqAuditConduct.settleFinding';

// The same rule as the Audit Score: passing answers are green, failing red, partial amber; the rest do not count.
const TONE = {
    Pass: 'pos', Conforming: 'pos', Met: 'pos', Acceptable: 'pos', Green: 'pos', Go: 'pos',
    Fail: 'crit', 'Non-Conforming': 'crit', Unmet: 'crit', Unacceptable: 'crit', Red: 'crit', 'No Go': 'crit',
    Yellow: 'warn', 'Partially Acceptable': 'warn'
};
// Conduct's steps (Lou, 27 Dec 2026): the meetings are their own steps around the checklist and its findings
const STEPS = ['Opening Meeting', 'Checklist', 'Findings', 'Closing Meeting'];
const S_OPENING = 0, S_CHECKLIST = 1, S_FINDINGS = 2, S_CLOSING = 3;
const MINUTES = [15, 30, 45, 60, 90, 120];
const OUTCOMES = [
    { value: 'Accepted', label: 'Accepted', tone: 'warn' },
    { value: 'Resolved in Meeting', label: 'Resolved', tone: 'pos' },
    { value: 'Disputed', label: 'Disputed', tone: 'crit' }
];
const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const FILTERS = [
    { key: 'all', label: 'Your questions' },
    { key: 'open', label: 'To answer' },
    { key: 'fail', label: 'Failed' }
];

/**
 * In our workspace frame (c-cq-ws-shell): the header, the Review Steps on the left (Opening Meeting, Checklist, Findings,
 * Closing Meeting), Back and Next. The meetings are Salesforce Events on the audit (Lou: "Salesforce's own events").
 *
 * Audit Workspace, step Conduct (Lou, 27 Dec 2026): on an internal audit's record page in the Quality app. The checklist
 * by section, each question answered with one tap (the answers its Result Type allows), the Audit Score building as the
 * auditor goes, and a finding raised from a failed question, linked back to it. Each tap saves that one question.
 */
export default class CqAuditWorkspace extends NavigationMixin(LightningElement) {
    @api recordId;
    data;
    error;
    loadError;
    step;                // the open step; set to the first one not done when the audit first loads
    mdraft = {};         // the open meeting's form
    mdirty = false;
    newFindingOpen = false;
    saving = false;
    notice;
    busyId;
    filter = 'all';
    openFindingFor;      // the question whose New Finding form is open
    draft = {};          // that form's title, type, description
    resultOptions;       // Result Type -> answers that fit it
    findingTypes = [];

    connectedCallback() { this.refresh(); }

    async refresh() {
        try {
            this.take(await load({ auditId: this.recordId }));
            this.loadError = undefined;
            if (this.step === undefined) { this.step = this.firstOpenStep(); this.resetMeeting(); }
        } catch (e) { this.loadError = this.msg(e); }
    }
    /** Every save returns the audit as it now stands. */
    take(d) { this.data = d; }

    // ------------------------------------------------------------------ the frame: header, steps, Back and Next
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
            { key: 'score', label: 'Audit Score', value: s === null || s === undefined ? null : this.fmt(s),
                tone: s === null || s === undefined ? undefined : s >= 90 ? 'pos' : s >= 75 ? 'warn' : 'crit' }
        ];
    }
    get stepDone() {
        const d = this.data;
        return [!!(d.opening && d.opening.held), this.checklistDone, this.findingsDone, !!(d.closing && d.closing.held)];
    }
    /**
     * Failed or partly met questions on the audit with no finding yet (Lou, 27 Dec 2026: Findings is not done while one
     * is left). Each carries its number and whether the person may raise the finding (their own question).
     */
    get unfound() {
        const qs = (this.data && this.data.questions) || [];
        return qs.map((q, i) => ({ q, n: i + 1 }))
            .filter((x) => (x.q.outcome === 'fail' || x.q.outcome === 'partial') && !x.q.findingId)
            .map((x) => ({ id: x.q.id, n: x.n, question: x.q.question, result: x.q.result,
                canRaise: !!this.data.editable && !x.q.locked && x.q.mine,
                who: x.q.mine ? null : `Assigned to ${x.q.assigneeName}` }));
    }
    get findingsSecCls() { return 'cq-sec' + (this.hasUnfound ? '' : ' first'); }
    get hasUnfound() { return this.unfound.length > 0; }
    get unfoundCount() { return this.plural(this.unfound.length, 'question', 'questions'); }
    /**
     * Findings is done when the checklist is done, every failed question has a finding, and the auditor has looked at the
     * step (or a finding already exists).
     */
    get findingsDone() {
        return this.checklistDone && this.unfound.length === 0 && (this.seenFindings || this.data.findingRows.length > 0);
    }
    seenFindings = false;
    firstOpenStep() {
        if (!this.openingHeld) { return S_OPENING; }
        const done = this.stepDone;
        const i = done.findIndex((x) => !x);
        return i < 0 ? S_CLOSING : i;
    }
    get railSteps() {
        const d = this.data;
        const done = this.stepDone;
        const subs = [
            this.meetingSub(d.opening),
            this.allSubmitted ? 'Submitted ' + this.when(this.submittedOn, false)
                : this.mine.total ? `${this.mine.answered} of ${this.mine.total} Answered` : (d.total ? 'None Assigned to You' : 'No Questions Yet'),
            this.unfound.length ? `${this.unfound.length} Failed Without a Finding`
                : d.findingRows.length ? this.plural(d.findingRows.length, 'Finding', 'Findings') : 'No Findings',
            this.meetingSub(d.closing)
        ];
        return STEPS.map((label, i) => ({ label, sub: subs[i], done: done[i], active: i === this.step,
            alert: i === S_FINDINGS && this.unfound.length > 0,
            locked: i > S_OPENING && !this.openingHeld }));
    }
    meetingSub(m) {
        if (!m) { return 'Not Scheduled'; }
        return (m.held ? 'Held ' : 'Scheduled ') + this.when(m.startAt, !m.held);
    }
    get meetingHeld() { return !!(this.meeting && this.meeting.held); }

    // ------------------------------------------------------------------ the opening meeting: scope, agenda, who came, held
    /** The audit's scope as CQ holds it, read out at the start (blank lines left out). */
    get scopeRows() {
        const d = this.data;
        return [
            { key: 't', label: 'Audit', value: d.title },
            { key: 'l', label: 'Location', value: d.location },
            { key: 'd', label: 'Dates', value: this.dates },
            { key: 'c', label: 'Category', value: d.category },
            { key: 's', label: 'Standards', value: d.standards },
            { key: 'p', label: 'Department', value: d.department },
            { key: 'a', label: 'Auditee scope', value: d.auditeeScope },
            { key: 'x', label: 'Scope', value: d.scope, wide: true }
        ].filter((r) => r.value).map((r) => ({ ...r, cls: 'srow' + (r.wide ? ' wide' : '') }));
    }
    get recordLocked() { return !this.data.editable || !this.meeting || this.meetingHeld || this.saving; }
    get reopenLocked() { return !this.data.editable || this.saving; }
    get covered() { return (this.meeting && this.meeting.covered) || []; }
    get agendaRows() {
        const on = new Set(this.covered);
        const c = this.data.closing;
        return (this.data.agenda || []).map((a) => {
            const row = { ...a, checked: on.has(a.value) };
            // the last point names the closing meeting, so the auditor can say when it is
            if (a.value === 'Closing meeting time') {
                row.note = c ? `Closing meeting ${this.when(c.startAt, true)}` : 'Closing meeting not scheduled yet';
                row.noteCls = 'anote' + (c ? '' : ' warn');
            }
            return row;
        });
    }
    get agendaTag() {
        const total = (this.data.agenda || []).length;
        const n = this.covered.length;
        if (n >= total && total) { return { text: 'All Covered', cls: 'cq-pill soft pos' }; }
        return { text: `${n} of ${total} Covered`, cls: 'cq-pill soft ' + (n ? 'ready' : 'neu') };
    }
    get came() { return ((this.meeting && this.meeting.attended) || []).map((p) => p.id); }
    /** The invited people, then anyone else recorded as there. */
    get cameRows() {
        const on = new Set(this.came);
        const rows = (this.data.people || []).map((p) => ({ ...p, checked: on.has(p.id) }));
        const known = new Set(rows.map((r) => r.id));
        ((this.meeting && this.meeting.attended) || []).forEach((p) => {
            if (!known.has(p.id)) { rows.push({ ...p, role: 'Also came', checked: true }); }
        });
        return rows;
    }
    get cameCount() { const n = this.came.length; return n ? this.plural(n, 'person', 'people') + ' came' : 'Nobody recorded yet'; }
    get canAddPerson() { return !this.recordLocked; }
    toggleCovered(e) {
        const set = new Set(this.covered);
        if (e.target.checked) { set.add(e.target.dataset.value); } else { set.delete(e.target.dataset.value); }
        // keep the agenda's own order
        const list = (this.data.agenda || []).map((a) => a.value).filter((v) => set.has(v));
        this.record(list, this.came, null);
    }
    toggleCame(e) {
        const set = new Set(this.came);
        if (e.target.checked) { set.add(e.target.dataset.id); } else { set.delete(e.target.dataset.id); }
        this.record(this.covered, [...set], null);
    }
    addPerson(e) {
        const id = e.detail && e.detail.recordId;
        if (!id) { return; }
        const set = new Set(this.came); set.add(id);
        this.record(this.covered, [...set], null);
        e.target.clearSelection && e.target.clearSelection();
    }
    // ------------------------------------------------------------------ submitting the checklist
    get myQuestions() { return ((this.data && this.data.questions) || []).filter((q) => q.mine); }
    /** Assigned answers not yet submitted: answered, then submitted together. */
    get toSubmit() { return this.myQuestions.filter((q) => q.submittable); }
    /** Every one of the person's assigned questions is submitted (Lou, 27 Dec 2026: then the step is done and skipped). */
    get allSubmitted() {
        const mine = this.myQuestions;
        return mine.length > 0 && mine.some((q) => q.submitted) && mine.every((q) => q.submitted || !q.assigneeId);
    }
    get submittedOn() {
        return this.myQuestions.filter((q) => q.submittedOn).map((q) => q.submittedOn).sort().pop();
    }
    /** The Checklist step is done when the person's answers are submitted, or all answered when nothing needs submitting. */
    get checklistDone() { return this.allSubmitted || (this.allDone && this.toSubmit.length === 0); }
    get checklistInstr() {
        // one line says it; the section's Submitted pill carries the date (Lou, 27 Dec 2026: no green bar as well)
        return this.allSubmitted ? 'Your answers are submitted and final. Reopen the checklist to change one; a failed question can still raise a finding.'
            : 'Answer each question. A failed question can raise a finding, linked back to it.';
    }
    /** "Checklist complete" only while the answers are not yet submitted: once they are, the Submitted tag says it. */
    get showComplete() { return this.allDone && !this.allSubmitted; }
    get canSubmit() { return this.onChecklist && this.toSubmit.length > 0; }
    get canReopenChecklist() { return this.onChecklist && this.allSubmitted && this.data.editable; }
    get cantSubmit() { return this.saving || !this.data.editable || this.toSubmit.some((q) => q.outcome === 'open'); }
    // the submitted note on the step says it, so no second banner (Lou, 27 Dec 2026)
    async submitMine() { await this.checklistAction(submitAnswers, null); }
    async reopenMine() { await this.checklistAction(reopenAnswers, 'Checklist reopened. Change your answers, then submit again.'); }
    async checklistAction(fn, done) {
        this.saving = true; this.error = undefined; this.notice = undefined;
        try { this.take(await fn({ auditId: this.recordId })); if (done) { this.toast(done); } }
        catch (err) { this.error = this.msg(err); }
        this.saving = false;
    }

    get blocker() {
        if (this.canSubmit && this.data.editable) {
            const left = this.toSubmit.filter((q) => q.outcome === 'open').length;
            return left ? `${this.plural(left, 'question', 'questions')} still to answer before you submit.` : null;
        }
        const need = this.meetingBlocker;
        if (need) { return need; }
        // the later steps wait for the opening meeting (Lou, 27 Dec 2026)
        if (this.onOpening && !this.openingHeld && this.data.editable) { return 'Mark the opening meeting held to start the checklist.'; }
        return null;
    }
    /** What the open meeting still needs before it can be marked held. */
    get meetingBlocker() {
        if (!this.onMeeting || !this.data || this.meetingHeld || !this.data.editable) { return null; }
        if (!this.meeting) { return 'Schedule the meeting first.'; }
        if (this.onClosing && this.unsettledCount > 0) {
            return `${this.plural(this.unsettledCount, 'finding', 'findings')} still to settle with the auditee.`;
        }
        if (this.onClosing) {
            // CQ will not make the report while a section is open (Lou, 29 Dec 2026)
            const names = [...new Set(this.data.questions.filter((q) => q.submittable).map((q) => q.assigneeName))];
            if (names.length) { return `Answers still to be submitted by ${names.join(', ')}.`; }
        }
        if (this.onOpening) {
            const left = (this.data.agenda || []).length - this.covered.length;
            if (left > 0) { return `${this.plural(left, 'agenda point', 'agenda points')} still to cover.`; }
        }
        if (!this.came.length) { return 'Record who came.'; }
        return null;
    }
    get cantMarkHeld() { return !!this.meetingBlocker || this.saving || !this.data.editable; }
    /** The checklist, findings and closing meeting start once the opening meeting is held (Lou, 27 Dec 2026). */
    get openingHeld() { return !!(this.data && this.data.opening && this.data.opening.held); }
    markHeld() { this.record(this.covered, this.came, true, `${this.meetingKind} meeting held.`); }
    reopenMeeting() { this.record(this.covered, this.came, false, `${this.meetingKind} meeting reopened.`); }
    /**
     * Saves what happened at the meeting. A tick (held null) shows at once and saves quietly in the background, so the
     * page does not grey out or jump (Lou, 27 Dec 2026); Mark Held and Reopen wait for the save.
     */
    async record(covered, came, held, done) {
        const kind = this.meetingKind;
        const quiet = held === null || held === undefined;
        this.error = undefined;
        if (quiet) {
            const names = {};
            (this.data.people || []).forEach((p) => { names[p.id] = p.name; });
            ((this.meeting && this.meeting.attended) || []).forEach((p) => { names[p.id] = p.name; });
            const key = kind === 'Closing' ? 'closing' : 'opening';
            this.data = { ...this.data, [key]: { ...this.data[key], covered: [...covered],
                attended: came.map((id) => ({ id, name: names[id] || '…' })) } };
        } else {
            this.saving = true;
        }
        // quick ticks: only the newest save's answer is shown, so an older one cannot undo a later tick
        const seq = (this._recordSeq = (this._recordSeq || 0) + 1);
        try {
            const result = await recordMeeting({ auditId: this.recordId, kind, covered, attendedIds: came, held });
            if (seq === this._recordSeq) { this.take(result); }
            if (done) { this.toast(done); }
        } catch (err) {
            this.error = this.msg(err);
            try { this.take(await reload({ auditId: this.recordId })); } catch (e) { /* keep what is shown */ }
        }
        this.saving = false;
    }
    /** A success message as a Salesforce toast in the corner: it never moves the page. */
    toast(message) { this.dispatchEvent(new ShowToastEvent({ title: message, variant: 'success' })); }
    get progress() { return this.stepDone.filter((x) => x).length + ' of ' + STEPS.length + ' review steps done'; }
    get stepName() { return STEPS[this.step]; }
    get cantBack() { return this.step === 0; }
    get cantNext() { return this.step >= STEPS.length - 1 || (this.step === S_OPENING && !this.openingHeld); }
    handleStep(e) { this.go(Number(e.detail)); }
    handleBack() { if (this.step > 0) { this.go(this.step - 1); } }
    handleNext() { if (this.step < STEPS.length - 1) { this.go(this.step + 1); } }
    go(i) {
        if (i > S_OPENING && !this.openingHeld) { return; }
        if (this.step === S_FINDINGS || i === S_FINDINGS) { this.seenFindings = true; }
        this.step = i; this.notice = undefined; this.error = undefined;
        this.newFindingOpen = false; this.openFindingFor = undefined;
        this.resetMeeting();
    }
    handleShellOpen(e) { this.navTo(e.detail); }
    get onOpening() { return this.step === S_OPENING; }
    get onMeeting() { return this.step === S_OPENING || this.step === S_CLOSING; }
    get onClosing() { return this.step === S_CLOSING; }
    get onChecklist() { return this.step === S_CHECKLIST; }
    get onFindings() { return this.step === S_FINDINGS; }

    // ------------------------------------------------------------------ the opening and closing meetings
    get meetingKind() { return this.step === S_CLOSING ? 'Closing' : 'Opening'; }
    get meeting() { return this.data ? (this.step === S_CLOSING ? this.data.closing : this.data.opening) : null; }
    get meetingTitle() { return this.meetingKind + ' Meeting'; }
    get meetingInstr() {
        return this.step === S_CLOSING
            ? 'Present the findings and the score to the auditee before the report. Schedule it, record who came, then mark it held.'
            : 'Schedule the meeting, go through the scope and each agenda point with the auditee, record who came, then mark it held.';
    }
    get meetingSecCls() { return 'cq-sec' + (this.step === S_CLOSING ? '' : ' first'); }
    get meetingTag() {
        const m = this.meeting;
        if (!m) { return { text: 'Not Scheduled', cls: 'cq-pill soft neu' }; }
        return m.held ? { text: 'Held', cls: 'cq-pill soft pos' } : { text: 'Scheduled', cls: 'cq-pill soft ready' };
    }
    get notesLabel() { return 'Notes and minutes'; }
    get notesHint() { return 'Anything to add to the agenda, then what was agreed and anything the auditee raised'; }
    resetMeeting() {
        if (!this.data || !this.onMeeting) { this.mdraft = {}; this.mdirty = false; return; }
        const m = this.meeting;
        const mins = m && m.startAt && m.endAt ? Math.round((new Date(m.endAt) - new Date(m.startAt)) / 60000) : 30;
        this.mdraft = {
            start: m ? this.localInput(m.startAt) : this.defaultStart(),
            minutes: mins,
            location: (m && m.location) || '',
            notes: (m && m.notes) || '',
            invite: m ? [...m.attendeeIds] : (this.data.people || []).map((p) => p.id)
        };
        this.mdirty = false;
    }
    /** A new opening meeting defaults to 9:00 on the audit's first day; a closing one to 15:00 on its last. */
    defaultStart() {
        const d = this.data;
        const day = this.step === S_CLOSING ? d.endDate || d.startDate : d.startDate;
        if (!day) { return ''; }
        return `${day}T${this.step === S_CLOSING ? '15:00' : '09:00'}`;
    }
    get meetingLocked() { return !this.data.editable || this.saving || this.meetingHeld; }
    get minuteOptions() {
        return MINUTES.map((m) => ({ value: String(m), label: m < 60 ? `${m} minutes` : m === 60 ? '1 hour' : `${m / 60} hours`, selected: m === Number(this.mdraft.minutes) }));
    }
    get hasPeople() { return (this.data.people || []).length > 0; }
    get peopleRows() {
        const on = new Set(this.mdraft.invite || []);
        return (this.data.people || []).map((p) => ({ ...p, checked: on.has(p.id) }));
    }
    mStart(e) { this.mdraft = { ...this.mdraft, start: e.target.value }; this.mdirty = true; }
    mMinutes(e) { this.mdraft = { ...this.mdraft, minutes: Number(e.target.value) }; this.mdirty = true; }
    mLocation(e) { this.mdraft = { ...this.mdraft, location: e.target.value }; this.mdirty = true; }
    mNotes(e) { this.mdraft = { ...this.mdraft, notes: e.target.value }; this.mdirty = true; }
    mInvite(e) {
        const id = e.target.dataset.id;
        const set = new Set(this.mdraft.invite || []);
        if (e.target.checked) { set.add(id); } else { set.delete(id); }
        this.mdraft = { ...this.mdraft, invite: [...set] }; this.mdirty = true;
    }
    get saveMeetingLabel() { return this.saving ? 'Saving…' : this.meeting ? 'Save Meeting' : 'Schedule Meeting'; }
    get cantSaveMeeting() { return this.meetingLocked || !this.mdraft.start || (!!this.meeting && !this.mdirty); }
    async saveMeeting() {
        const kind = this.meetingKind;
        this.saving = true; this.error = undefined; this.notice = undefined;
        try {
            const startIso = new Date(this.mdraft.start).toISOString();
            this.take(await saveMeeting({ auditId: this.recordId, kind, startIso, minutes: Number(this.mdraft.minutes) || 30,
                location: this.mdraft.location, notes: this.mdraft.notes, attendeeIds: this.mdraft.invite || [] }));
            this.toast(`${kind} meeting saved. It is on the invitees' calendars.`);
            this.resetMeeting();
        } catch (err) { this.error = this.msg(err); }
        this.saving = false;
    }
    // ------------------------------------------------------------------ settling findings at the closing meeting
    get unsettledCount() { return ((this.data && this.data.findingRows) || []).filter((f) => !f.outcome).length; }
    get settleTag() {
        const total = this.data.findingRows.length;
        const left = this.unsettledCount;
        if (!total) { return { text: 'Nothing to settle', cls: 'cq-pill soft neu' }; }
        if (!left) { return { text: 'All Settled', cls: 'cq-pill soft pos' }; }
        return { text: `${total - left} of ${total} Settled`, cls: 'cq-pill soft ' + (total - left ? 'ready' : 'neu') };
    }
    get settleRows() {
        const locked = !this.data.editable || this.saving || !!(this.data.closing && this.data.closing.held);
        return this.findingViews.map((f) => ({
            ...f,
            locked,
            rowCls: 'sfinding' + (f.outcome ? ' settled' : ''),
            noteLabel: f.outcome === 'Disputed' ? 'Auditee\'s position' : 'Resolved',
            outcomes: OUTCOMES.map((o) => {
                const on = f.outcome === o.value;
                return { ...o, pressed: on ? 'true' : 'false', cls: 'ans' + (on ? ' on ' + o.tone : '') };
            })
        }));
    }
    settleFor; settleOutcome; settleNote = '';
    pickOutcome(e) {
        const id = e.currentTarget.dataset.id;
        const value = e.currentTarget.dataset.value;
        if (value === 'Accepted') { this.doSettle(id, value, null); return; }
        // Resolved and Disputed need a note: a pop-up asks for it
        const f = this.data.findingRows.find((x) => x.id === id);
        this.settleFor = id; this.settleOutcome = value; this.error = undefined;
        this.settleNote = f && f.outcome === value ? f.note || '' : '';
    }
    get settleResolves() { return this.settleOutcome === 'Resolved in Meeting'; }
    get settleTitle() { return this.settleResolves ? 'Resolved in the Meeting' : 'Disputed'; }
    get settleNoteLabel() { return this.settleResolves ? 'How it was resolved' : 'The auditee\'s position'; }
    get settleNoteHint() {
        return this.settleResolves ? 'What was fixed or shown during the meeting' : 'Why the auditee does not agree';
    }
    get settleFromText() {
        const f = this.data.findingRows.find((x) => x.id === this.settleFor);
        return f ? `${f.name}: ${f.title || ''}` : '';
    }
    settleNoteInput(e) { this.settleNote = e.target.value; }
    get cantSaveSettle() { return this.saving || !this.settleNote || !this.settleNote.trim(); }
    get saveSettleLabel() { return this.saving ? 'Saving…' : 'Save'; }
    closeSettle() { this.settleFor = undefined; this.settleOutcome = undefined; this.settleNote = ''; this.error = undefined; }
    handleSettleKey(e) { if (e.key === 'Escape' && !this.saving) { this.closeSettle(); } }
    async saveSettle() {
        const ok = await this.doSettle(this.settleFor, this.settleOutcome, this.settleNote);
        if (ok) { this.closeSettle(); }
    }
    async doSettle(id, outcome, note) {
        this.saving = true; this.error = undefined;
        try {
            this.take(await settleFinding({ findingId: id, outcome, note }));
            this.toast(outcome === 'Accepted' ? 'Finding accepted.' : outcome === 'Disputed' ? 'Finding marked disputed.' : 'Finding resolved and closed.');
            this.saving = false;
            return true;
        } catch (err) { this.error = this.msg(err); }
        this.saving = false;
        return false;
    }
    get presentCount() { return this.plural(this.data.findingRows.length, 'finding', 'findings'); }

    // ------------------------------------------------------------------ the Findings step
    get hasFindings() { return this.data && this.data.findingRows.length > 0; }
    get findingCount() { return this.plural(this.data.findingRows.length, 'finding', 'findings'); }
    get findingViews() {
        const tone = { Critical: 'crit', Major: 'crit', Minor: 'warn' };
        return this.data.findingRows.map((f) => ({
            ...f,
            titleText: f.title || f.name,
            fromText: f.questionNo ? `Question ${f.questionNo}` : 'Not from a question',
            typeText: f.findingType || 'Not graded',
            severityText: f.severity || '—',
            typeCls: 'cq-pill soft ' + (tone[f.findingType] || 'neu'),
            statusText: f.status || '—',
            lockedGrade: !this.data.editable || this.saving,
            types: this.typeList.map((o) => ({ ...o, selected: o.value === f.findingType }))
        }));
    }
    get canAddFinding() { return this.data.editable && !this.newFindingOpen; }
    openNewFinding() {
        this.newFindingOpen = true; this.openFindingFor = undefined;
        this.draft = { title: '', type: 'Minor', description: '', carry: [], newDocs: [] };
    }
    async saveNewFinding() {
        this.saving = true; this.error = undefined;
        try {
            this.take(await addFinding({ auditId: this.recordId, findingType: this.draft.type, title: this.draft.title, description: this.draft.description,
                documentIds: this.draftDocIds, severity: this.draft.severity || null, riskJustification: this.draft.risk || null }));
            this.toast('Finding added.');
            this.newFindingOpen = false; this.draft = {};
        } catch (err) { this.error = this.msg(err); }
        this.saving = false;
    }
    async regrade(e) {
        const id = e.target.dataset.id;
        const type = e.target.value;
        this.saving = true; this.error = undefined; this.notice = undefined;
        try {
            this.take(await gradeFinding({ findingId: id, findingType: type }));
            this.toast(`Finding graded ${type}.`);
        } catch (err) { this.error = this.msg(err); this.take({ ...this.data }); }
        this.saving = false;
    }

    // ------------------------------------------------------------------ the answers each Result Type allows
    @wire(getObjectInfo, { objectApiName: CHECKLIST }) checklistInfo;
    @wire(getPicklistValues, { recordTypeId: '$checklistRt', fieldApiName: RESULT })
    wiredResults({ data }) {
        if (!data) { return; }
        const byIndex = {};
        Object.keys(data.controllerValues || {}).forEach((k) => { byIndex[data.controllerValues[k]] = k; });
        const map = {};
        data.values.forEach((v) => {
            (v.validFor || []).forEach((i) => {
                const type = byIndex[i];
                if (!map[type]) { map[type] = []; }
                map[type].push({ value: v.value, label: v.label });
            });
        });
        map[''] = data.values.map((v) => ({ value: v.value, label: v.label }));
        this.resultOptions = map;
    }
    get checklistRt() { return this.checklistInfo && this.checklistInfo.data ? this.checklistInfo.data.defaultRecordTypeId : undefined; }

    @wire(getObjectInfo, { objectApiName: FINDING }) findingInfo;
    @wire(getPicklistValues, { recordTypeId: '$findingRt', fieldApiName: FINDING_TYPE })
    wiredTypes({ data }) { if (data) { this.findingTypes = data.values.map((v) => ({ value: v.value, label: v.label })); } }
    severityValues = [];
    @wire(getPicklistValues, { recordTypeId: '$findingRt', fieldApiName: FINDING_SEVERITY })
    wiredSeverity({ data }) { if (data) { this.severityValues = data.values.map((v) => ({ value: v.value, label: v.label })); } }
    /** Severity is optional (Lou, 27 Dec 2026): Not set first. */
    get severityOptions() {
        return [{ value: '', label: 'Not set' }, ...this.severityValues].map((o) => ({ ...o, selected: o.value === (this.draft.severity || '') }));
    }
    draftSeverity(e) { this.draft = { ...this.draft, severity: e.target.value }; }
    draftRisk(e) { this.draft = { ...this.draft, risk: e.target.value }; }
    get findingRt() { return this.findingInfo && this.findingInfo.data ? this.findingInfo.data.defaultRecordTypeId : undefined; }

    // ------------------------------------------------------------------ the header and score
    get ready() { return !!this.data; }
    get isInternal() { return this.data && this.data.auditType === 'Internal'; }
    get scoreText() { return this.data && this.data.score !== null && this.data.score !== undefined ? this.fmt(this.data.score) : '—'; }
    get scoreCls() {
        const s = this.data && this.data.score;
        if (s === null || s === undefined) { return 'score neu'; }
        return 'score ' + (s >= 90 ? 'pos' : s >= 75 ? 'warn' : 'crit');
    }
    get scoreTextCls() { return this.scoreCls.replace('score ', 'tone-'); }
    /**
     * The person's own questions (Lou, 27 Dec 2026: an auditor sees only the questions assigned to them, plus any with no
     * assignee). The progress, tallies, filters and the step's tick count these; the Audit Score is the whole audit's.
     */
    get mine() {
        const t = { total: 0, answered: 0, passed: 0, failed: 0, partial: 0, notCounted: 0 };
        ((this.data && this.data.questions) || []).filter((q) => q.mine).forEach((q) => {
            t.total++;
            if (q.outcome !== 'open') { t.answered++; }
            if (q.outcome === 'pass') { t.passed++; } else if (q.outcome === 'fail') { t.failed++; }
            else if (q.outcome === 'partial') { t.partial++; } else if (q.outcome === 'na') { t.notCounted++; }
        });
        return t;
    }
    /** "3 more questions are assigned to Lou Sanatore." */
    get othersLine() {
        const by = {};
        ((this.data && this.data.questions) || []).filter((q) => !q.mine).forEach((q) => { by[q.assigneeName] = (by[q.assigneeName] || 0) + 1; });
        const names = Object.keys(by);
        if (!names.length) { return null; }
        const n = names.reduce((a, k) => a + by[k], 0);
        const who = names.length === 1 ? names[0] : names.slice(0, -1).join(', ') + ' and ' + names[names.length - 1];
        return `${this.mine.total ? n + ' more' : n} ${n === 1 ? 'question is' : 'questions are'} assigned to ${who}.`;
    }
    get progressText() {
        const m = this.mine;
        return this.data ? `${m.answered} of ${m.total} answered` : '';
    }
    get progressStyle() {
        const m = this.mine;
        const pct = m.total ? Math.round((m.answered / m.total) * 100) : 0;
        return `width: ${pct}%`;
    }
    get tally() {
        const d = this.data;
        if (!d) { return []; }
        const m = this.mine;
        return [
            { key: 'p', text: `${m.passed} passed`, cls: 'tally pos' },
            { key: 'f', text: `${m.failed} failed`, cls: 'tally crit' },
            { key: 'h', text: `${m.partial} partial`, cls: 'tally warn' },
            { key: 'n', text: `${m.notCounted} not applicable`, cls: 'tally neu' },
            { key: 'x', text: `${d.findings} ${d.findings === 1 ? 'finding' : 'findings'}`, cls: 'tally neu' }
        ];
    }
    get dates() {
        const d = this.data;
        if (!d || !d.startDate) { return ''; }
        return d.endDate && d.endDate !== d.startDate ? `${this.day(d.startDate)} – ${this.day(d.endDate)}` : this.day(d.startDate);
    }
    get allDone() { const m = this.mine; return m.total > 0 && m.answered === m.total; }
    get noQuestions() { return this.data && this.mine.total === 0; }
    get noQuestionsText() {
        return this.data.total ? 'No questions on this audit are assigned to you.'
            : 'This audit has no checklist questions yet. They come from the audit\'s checklists when the audit starts in CQ.';
    }

    // ------------------------------------------------------------------ the checklist
    get filters() {
        const m = this.mine;
        const counts = { all: m.total, open: m.total - m.answered, fail: m.failed };
        return FILTERS.map((f) => ({ ...f, text: `${f.label} (${counts[f.key]})`, cls: 'cq-chip' + (f.key === this.filter ? ' on' : ''), pressed: f.key === this.filter ? 'true' : 'false' }));
    }
    pickFilter(e) { this.filter = e.currentTarget.dataset.key; }

    get sections() {
        if (!this.data) { return []; }
        const out = [];
        const index = {};
        let n = 0;
        this.data.questions.forEach((q) => {
            n++;
            if (!q.mine) { return; }
            if (this.filter === 'open' && q.outcome !== 'open') { return; }
            if (this.filter === 'fail' && q.outcome !== 'fail') { return; }
            const name = q.section || 'Questions';
            if (!(name in index)) { index[name] = out.length; out.push({ key: name, name, questions: [], submittedOn: q.submittedOn }); }
            out[index[name]].questions.push(this.view(q, n));
        });
        return out.map((x) => ({ ...x, submittedText: x.submittedOn ? 'Submitted ' + this.when(x.submittedOn, false) : null }));
    }
    get emptyFilter() { return this.mine.total > 0 && this.sections.length === 0; }

    view(q, n) {
        const opts = (this.resultOptions && (this.resultOptions[q.resultType] || this.resultOptions[''])) || [];
        const editable = this.data.editable && !q.locked && !q.submitted;
        const answers = opts.map((o) => {
            const on = o.value === q.result;
            const tone = TONE[o.value] || 'neu';
            return { ...o, key: q.id + o.value, on, pressed: on ? 'true' : 'false', cls: 'ans ' + tone + (on ? ' on' : '') };
        });
        return {
            ...q, n, answers, editable,
            disabled: !editable || this.busyId === q.id,
            rowCls: 'q ' + q.outcome,
            hasGuidance: !!q.guidance,
            canRaise: this.data.editable && !q.locked && q.mine && !q.findingId && (q.outcome === 'fail' || q.outcome === 'partial'),
            hasFinding: !!q.findingId,
            findingText: q.findingId ? `${q.findingName}${q.findingType ? ' · ' + q.findingType : ''}` : '',
            canClear: editable && !!q.result,
            // evidence can still be added after the answers are submitted: it does not change an answer
            canAttach: this.data.editable && q.mine,
            showButtons: !q.submitted,
            answerText: q.result || 'Not answered',
            answerCls: 'cq-pill ' + (TONE[q.result] || 'neu')
        };
    }

    async pickAnswer(e) {
        const qid = e.currentTarget.dataset.q;
        const value = e.currentTarget.dataset.value;
        const q = this.data.questions.find((x) => x.id === qid);
        await this.save(qid, q && q.result === value ? null : value);   // tapping the chosen answer again clears it
    }
    async clearAnswer(e) { await this.save(e.currentTarget.dataset.q, null); }

    async save(qid, value) {
        this.busyId = qid; this.notice = undefined; this.error = undefined;
        try { this.take(await answer({ questionId: qid, result: value })); }
        catch (err) { this.error = this.msg(err); }
        this.busyId = undefined;
    }

    // ------------------------------------------------------------------ a finding from a question
    openFinding(e) {
        const qid = e.currentTarget.dataset.q;
        const q = this.data.questions.find((x) => x.id === qid);
        const text = (q && q.question) || '';
        this.openFindingFor = qid;
        this.draft = { title: text.length > 120 ? text.slice(0, 117) + '...' : text, type: 'Minor', description: '',
            carry: ((q && q.files) || []).map((f) => f.id), newDocs: [] };
    }
    cancelFinding() {
        // files uploaded in the pop-up went on the audit; cancelling takes them away again
        const added = ((this.draft && this.draft.newDocs) || []).map((f) => f.id);
        if (added.length) { discardFiles({ documentIds: added }).catch(() => {}); }
        this.openFindingFor = undefined; this.newFindingOpen = false; this.draft = {}; this.error = undefined;
    }
    /** The question's own files, ticked to carry over to the finding. */
    get carryRows() {
        if (!this.openFindingFor || !this.data) { return []; }
        const q = this.data.questions.find((x) => x.id === this.openFindingFor);
        const on = new Set(this.draft.carry || []);
        return ((q && q.files) || []).map((f) => ({ ...f, checked: on.has(f.id) }));
    }
    get draftNewDocs() { return (this.draft && this.draft.newDocs) || []; }
    toggleCarry(e) {
        const set = new Set(this.draft.carry || []);
        if (e.target.checked) { set.add(e.target.dataset.doc); } else { set.delete(e.target.dataset.doc); }
        this.draft = { ...this.draft, carry: [...set] };
    }
    findingUploaded(e) {
        const files = (e.detail && e.detail.files) || [];
        this.draft = { ...this.draft, newDocs: [...this.draftNewDocs, ...files.map((f) => ({ id: f.documentId, name: f.name }))] };
    }
    get draftDocIds() { return [...(this.draft.carry || []), ...this.draftNewDocs.map((f) => f.id)]; }

    // ------------------------------------------------------------------ + Attach on a question
    attachFor;
    openAttach(e) { this.attachFor = e.currentTarget.dataset.q; this.error = undefined; }
    closeAttach() { this.attachFor = undefined; }
    handleAttachKey(e) { if (e.key === 'Escape') { this.closeAttach(); } }
    get attachQuestion() { return this.attachFor && this.data ? this.data.questions.find((x) => x.id === this.attachFor) : null; }
    get attachFiles() { return (this.attachQuestion && this.attachQuestion.files) || []; }
    get hasAttachFiles() { return this.attachFiles.length > 0; }
    get attachFromText() {
        const i = this.data.questions.findIndex((x) => x.id === this.attachFor);
        return i < 0 ? '' : `Question ${i + 1}: ${this.data.questions[i].question}`;
    }
    async attachDone() {
        try { this.take(await reload({ auditId: this.recordId })); }
        catch (err) { this.error = this.msg(err); }
    }
    openFile(e) {
        this[NavigationMixin.Navigate]({ type: 'standard__namedPage', attributes: { pageName: 'filePreview' },
            state: { selectedRecordId: e.currentTarget.dataset.doc } });
    }

    // ------------------------------------------------------------------ the finding pop-up
    /** An error from the pop-up shows in the pop-up, not under the step as well. */
    get shellError() { return this.findingModalOpen || this.attachFor || this.settleFor ? undefined : this.error; }
    get findingModalOpen() { return !!this.openFindingFor || this.newFindingOpen; }
    get findingModalTitle() { return this.openFindingFor ? 'Raise a Finding' : 'Add a Finding'; }
    get findingFromText() {
        if (!this.openFindingFor) { return 'Not from a question: something the auditor saw that no question asks about.'; }
        const i = this.data.questions.findIndex((x) => x.id === this.openFindingFor);
        return i < 0 ? '' : `From question ${i + 1}: ${this.data.questions[i].question}`;
    }
    get cantSaveFinding() { return this.saving || !this.draft.title || !this.draft.title.trim() || !this.draft.type; }
    get saveFindingLabel() { return this.saving ? 'Saving…' : 'Save Finding'; }
    saveFindingModal() { return this.openFindingFor ? this.saveFinding() : this.saveNewFinding(); }
    handleModalKey(e) { if (e.key === 'Escape' && !this.saving) { this.cancelFinding(); } }
    renderedCallback() {
        // the title field takes the cursor when the pop-up opens
        if (this.findingModalOpen && !this._focused) {
            const el = this.template.querySelector('.ftitlein');
            if (el) { el.focus(); this._focused = true; }
        } else if (!this.findingModalOpen) { this._focused = false; }
    }
    draftTitle(e) { this.draft = { ...this.draft, title: e.target.value }; }
    draftType(e) { this.draft = { ...this.draft, type: e.target.value }; }
    draftDescription(e) { this.draft = { ...this.draft, description: e.target.value }; }
    get typeList() { return this.findingTypes.length ? this.findingTypes : ['Critical', 'Major', 'Minor', 'OFI'].map((v) => ({ value: v, label: v })); }
    get typeOptions() { return this.typeList.map((o) => ({ ...o, selected: o.value === this.draft.type })); }
    async saveFinding() {
        const qid = this.openFindingFor;
        this.busyId = qid; this.saving = true; this.error = undefined;
        try {
            this.data = await raiseFinding({ questionId: qid, findingType: this.draft.type, title: this.draft.title, description: this.draft.description,
                documentIds: this.draftDocIds, severity: this.draft.severity || null, riskJustification: this.draft.risk || null });
            const q = this.data.questions.find((x) => x.id === qid);
            this.toast(q && q.findingName ? `Finding ${q.findingName} raised from this question.` : 'Finding raised.');
            this.openFindingFor = undefined; this.draft = {};
        } catch (err) { this.error = this.msg(err); }
        this.busyId = undefined; this.saving = false;
    }

    openRecord(e) { this.navTo(e.currentTarget.dataset.id); }
    navTo(id) {
        if (id) { this[NavigationMixin.Navigate]({ type: 'standard__recordPage', attributes: { recordId: id, actionName: 'view' } }); }
    }

    // ------------------------------------------------------------------ helpers
    plural(n, one, many) { return `${n} ${n === 1 ? one : many}`; }
    /** A date-time for the step list: "28 Dec, 9:00 AM" (time only when it is still to come). */
    when(iso, withTime) {
        if (!iso) { return ''; }
        const d = new Date(iso);
        const day = `${d.getDate()} ${MONTHS[d.getMonth()]}`;
        return withTime ? `${day}, ${d.toLocaleTimeString(undefined, { hour: 'numeric', minute: '2-digit' })}` : day;
    }
    /** An ISO date-time as a datetime-local input value, in the person's own time. */
    localInput(iso) {
        if (!iso) { return ''; }
        const d = new Date(iso);
        const p = (n) => String(n).padStart(2, '0');
        return `${d.getFullYear()}-${p(d.getMonth() + 1)}-${p(d.getDate())}T${p(d.getHours())}:${p(d.getMinutes())}`;
    }
    fmt(n) { return Number.isInteger(n) ? String(n) : Number(n).toFixed(1); }
    day(d) {
        const p = String(d).split('-');
        const m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][Number(p[1]) - 1];
        return `${Number(p[2])} ${m} ${p[0]}`;
    }
    msg(e) { return (e && e.body && e.body.message) || (e && e.message) || 'Something went wrong.'; }
}
