import { LightningElement, wire } from 'lwc';
import { NavigationMixin, CurrentPageReference } from 'lightning/navigation';
import load from '@salesforce/apex/CqTriageInbox.load';
import takeOwnership from '@salesforce/apex/CqTriageInbox.takeOwnership';
import takeComplaint from '@salesforce/apex/CqTriageInbox.takeComplaint';
import reassignTo from '@salesforce/apex/CqTriageInbox.reassignTo';
import reassignMany from '@salesforce/apex/CqTriageInbox.reassignMany';
import pinView from '@salesforce/apex/CqTriageInbox.pinView';
import getWork from '@salesforce/apex/CqMyWork.work';
import loadDocs from '@salesforce/apex/CqDocInbox.load';
import loadFa from '@salesforce/apex/CqFaInbox.load';
import loadVerify from '@salesforce/apex/CqVerifyInbox.mine';
import { sortRows, nextSort, heads } from 'c/cqSort';

const VIEWS = { waiting: 'Waiting for Triage', verify: 'Waiting for Verification', mine: 'My Records', assigned: 'Assigned to You', toclose: 'To Close', reported: 'Reported by You',
    approval: 'Waiting for Your Approval', review: 'Waiting for Your Review', find: 'All Quality Records' };
const KEYS = Object.keys(VIEWS);
// the Process row (Lou, 6 Dec 2026): the views work for every process; the row filters them
const PROCESSES = [{ key: 'all', text: 'All' }, { key: 'nc', text: 'Nonconformance' }, { key: 'complaint', text: 'Complaints' }, { key: 'doc', text: 'Documents' }, { key: 'fa', text: 'Field Actions' }];
const PROCESS_NAME = { nc: 'Nonconformances', complaint: 'Complaints', doc: 'Documents', fa: 'Field Actions' };
const DOC_VIEW = { mine: 'docdrafts', approval: 'docapprove', review: 'docreview' };   // the c-cq-doc-list view for a view
const DOC_LIST = { mine: 'drafts', approval: 'approvals', review: 'reviews' };          // the CqDocInbox list for a view
const KINDS = [{ kind: 'Disposition', label: 'Dispositions' }, { kind: 'Containment', label: 'Containments' },
    { kind: 'Investigation', label: 'Investigations' }, { kind: 'Correction', label: 'Corrections' }];
const PART_OF = { Disposition: 'disposition', Investigation: 'investigation' };   // the side of the NC page it opens on
// a step button's short name where the full one does not fit the fixed-width button (Lou, 8 Dec 2026)
const SHORT_STEP = { 'Product History Review': 'PHR' };
/**
 * Every column of every Inbox table sorts (Lou, 7 Dec 2026), with c/cqSort: the row field each heading sorts by. Status sorts by
 * statusSort (days to the due date, so the most overdue first; a status with no due date last).
 */
const SORT_COLS = {
    waiting: ['name', 'title', 'part', 'type', 'waitDays', 'flagsText'],
    mine: ['name', 'title', 'part', 'type', 'statusSort', 'flagsText'],
    assigned: ['ncName', 'titleText', 'name', 'partText', 'statusSort', 'ownerText'],
    toclose: ['name', 'title', 'part', 'owner', 'askedOn'],
    reported: ['name', 'title', 'part', 'reported', 'stageLabel', 'owner'],
    fa: ['name', 'title', 'part', 'risk', 'step', 'due'],
    verify: ['complaintName', 'step', 'title', 'assignee', 'completedOn']
};

