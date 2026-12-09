import { LightningElement, api } from 'lwc';
import { askPolicies } from 'c/cqEsign';
import load from '@salesforce/apex/CqDecisionTree.load';
import finish from '@salesforce/apex/CqDecisionTree.finish';

const SIGN_KEY = 'compliancequest__SQX_Complaint__c';
const ACTION = 'rundecisiontree';

/**
 * A complaint's decision tree step (Lou, 8 Dec 2026), shown in the complaint workspace in place of the Overview's table.
 * CQ's own questions and branching (CqDecisionTree), two to a row: a question shows once the answer before it leads there.
 * CQ.AI suggests each answer, by rule from the complaint. Finish saves it the CQ way and completes the step, signed when
 * CQ's policy asks for 'rundecisiontree'. Says back (to the Overview) and done (the step was completed) to the page.
 */
export default class CqDecisionTree extends LightningElement {
    @api stepId;
    t;
    error;
    loadError;
    answers = {};      // questionId -> { optionId, text, comment }
    comments = {};     // questionId -> true when the comment box is open
    busy = false;
    signOpen = false;
    signActions = [{ action: ACTION, label: 'Finish Decision Tree', doing: 'Finishing', signing: 'saving the decision tree' }];

    connectedCallback() { this.refresh(); }
    async refresh() {
        try {
            this.t = await load({ stepId: this.stepId });
            const a = {};
            (this.t.questions || []).forEach((q) => { if (q.answerId || q.answerText) { a[q.id] = { optionId: q.answerId, text: q.answerText, comment: q.comment }; } });
            this.answers = a;
            this.loadError = undefined;
            if (this.t.canRun) { askPolicies(this.t.complaintId, [ACTION], SIGN_KEY).catch(() => {}); }
        } catch (e) { this.loadError = this.msg(e, 'Could not read this decision tree.'); }
    }
    msg(e, f) { return (e && e.body && e.body.message) || (e && e.message) || f; }
    get ready() { return !!this.t; }
    get signKey() { return SIGN_KEY; }

    // the path through CQ's branching, from the first question, following the answers given so far
    get byId() { const m = {}; ((this.t && this.t.questions) || []).forEach((q) => { m[q.id] = q; }); return m; }
    nextOf(q, a) {
        if (!a) { return undefined; }
        if (q.isOptions) {
            const o = (q.options || []).find((x) => x.id === a.optionId);
            if (!o) { return undefined; }
            return o.nextId || (o.reportable ? null : q.nextId || null);
        }
        return (a.text || '').trim() ? q.nextId || null : undefined;
    }
    get path() {
        const out = []; const m = this.byId; const seen = new Set();
        let at = this.t ? this.t.firstId : null;
        while (at && m[at] && !seen.has(at)) {
            seen.add(at);
            const q = m[at]; out.push(q);
            const n = this.nextOf(q, this.answers[at]);
            if (n === undefined) { break; }
            at = n;
        }
        return out;
    }
    get complete() {
        const p = this.path;
        if (!p.length) { return false; }
        const last = p[p.length - 1];
        return this.nextOf(last, this.answers[last.id]) === null;
    }
    get chosen() {
        return this.path.map((q) => ({ q, a: this.answers[q.id], o: q.isOptions ? (q.options || []).find((x) => this.answers[q.id] && x.id === this.answers[q.id].optionId) : null }));
    }
    get reportable() { return this.chosen.some((c) => c.o && c.o.reportable); }
    get reportNames() { return [...new Set(this.chosen.filter((c) => c.o && c.o.reportable && c.o.reportName).map((c) => c.o.reportName))].join(', '); }
    get answeredCount() { return this.chosen.filter((c) => c.a && (c.o || (c.a.text || '').trim())).length; }
    get progressText() { return this.complete ? 'All ' + this.answeredCount + ' answered' : this.answeredCount + ' answered so far'; }
    get barStyle() { const n = this.path.length || 1; return 'width:' + Math.round(100 * (this.complete ? 1 : this.answeredCount / (n + 1))) + '%'; }
    get cards() {
        const p = this.path;
        return p.map((q, i) => {
            const a = this.answers[q.id] || {};
            const done = q.isOptions ? !!a.optionId : !!(a.text || '').trim();
            const current = !done && i === p.length - 1;
            return {
                id: q.id, num: q.num, text: q.text, guide: q.guide, isOptions: q.isOptions, textValue: a.text || '',
                cls: 'qcard' + (done ? ' done' : current ? ' now' : ''),
                tag: done ? '✓ Answered' : 'Your answer', tagCls: done ? 'tag ok' : 'tag now',
                options: (q.options || []).map((o) => ({
                    id: o.id, value: o.value, ai: o.value === q.suggest,
                    cls: 'opt' + (a.optionId === o.id ? ' on' : ''), pressed: String(a.optionId === o.id)
                })),
                hasSuggest: !!q.suggest, suggest: q.suggest, suggestWhy: q.suggestWhy,
                allowComment: q.allowComment, commentOpen: !!this.comments[q.id] || !!a.comment, comment: a.comment || ''
            };
        });
    }
    get hasSuggestions() { return this.t && this.t.canRun && (this.t.questions || []).some((q) => q.suggest); }
    get locked() { return this.busy || !this.t || !this.t.canRun; }