/**
 * The Triage Inbox, list view style (decided with Lou 25 Nov 2026; mockup "Triage Inbox Mockup", board ListView).
 * A list view picker switches between Waiting for Triage (the NCs in your triage queues, oldest first) and My NCs (the
 * open NCs you own, by stage). Take Ownership takes one NC and opens it (Lou, 8 Dec 2026); if someone took it first, a
 * line at the top says who. Reassign hands an NC you own to another queue member who can own NCs.
 * The view can be opened directly with the page state c__view = waiting, mine, assigned, toclose, reported or find (the
 * Quality Management home does). Without one it opens on the first view with something in it (Lou 29 Nov).
 * Assigned to You, To Close and Reported by You (mockup "NC Assignments Mockups", board 6) come from CqMyWork.
 * One fixed set of views for every process; a Process filter will join them when more processes go live (backlog).
 * All Quality Records (Lou, 28 Nov 2026; board "All Quality Records") is the Find view: any quality record, by type
 * (c-cq-record-finder). It replaces the Nonconformance tab in the Quality Management app.
 * Board 9 and 10 (Lou, 29 Nov): titles on one line, white group rows, step buttons that name the step; a pin beside the
 * view name makes that view the one the Inbox opens on (kept per user, CqTriageInbox.pinView); My Records has a tick on
 * each row and Reassign beside Refresh, for one NC or many (CqTriageInbox.reassignMany).
 * Process row (Lou, 6 Dec 2026: one Inbox for everything): All, Nonconformance, Complaints, Documents. The views are the same for
 * every process, so a person on My Records can switch to Complaints and see the same view with only complaints. Waiting for
 * Triage has NCs and complaints. Documents come from CqDocInbox and are drawn by c-cq-doc-list (My Records is the drafts,
 * Waiting for Your Approval and Waiting for Your Review the other two); complaints are the complaint rows CqTriageInbox.load
 * returns in mine, by CQ stage, and the complaints in your complaint queues' Triage join Waiting for Triage (Lou, 7 Dec
 * 2026: complaints work like NCs). Where a process has nothing for a view yet, the view says so. The page state c__process picks the process
 * (c__view picks the view); the pin keeps the view only, and is offered on the views CqTriageInbox.VIEWS knows.
 */
export default class CqTriageInbox extends NavigationMixin(LightningElement) {
    view;                  // waiting, mine, assigned, toclose, reported, approval, review or find
    process = 'all';       // all, nc, complaint or doc
    data;
    work;                  // CqMyWork.Work: assigned, toClose, reported
    fa;                    // CqFaInbox rows: the Field Action reviews waiting on you (Lou, 6 Dec 2026)
    verifies;              // CqVerifyInbox rows: the complaint steps waiting for your verification (Lou, 8 Dec 2026)
    docs;                  // CqDocInbox.Inbox: approvals, reviews, drafts (Lou, 6 Dec 2026: documents live in this Inbox)
    loading = true;
    error;
    msg;                   // { tone, text, id }
    menuOpen = false;
    busyId;
    ticked = {};           // My Records: id -> true
    taken = {};            // Waiting for Triage: id -> { at, row }, taken here and shown with Open until you leave the view
    sorts = {};            // table -> { key, dir }: the column each table is sorted by (none: the order it comes in)
    pinBusy = false;

    // reassign popup
    reassignRows;          // the ticked records being reassigned
    people = [];
    pickId;
    note = '';
    saving = false;
    modalError;
    peopleLoading = false;

    @wire(CurrentPageReference)
    setRef(ref) {
        const st = (ref && ref.state) || {};
        const p = st.c__process;
        if (PROCESSES.some((x) => x.key === p)) { this.process = p; }
        const v = st.c__view;
        if (KEYS.includes(v)) { this.view = v; this.menuOpen = false; }
        if (p && this.data && !KEYS.includes(v)) { this.view = this.firstView(); }
    }

    connectedCallback() { this.refresh(); }

    async refresh() {
        this.loading = !this.data;
        this.error = undefined;
        try {
            const [d, w, dc, fr, vf] = await Promise.all([load(), getWork().catch(() => null), loadDocs().catch(() => null), loadFa().catch(() => []),
                loadVerify().catch(() => [])]);
            this.verifies = vf || [];
            this.data = d;
            this.work = w || { assigned: [], toClose: [], reported: [] };
            this.fa = fr || [];
            this.docs = dc || { approvals: [], reviews: [], drafts: [] };
            if (!this.view) { this.view = this.firstView(); }
        } catch (e) {
            this.error = this.errText(e);
        } finally {
            this.loading = false;
        }
    }

    // ------------------------------------------------------------ the view picker