    handlePick(event) {
        if (this.locked) { return; }
        const qid = event.currentTarget.dataset.q; const oid = event.currentTarget.dataset.o;
        this.answers = { ...this.answers, [qid]: { ...(this.answers[qid] || {}), optionId: oid } };
        this.error = undefined;
    }
    handleText(event) {
        const qid = event.target.dataset.q;
        this.answers = { ...this.answers, [qid]: { ...(this.answers[qid] || {}), text: event.target.value } };
    }
    handleComment(event) {
        const qid = event.target.dataset.q;
        this.answers = { ...this.answers, [qid]: { ...(this.answers[qid] || {}), comment: event.target.value } };
    }
    handleOpenComment(event) { this.comments = { ...this.comments, [event.currentTarget.dataset.q]: true }; }
    /** Take every CQ.AI suggestion along the path, one after another, until a question has none. */
    handleAcceptAll() {
        if (this.locked) { return; }
        const m = this.byId; const a = { ...this.answers }; const seen = new Set();
        let at = this.t.firstId;
        while (at && m[at] && !seen.has(at)) {
            seen.add(at);
            const q = m[at];
            if (!a[at] || !a[at].optionId) {
                const o = q.suggest ? (q.options || []).find((x) => x.value === q.suggest) : null;
                if (!o) { break; }
                a[at] = { ...(a[at] || {}), optionId: o.id };
            }
            this.answers = a;
            const n = this.nextOf(q, a[at]);
            if (n === undefined || n === null) { break; }
            at = n;
        }
        this.answers = { ...a };
    }
    handleBack() { this.dispatchEvent(new CustomEvent('back')); }

    get payload() {
        return JSON.stringify(this.path.map((q) => {
            const a = this.answers[q.id] || {};
            return { questionId: q.id, optionId: a.optionId || null, text: a.text || null, comment: (a.comment || '').trim() || null };
        }));
    }
    get cantFinish() { return this.locked || !this.complete; }
    get finishLabel() { return this.busy ? 'Finishing…' : 'Finish Decision Tree'; }
    async handleFinish() {
        if (this.cantFinish) { return; }
        this.busy = true; this.error = undefined;
        let p = {};
        try { p = ((await askPolicies(this.t.complaintId, [ACTION], SIGN_KEY)) || {})[ACTION] || {}; } catch (e) { p = { unknown: true }; }
        if (p.required || p.unknown) { this.busy = false; this.signOpen = true; return; }
        try {
            this.t = await finish({ stepId: this.stepId, answers: this.payload, comment: null, password: null });
            this.dispatchEvent(new CustomEvent('done'));
        } catch (e) { this.error = this.msg(e, 'The decision tree was not saved.'); }
        this.busy = false;
    }
    /** The seat signs and saves in one request; a refusal is thrown back so the seat shows it. */
    signSubmit = async (detail) => {
        this.t = await finish({ stepId: this.stepId, answers: this.payload, comment: detail.comment, password: detail.password });
        this.signOpen = false;
        this.dispatchEvent(new CustomEvent('done'));
    };
    handleSignClose() { this.signOpen = false; }
    handleSignKey(event) { if (event.key === 'Escape') { this.signOpen = false; } }

    // header and the finished tree
    get statusPill() {
        if (!this.t) { return {}; }
        if (this.t.done) { return { text: 'Complete', cls: 'cq-pill soft pos' }; }
        return this.t.status === 'Open' ? { text: 'In Progress', cls: 'cq-pill soft warn' } : { text: this.t.status === 'Draft' ? 'Waiting' : this.t.status, cls: 'cq-pill soft neu' };
    }
    get metaLine() {
        if (!this.t) { return ''; }
        const due = this.t.due ? ' · due ' + new Date(this.t.due + 'T00:00:00').toLocaleDateString(undefined, { month: 'short', day: 'numeric' }) : '';
        return 'CQ step ' + (this.t.stepNo || '') + ' · ' + (this.t.assignee || 'Unassigned') + due;
    }
    get triageLine() { return this.t && this.t.triageCall ? 'Triage called it ' + this.t.triageCall + '.' : ''; }
    get resultText() { return this.reportable ? 'Reportable' : 'Not Reportable'; }
    get resultCls() { return 'cq-pill ' + (this.reportable ? 'soft crit' : 'soft pos'); }
    get resultLine() {
        return this.reportable ? 'CQ creates the report' + (this.reportNames ? ' ' + this.reportNames : '') + ' when you finish.'
            : 'No regulatory report is needed. Finishing completes the step and returns to the Overview.';
    }
    get doneText() { return this.t && this.t.reportable ? 'Reportable' : 'Not Reportable'; }
    get doneCls() { return 'cq-pill ' + (this.t && this.t.reportable ? 'soft crit' : 'soft pos'); }
    get doneLine() {
        if (!this.t) { return ''; }
        return 'Run by ' + (this.t.runBy || '—') + (this.t.runOn ? ' on ' + new Date(this.t.runOn + 'T00:00:00').toLocaleDateString() : '') + '.'
            + (this.t.reports && this.t.reports.length ? ' Reports: ' + this.t.reports.join(', ') + '.' : '');
    }
    get answeredRows() { return ((this.t && this.t.answered) || []).map((x, i) => ({ k: i, x })); }
}