    /** The first view with something in it for the chosen process. */
    firstView() {
        const d = this.data || {}; const w = this.work || {}; const p = this.process;
        const nc = this.ncProcess;
        if (p === 'all' && d.pinned && (d.pinned !== 'waiting' || this.canWait)) { return d.pinned; }   // the view the person pinned
        if (this.waitingCount) { return 'waiting'; }
        if (this.complaintProcess && this.verifyCount) { return 'verify'; }
        if (nc && (w.assigned || []).length) { return 'assigned'; }
        if (nc && (w.toClose || []).length) { return 'toclose'; }
        if (this.mineCount) { return 'mine'; }
        if (nc && (w.reported || []).length) { return 'reported'; }
        if (this.docProcess && ((this.docs && this.docs.approvals) || []).length) { return 'approval'; }
        if (this.docProcess && ((this.docs && this.docs.reviews) || []).length) { return 'review'; }
        return this.canWait ? 'waiting' : 'mine';
    }
    get ncProcess() { return this.process === 'all' || this.process === 'nc'; }
    get complaintProcess() { return this.process === 'all' || this.process === 'complaint'; }
    /** Waiting for Triage: the NCs in your triage queues and the complaints in your complaint queues, as the process allows. */
    get ncWaitOn() { return this.ncProcess && !!this.data && this.data.inQueue; }
    get complaintWaitOn() { return this.complaintProcess && !!this.data && this.data.inComplaintQueue; }
    get canWait() { return this.ncWaitOn || this.complaintWaitOn; }
    get waitingList() {
        const d = this.data || {};
        const list = [...(this.ncWaitOn ? d.waiting || [] : []), ...(this.complaintWaitOn ? d.waitingComplaints || [] : [])]
            .filter((r) => !this.taken[r.id]);
        // the ones you took stay where they were, with Open, until you leave the view (Lou, 8 Dec 2026)
        Object.values(this.taken).sort((a, b) => a.at - b.at).forEach((t) => {
            if ((t.row.complaint ? this.complaintWaitOn : this.ncWaitOn)) { list.splice(Math.min(t.at, list.length), 0, t.row); }
        });
        return list;
    }
    get waitingCount() { return this.waitingList.length; }
    get docProcess() { return this.process === 'all' || this.process === 'doc'; }
    get ncMine() { return ((this.data && this.data.mine) || []).filter((r) => !r.complaint); }
    get complaintMine() { return ((this.data && this.data.mine) || []).filter((r) => r.complaint); }
    /** How many records My Records holds for the chosen process. */
    get mineCount() {
        const p = this.process;
        if (p === 'nc') { return this.ncMine.length; }
        if (p === 'complaint') { return this.complaintMine.length; }
        if (p === 'fa') { return (this.fa || []).length; }
        if (p === 'doc') { return ((this.docs && this.docs.drafts) || []).length; }
        return ((this.data && this.data.mine) || []).length;
    }
    get processes() { return PROCESSES.map((x) => ({ ...x, pressed: String(x.key === this.process) })); }
    handleProcess(event) {
        this.process = event.currentTarget.dataset.key;
        this.menuOpen = false; this.msg = undefined; this.ticked = {}; this.taken = {};
        if (!this.views.some((v) => v.key === this.view)) { this.view = this.firstView(); }
    }
    get faRows() {
        return this.sortBy('fa', (this.fa || []).map((r) => ({ ...r, url: '/' + r.id, title: r.title || '\u2013', part: r.part || '\u2013', risk: r.risk || '\u2013', step: r.step || '\u2013',
            dueText: r.due ? (r.overdue ? 'Overdue \u00b7 ' : 'Due ') + this.dateText(r.due) : 'No due date', dueCls: r.overdue ? 'cq-marktext warn' : '',
            btnCls: (r.overdue ? 'cq-btn-primary' : 'cq-btn-outline') + ' cq-btn-sm next' })));
    }
    get hasFaRows() { return this.faRows.length > 0; }
    get showMineFa() { return this.view === 'mine' && this.process === 'fa'; }
    get docView() { return DOC_VIEW[this.view]; }
    get docCount() { return ((this.docs && this.docs[DOC_LIST[this.view]]) || []).length; }
    handleDocRefresh() { this.refresh(); }
    get viewName() { return VIEWS[this.view] || VIEWS.waiting; }
    get isWaiting() { return this.view === 'waiting' && (this.ncProcess || this.complaintProcess); }
    get showMineNc() { return this.view === 'mine' && (this.ncProcess || this.process === 'complaint'); }
    get showMineDoc() { return this.view === 'mine' && this.process === 'doc'; }
    get showApprovalDocs() { return (this.view === 'approval' || this.view === 'review') && this.docProcess; }
    get showDocList() { return this.showMineDoc || this.showApprovalDocs; }
    get isMine() { return this.showMineNc; }
    get showReassignLink() { return this.isMine && this.process !== 'complaint'; }
    get isAssigned() { return this.view === 'assigned' && this.ncProcess; }
    get isToClose() { return this.view === 'toclose' && this.ncProcess; }
    get isReported() { return this.view === 'reported' && this.ncProcess; }
    get isFind() { return this.view === 'find'; }
    /** Waiting for Verification (Lou, 8 Dec 2026): a row per complete step on the complaints you own in Verification. */
    get isVerify() { return this.view === 'verify' && this.complaintProcess; }
    get verifyCount() { return (this.verifies || []).length; }
    get verifyRows() {
        return this.sortBy('verify', (this.verifies || []).map((r) => ({ ...r, url: '/' + r.complaintId, title: r.title || '\u2013',
            assignee: r.assignee || '\u2013', done: this.dateText(r.completedOn), stepLine: r.recordName || r.kind || '' })));
    }
    get hasVerify() { return this.verifyCount > 0; }
    /** A view this process has nothing for yet. */
    get showNone() {
        const v = this.view;
        if (v === 'waiting') { return !this.ncProcess && !this.complaintProcess; }
        if (['assigned', 'toclose', 'reported'].includes(v)) { return !this.ncProcess; }
        if (v === 'approval' || v === 'review') { return !this.docProcess; }
        if (v === 'verify') { return !this.complaintProcess; }
        return false;
    }
    get noneText() { return 'Nothing here for ' + (PROCESS_NAME[this.process] || 'this process') + ' yet.'; }
    get menuExpanded() { return String(this.menuOpen); }
    get views() {
        const d = this.data || { waiting: [], mine: [] };
        const w = this.work || { assigned: [], toClose: [], reported: [] };
        const nc = this.ncProcess; const doc = this.docProcess;
        const n = (x) => (x || []).length;
        const list = [];
        if (this.canWait) { list.push({ key: 'waiting', label: VIEWS.waiting, n: this.waitingCount }); }
        if (this.complaintProcess) { list.push({ key: 'verify', label: VIEWS.verify, n: this.verifyCount }); }
        list.push({ key: 'mine', label: VIEWS.mine, n: this.mineCount });
        // only the views the chosen process has (Lou, 6 Dec 2026: the Process row cuts the choices down)
        if (nc) {
            list.push({ key: 'assigned', label: VIEWS.assigned, n: n(w.assigned) });
            list.push({ key: 'toclose', label: VIEWS.toclose, n: n(w.toClose) });
            list.push({ key: 'reported', label: VIEWS.reported, n: n(w.reported) });
        }
        if (doc) {
            list.push({ key: 'approval', label: VIEWS.approval, n: n(this.docs && this.docs.approvals) });
            list.push({ key: 'review', label: VIEWS.review, n: n(this.docs && this.docs.reviews) });
        }
        list[0].head = 'Your Work';
        list.push({ key: 'find', label: VIEWS.find, n: '', head: 'Find' });
        const pinned = this.data && this.data.pinned;
        return list.map((v) => ({ ...v, pinned: v.key === pinned, selected: String(v.key === this.view), cls: 'cq-pick-row vrow' + (v.key === this.view ? ' on' : ''), tick: v.key === this.view ? '\u2713' : '' }));
    }
    // the pin: the Inbox opens on the pinned view, for this person only
    get canPin() { return this.view !== 'approval' && this.view !== 'review' && this.view !== 'verify'; }
    get isPinned() { return !!this.data && this.data.pinned === this.view; }
    get pinCls() { return 'pinbtn' + (this.isPinned ? ' on' : ''); }
    get pinPressed() { return String(this.isPinned); }
    get pinIcon() { return this.isPinned ? 'utility:pinned' : 'utility:pin'; }
    get pinTitle() { return this.isPinned ? 'Pinned: the Inbox opens on ' + this.viewName + '. Click to unpin.' : 'Pin ' + this.viewName + ': the Inbox opens on it'; }
    async handlePin() {
        if (this.pinBusy || !this.data) { return; }
        this.pinBusy = true;
        try {
            const v = await pinView({ view: this.isPinned ? '' : this.view });
            this.data = { ...this.data, pinned: v };
        } catch (e) {
            this.msg = { tone: 'crit', text: this.errText(e) };
        } finally {
            this.pinBusy = false;
        }
    }
    get subLine() {
        const d = this.data;
        if (!d) { return ''; }
        if (this.isFind) { return 'Any quality record, by type, search, owner or date'; }
        if (this.showNone) { return ''; }
        if (this.showMineFa) { const n = this.faRows.length; return n + (n === 1 ? ' review' : ' reviews') + ' \u00b7 Soonest due first'; }
        if (this.showDocList) { const n = this.docCount; return n + (n === 1 ? ' document' : ' documents'); }
        if (this.isVerify) { const n = this.verifyCount; return n + (n === 1 ? ' step' : ' steps') + ' on complaints you own in Verification \u00b7 Oldest done first'; }
        if (this.isWaiting) {
            const n = this.waitingCount;
            const qs = [...(this.ncWaitOn ? d.queues || [] : []), ...(this.complaintWaitOn ? d.complaintQueues || [] : [])];
            return n + (n === 1 ? ' item' : ' items') + ' · Oldest first' + (qs.length ? ' · ' + qs.join(', ') : '');
        }
        const w = this.work || { assigned: [], toClose: [], reported: [] };
        const count = (n) => n + (n === 1 ? ' item' : ' items');
        if (this.isAssigned) { return count((w.assigned || []).length) + ' · Grouped by kind, soonest due first'; }
        if (this.isToClose) { return count((w.toClose || []).length) + ' · Asked of you to close, oldest first'; }
        if (this.isReported) {
            const open = (w.reported || []).filter((r) => r.open).length;
            return 'NCs you reported · ' + open + ' open, ' + ((w.reported || []).length - open) + ' closed';
        }
        const n = this.mineCount;
        const t = this.tickedIds.length;
        return n + (n === 1 ? ' item' : ' items') + ' · Grouped by stage' + (t ? ' · ' + t + ' selected' : '');
    }
    handleMenu() { this.menuOpen = !this.menuOpen; }
    handleMenuClose() { this.menuOpen = false; }
    handleMenuKey(event) { if (event.key === 'Escape') { this.menuOpen = false; } }
    handleView(event) {
        this.view = event.currentTarget.dataset.key;
        this.menuOpen = false;
        this.msg = undefined;
        this.ticked = {};
        this.taken = {};
    }

    // ------------------------------------------------------------ rows

    /** A heading was clicked: sort that table by the column, or turn it round. A grouped table sorts inside each group. */
    handleSort(event) {
        const { table, key } = event.currentTarget.dataset;
        this.sorts = { ...this.sorts, [table]: nextSort(this.sorts[table], key) };
    }
    sortBy(table, rows) { return this.sorts[table] ? sortRows(rows, this.sorts[table]) : rows; }
    /** The headings' state for the template: sh.<table>.<field>.aria / .arrowCls / .title */
    get sh() {
        const o = {};
        Object.keys(SORT_COLS).forEach((t) => {
            o[t] = {};
            heads(SORT_COLS[t].map((k) => ({ key: k, label: 'this column' })), this.sorts[t]).forEach((c) => { o[t][c.key] = c; });
        });
        return o;
    }
    /** Status sorts by the days to its due date (most overdue first); a status with no due date goes last, in the order it came. */
    statusSort(days) { return days === null || days === undefined ? null : days; }

    get waitingRows() {
        return this.sortBy('waiting', this.waitingList.map((r) => ({
            ...r,
            flagsText: (r.flags || []).join(' '),
            kind: r.complaint ? 'complaint' : 'nc',
            url: '/' + r.id,
            part: r.part || '–',
            waitCls: r.old ? 'cq-marktext warn' : '',
            flagList: (r.flags || []).map((f, i) => ({ key: r.id + '-' + i, text: f })),
            busy: this.busyId === r.id,
            takeLabel: this.taken[r.id] ? 'Open' : this.busyId === r.id ? 'Taking…' : 'Take Ownership',
            cantTake: !this.taken[r.id] && ((!r.complaint && !this.data.canOwn) || !!this.busyId)
        })));
    }
    get hasWaiting() { return this.waitingRows.length > 0; }
    get mineGroups() {
        const groups = [];
        let g;
        const p = this.process;
        const rows = p === 'all' ? ((this.data && this.data.mine) || []) : p === 'complaint' ? this.complaintMine : this.ncMine;
        rows.forEach((r) => {
            // in All, a complaint's stage says it is a complaint's (Lou, 7 Dec 2026: complaints grouped by CQ stage, like NCs)
            const label = r.complaint && p === 'all' ? 'Complaints \u00b7 ' + r.stageLabel : r.stageLabel;
            if (!g || g.label !== label) { g = { key: (r.complaint ? 'c-' : '') + r.stage, label, rows: [] }; groups.push(g); }
            const ticked = !!this.ticked[r.id];
            g.rows.push({
                ...r,
                key: r.id + ':' + r.stage,
                flagsText: (r.flags || []).join(' '), statusSort: this.statusSort(r.dueDays),
                url: '/' + r.id,
                part: r.part || '–',
                statusCls: r.statusWarn ? 'cq-marktext warn' : '',
                flagList: (r.flags || []).map((f, i) => ({ key: r.id + '-' + i, text: f })),
                stepLabel: ((s) => SHORT_STEP[s] || s)((r.primary || 'Open').replace(/^Continue /, '')),
                btnCls: (r.primary === 'Continue Triage' ? 'cq-btn-primary' : 'cq-btn-outline') + ' cq-btn-sm next',
                ticked, rowCls: ticked ? 'ticked' : '', tickLabel: 'Tick ' + r.name, canTick: !r.complaint
            });
        });
        groups.forEach((x) => { x.rows = this.sortBy('mine', x.rows); });
        return groups;
    }
    get hasMine() { return this.mineGroups.length > 0; }
    // Assigned to You, To Close, Reported by You (CqMyWork)
    dateText(d) { return d ? new Date(String(d).length === 10 ? d + 'T00:00:00' : d).toLocaleDateString(undefined, { month: 'short', day: 'numeric' }) : '–'; }
    get assignedRows() {
        return ((this.work && this.work.assigned) || []).map((i) => {
            const late = i.dueDays !== null && i.dueDays !== undefined && i.dueDays < 0;
            const due = i.due ? (late ? 'Overdue ' + -i.dueDays + (i.dueDays === -1 ? ' day' : ' days') : i.dueDays === 0 ? 'Due today' : 'Due ' + this.dateText(i.due)) : 'No due date';
            const title = [i.title, i.ncTitle].filter((x) => x).join(' · ');
            return { ...i, url: '/' + i.id, ncUrl: '/' + i.ncId, titleText: title, dueText: due, statusSort: this.statusSort(i.due ? i.dueDays : null), dueCls: late || i.dueDays === 0 ? 'cq-marktext warn' : '',
                partText: i.part || '–', ownerText: i.ncOwner || '–', openPart: i.complaint ? null : PART_OF[i.kind] || null,
                btnCls: (late || i.dueDays === 0 ? 'cq-btn-primary' : 'cq-btn-outline') + ' cq-btn-sm next' };
        });
    }
    /** Assigned to You, grouped by kind (board 9): dispositions, containments, investigations, corrections; soonest due first in each. */
    get assignedGroups() {
        const by = {};
        this.assignedRows.forEach((i) => { (by[i.kind] = by[i.kind] || []).push(i); });
        return KINDS.filter((k) => by[k.kind]).map((k) => ({ key: k.kind, label: k.label, rows: this.sortBy('assigned', by[k.kind]) }))
            .concat(Object.keys(by).filter((k) => !KINDS.some((x) => x.kind === k)).map((k) => ({ key: k, label: k, rows: this.sortBy('assigned', by[k]) })));
    }
    get hasAssigned() { return this.assignedRows.length > 0; }
    get toCloseRows() {
        return this.sortBy('toclose', ((this.work && this.work.toClose) || []).map((t) => ({ ...t, url: '/' + t.id, part: t.part || '–', asked: this.dateText(t.askedOn) })));
    }
    get hasToClose() { return this.toCloseRows.length > 0; }
    get reportedRows() {
        return this.sortBy('reported', ((this.work && this.work.reported) || []).map((r) => ({
            ...r, url: '/' + r.id, part: r.part || '–', when: this.dateText(r.reported), owner: r.owner || '–',
            stageCls: 'cq-pill soft ' + (r.open ? 'neu' : 'pos')
        })));
    }
    get hasReported() { return this.reportedRows.length > 0; }
    /** Not in a queue for the process shown: NCs need a triage queue, complaints a complaint queue. */
    get showNoQueue() { return !!this.data && !this.canWait; }
    get noQueueText() {
        if (this.process === 'complaint') { return 'You are not in a complaint queue. Complaints are triaged by the members of a complaint queue.'; }
        if (this.process === 'nc') { return 'You are not in a triage queue. NCs are triaged by the members of a triage queue.'; }
        return 'You are not in a triage or complaint queue. Their members triage NCs and complaints.';
    }
    get showCantOwn() { return this.ncWaitOn && !this.data.canOwn; }
    get msgCls() { return 'cq-msg msgline ' + (this.msg ? this.msg.tone : ''); }

    handleOpen(event) {
        event.preventDefault();
        const d = event.currentTarget.dataset;
        // a complaint in Triage opens straight on its triage screen
        const c = ((this.data && this.data.mine) || []).find((r) => r.id === d.id && r.complaint && r.stage === 'Triage');
        this.openRecord(d.id, d.part, c ? 'triage' : null);
    }
    /**
     * part: in Disposition / Investigate, the side the NC page opens on (c__part, read by cqNcWorkspaces). step: 'triage' for a
     * complaint in Triage (c__step, read by cqComplaintWorkspace, which then starts its triage screen at once; Lou, 8 Dec 2026).
     */
    openRecord(id, part, step) {
        if (!id) { return; }
        const ref = { type: 'standard__recordPage', attributes: { recordId: id, actionName: 'view' } };
        const state = {};
        if (part) { state.c__part = part; }
        if (step) { state.c__step = step; }
        if (part || step) { ref.state = state; }
        this[NavigationMixin.Navigate](ref);
    }
    handleMsgOpen() { if (this.msg) { this.openRecord(this.msg.id); } }
    handleMsgClose() { this.msg = undefined; }

    /**
     * Take Ownership (Lou, 8 Dec 2026): takes the record and stays on the list, so several can be taken one after another.
     * The row's button turns to Open, which goes to the record (a complaint opens on its triage screen). Taken by someone
     * else: a line says who.
     */
    async handleTake(event) {
        const id = event.currentTarget.dataset.id;
        const kind = event.currentTarget.dataset.kind;
        const step = kind === 'complaint' ? 'triage' : null;
        if (this.taken[id]) { this.openRecord(id, null, step); return; }
        if (this.busyId) { return; }
        const at = this.waitingList.findIndex((r) => r.id === id);
        const row = this.waitingList[at];
        this.busyId = id;
        this.msg = undefined;
        let ok = false;
        try {
            const t = kind === 'complaint' ? await takeComplaint({ complaintId: id }) : await takeOwnership({ ncId: id });
            if (t.ok) { ok = true; this.taken = { ...this.taken, [id]: { at, row } }; }
            else { this.msg = { tone: 'warn', text: t.message, id: null }; }
        } catch (e) {
            this.msg = { tone: 'crit', text: this.errText(e) };
        } finally {
            if (this.busyId === id) { this.busyId = undefined; }
        }
        // counts and My Records catch up in the background; the taken rows stay on screen
        if (ok) { this.refresh(); } else { await this.refresh(); }
    }

    // ------------------------------------------------------------ reassign

    // ticks and Reassign (board 10): one popup for every ticked record
    get tickedIds() {
        const mine = (this.data && this.data.mine) || [];
        return [...new Set(mine.filter((r) => this.ticked[r.id]).map((r) => r.id))];
    }
    get allTicked() { const mine = ((this.data && this.data.mine) || []).filter((r) => !r.complaint); return mine.length > 0 && mine.every((r) => this.ticked[r.id]); }
    handleTick(event) { this.ticked = { ...this.ticked, [event.target.dataset.id]: event.target.checked }; }
    handleTickAll(event) {
        const on = event.target.checked;
        const t = {};
        if (on) { ((this.data && this.data.mine) || []).filter((r) => !r.complaint).forEach((r) => { t[r.id] = true; }); }
        this.ticked = t;
    }
    get cantReassignTicked() { return this.tickedIds.length === 0; }
    get reassignLinkLabel() { const n = this.tickedIds.length; return n ? 'Reassign (' + n + ')' : 'Reassign'; }

    get showReassign() { return !!this.reassignRows; }
    get reassignTitle() {
        const r = this.reassignRows || [];
        return r.length === 1 ? 'Reassign ' + r[0].name : 'Reassign ' + r.length + ' NCs';
    }
    get reassignSub() {
        const r = this.reassignRows || [];
        return r.length === 1 ? r[0].title : r.map((x) => x.name).join(', ');
    }
    get peopleRows() {
        return this.people.map((p) => ({
            ...p,
            checked: p.id === this.pickId,
            cls: 'person' + (p.id === this.pickId ? ' on' : ''),
            load: p.open + ' open'
        }));
    }
    get hasPeople() { return this.people.length > 0; }
    get pickName() { const p = this.people.find((x) => x.id === this.pickId); return p ? p.name : ''; }
    get noteLabel() { return this.pickName ? 'Note for ' + this.pickName.split(' ')[0] : 'Note'; }
    get reassignLabel() { return this.saving ? 'Reassigning…' : this.pickName ? 'Reassign to ' + this.pickName : 'Reassign'; }
    get cantReassign() { return !this.pickId || this.saving; }

    async handleReassignTicked() {
        const ids = this.tickedIds;
        if (!ids.length) { return; }
        const seen = new Set();
        this.reassignRows = ((this.data && this.data.mine) || []).filter((r) => ids.includes(r.id) && !seen.has(r.id) && seen.add(r.id));
        this.people = []; this.pickId = undefined; this.note = ''; this.modalError = undefined;
        this.peopleLoading = true;
        try {
            this.people = (await reassignTo({ ncId: ids[0] })) || [];
        } catch (e) {
            this.modalError = this.errText(e);
        } finally {
            this.peopleLoading = false;
        }
    }
    handlePick(event) { this.pickId = event.target.value; }
    handleNote(event) { this.note = event.target.value; }
    handleReassignClose() { if (!this.saving) { this.reassignRows = undefined; } }
    handleModalKey(event) { if (event.key === 'Escape') { this.handleReassignClose(); } }
    async handleReassignSave() {
        if (this.cantReassign) { return; }
        this.saving = true; this.modalError = undefined;
        try {
            const b = await reassignMany({ ncIds: this.reassignRows.map((r) => r.id), userId: this.pickId, note: this.note });
            this.reassignRows = undefined;
            this.ticked = {};
            this.msg = { tone: b.failed && b.failed.length ? 'warn' : 'pos', text: b.message };
            await this.refresh();
        } catch (e) {
            this.modalError = this.errText(e);
        } finally {
            this.saving = false;
        }
    }

    errText(e) {
        return (e && e.body && e.body.message) || (e && e.message) || 'Something went wrong.';
    }
}
