import { LightningElement, wire } from 'lwc';
import { NavigationMixin, CurrentPageReference } from 'lightning/navigation';
import load from '@salesforce/apex/CqTriageInbox.load';
import takeOwnership from '@salesforce/apex/CqTriageInbox.takeOwnership';
import reassignTo from '@salesforce/apex/CqTriageInbox.reassignTo';
import reassign from '@salesforce/apex/CqTriageInbox.reassign';
import getWork from '@salesforce/apex/CqMyWork.work';

const VIEWS = { waiting: 'Waiting for Triage', mine: 'My Records', assigned: 'Assigned to You', toclose: 'To Close', reported: 'Reported by You', find: 'All Quality Records' };
const KEYS = Object.keys(VIEWS);

/**
 * The Triage Inbox, list view style (decided with Lou 25 Nov 2026; mockup "Triage Inbox Mockup", board ListView).
 * A list view picker switches between Waiting for Triage (the NCs in your triage queues, oldest first) and My NCs (the
 * open NCs you own, by stage). Take Ownership takes one NC and you stay on the inbox; a line at the top says it is yours,
 * with Open, or who took it first. Reassign hands an NC you own to another queue member who can own NCs.
 * The view can be opened directly with the page state c__view = waiting, mine, assigned, toclose, reported or find (the
 * Quality Management home does). Without one it opens on the first view with something in it (Lou 29 Nov).
 * Assigned to You, To Close and Reported by You (mockup "NC Assignments Mockups", board 6) come from CqMyWork.
 * One fixed set of views for every process; a Process filter will join them when more processes go live (backlog).
 * All Quality Records (Lou, 28 Nov 2026; board "All Quality Records") is the Find view: any quality record, by type
 * (c-cq-record-finder). It replaces the Nonconformance tab in the Quality Management app.
 */
export default class CqTriageInbox extends NavigationMixin(LightningElement) {
    view;                  // waiting, mine, assigned, toclose, reported or find
    data;
    work;                  // CqMyWork.Work: assigned, toClose, reported
    loading = true;
    error;
    msg;                   // { tone, text, id }
    menuOpen = false;
    busyId;

    // reassign popup
    reassignRow;
    people = [];
    pickId;
    note = '';
    saving = false;
    modalError;
    peopleLoading = false;

    @wire(CurrentPageReference)
    setRef(ref) {
        const v = ref && ref.state ? ref.state.c__view : null;
        if (KEYS.includes(v)) { this.view = v; this.menuOpen = false; }
    }

    connectedCallback() { this.refresh(); }

    async refresh() {
        this.loading = !this.data;
        this.error = undefined;
        try {
            const [d, w] = await Promise.all([load(), getWork().catch(() => null)]);
            this.data = d;
            this.work = w || { assigned: [], toClose: [], reported: [] };
            if (!this.view) { this.view = this.firstView(); }
        } catch (e) {
            this.error = this.errText(e);
        } finally {
            this.loading = false;
        }
    }

    // ------------------------------------------------------------ the view picker

    /** The first view with something in it: the triage queue, assigned work, NCs to close, owned NCs, what they reported. */
    firstView() {
        const d = this.data || {}; const w = this.work || {};
        if (d.inQueue && (d.waiting || []).length) { return 'waiting'; }
        if ((w.assigned || []).length) { return 'assigned'; }
        if ((w.toClose || []).length) { return 'toclose'; }
        if ((d.mine || []).length) { return 'mine'; }
        if ((w.reported || []).length) { return 'reported'; }
        return d.inQueue ? 'waiting' : 'mine';
    }
    get viewName() { return VIEWS[this.view] || VIEWS.waiting; }
    get isWaiting() { return this.view === 'waiting'; }
    get isMine() { return this.view === 'mine'; }
    get isAssigned() { return this.view === 'assigned'; }
    get isToClose() { return this.view === 'toclose'; }
    get isReported() { return this.view === 'reported'; }
    get isFind() { return this.view === 'find'; }
    get menuExpanded() { return String(this.menuOpen); }
    get views() {
        const d = this.data || { waiting: [], mine: [] };
        const list = [];
        if (d.inQueue) { list.push({ key: 'waiting', label: VIEWS.waiting, n: d.waiting.length }); }
        const w = this.work || { assigned: [], toClose: [], reported: [] };
        list.push({ key: 'mine', label: VIEWS.mine, n: d.mine.length });
        list.push({ key: 'assigned', label: VIEWS.assigned, n: (w.assigned || []).length });
        list.push({ key: 'toclose', label: VIEWS.toclose, n: (w.toClose || []).length });
        list.push({ key: 'reported', label: VIEWS.reported, n: (w.reported || []).length });
        list[0].head = 'Your Work';
        list.push({ key: 'find', label: VIEWS.find, n: '', head: 'Find' });
        return list.map((v) => ({ ...v, selected: String(v.key === this.view), cls: 'cq-pick-row vrow' + (v.key === this.view ? ' on' : ''), tick: v.key === this.view ? '✓' : '' }));
    }
    get subLine() {
        const d = this.data;
        if (!d) { return ''; }
        if (this.isFind) { return 'Any quality record, by type, search, owner or date'; }
        if (this.isWaiting) {
            const n = d.waiting.length;
            return n + (n === 1 ? ' item' : ' items') + ' · Oldest first' + (d.queues.length ? ' · ' + d.queues.join(', ') : '');
        }
        const w = this.work || { assigned: [], toClose: [], reported: [] };
        const count = (n) => n + (n === 1 ? ' item' : ' items');
        if (this.isAssigned) { return count((w.assigned || []).length) + ' · Soonest due first'; }
        if (this.isToClose) { return count((w.toClose || []).length) + ' · Asked of you to close, oldest first'; }
        if (this.isReported) {
            const open = (w.reported || []).filter((r) => r.open).length;
            return 'NCs you reported · ' + open + ' open, ' + ((w.reported || []).length - open) + ' closed';
        }
        const n = d.mine.length;
        return n + (n === 1 ? ' item' : ' items') + ' · Grouped by stage';
    }
    handleMenu() { this.menuOpen = !this.menuOpen; }
    handleMenuClose() { this.menuOpen = false; }
    handleMenuKey(event) { if (event.key === 'Escape') { this.menuOpen = false; } }
    handleView(event) {
        this.view = event.currentTarget.dataset.key;
        this.menuOpen = false;
        this.msg = undefined;
    }

    // ------------------------------------------------------------ rows

    get waitingRows() {
        return ((this.data && this.data.waiting) || []).map((r) => ({
            ...r,
            url: '/' + r.id,
            part: r.part || '–',
            waitCls: r.old ? 'cq-marktext warn' : '',
            flagList: (r.flags || []).map((f, i) => ({ key: r.id + '-' + i, text: f })),
            busy: this.busyId === r.id,
            takeLabel: this.busyId === r.id ? 'Taking…' : 'Take Ownership',
            cantTake: !this.data.canOwn || !!this.busyId
        }));
    }
    get hasWaiting() { return this.waitingRows.length > 0; }
    get mineGroups() {
        const groups = [];
        let g;
        ((this.data && this.data.mine) || []).forEach((r) => {
            if (!g || g.label !== r.stageLabel) { g = { key: r.stage, label: r.stageLabel, rows: [] }; groups.push(g); }
            g.rows.push({
                ...r,
                url: '/' + r.id,
                part: r.part || '–',
                statusCls: r.statusWarn ? 'cq-marktext warn' : '',
                flagList: (r.flags || []).map((f, i) => ({ key: r.id + '-' + i, text: f })),
                btnCls: (r.primary === 'Continue Triage' ? 'cq-btn-primary' : 'cq-btn-outline') + ' cq-btn-sm next'
            });
        });
        return groups;
    }
    get hasMine() { return this.mineGroups.length > 0; }
    // Assigned to You, To Close, Reported by You (CqMyWork)
    dateText(d) { return d ? new Date(String(d).length === 10 ? d + 'T00:00:00' : d).toLocaleDateString(undefined, { month: 'short', day: 'numeric' }) : '–'; }
    get assignedRows() {
        return ((this.work && this.work.assigned) || []).map((i) => {
            const late = i.dueDays !== null && i.dueDays !== undefined && i.dueDays < 0;
            const due = i.due ? (late ? 'Overdue ' + -i.dueDays + (i.dueDays === -1 ? ' day' : ' days') : i.dueDays === 0 ? 'Due today' : 'Due ' + this.dateText(i.due)) : 'No due date';
            return { ...i, url: '/' + i.id, ncUrl: '/' + i.ncId, titleText: i.title || i.ncTitle || '', dueText: due, dueCls: late || i.dueDays === 0 ? 'cq-marktext warn' : '' };
        });
    }
    get hasAssigned() { return this.assignedRows.length > 0; }
    get toCloseRows() {
        return ((this.work && this.work.toClose) || []).map((t) => ({ ...t, url: '/' + t.id, part: t.part || '–', asked: this.dateText(t.askedOn) }));
    }
    get hasToClose() { return this.toCloseRows.length > 0; }
    get reportedRows() {
        return ((this.work && this.work.reported) || []).map((r) => ({
            ...r, url: '/' + r.id, part: r.part || '–', when: this.dateText(r.reported), owner: r.owner || '–',
            stageCls: 'cq-pill soft ' + (r.open ? 'neu' : 'pos')
        }));
    }
    get hasReported() { return this.reportedRows.length > 0; }
    get showNoQueue() { return this.data && !this.data.inQueue; }
    get showCantOwn() { return this.data && this.data.inQueue && !this.data.canOwn; }
    get msgCls() { return 'cq-msg msgline ' + (this.msg ? this.msg.tone : ''); }

    handleOpen(event) {
        event.preventDefault();
        this.openRecord(event.currentTarget.dataset.id, event.currentTarget.dataset.part);
    }
    /** part: in Disposition / Investigate, the side the NC page opens on (c__part, read by cqNcWorkspaces). */
    openRecord(id, part) {
        if (!id) { return; }
        const ref = { type: 'standard__recordPage', attributes: { recordId: id, actionName: 'view' } };
        if (part) { ref.state = { c__part: part }; }
        this[NavigationMixin.Navigate](ref);
    }
    handleMsgOpen() { if (this.msg) { this.openRecord(this.msg.id); } }
    handleMsgClose() { this.msg = undefined; }

    async handleTake(event) {
        const id = event.currentTarget.dataset.id;
        if (this.busyId) { return; }
        this.busyId = id;
        this.msg = undefined;
        try {
            const t = await takeOwnership({ ncId: id });
            this.msg = { tone: t.ok ? 'pos' : 'warn', text: t.message, id: t.ok ? t.id : null };
        } catch (e) {
            this.msg = { tone: 'crit', text: this.errText(e) };
        } finally {
            this.busyId = undefined;
        }
        await this.refresh();
    }

    // ------------------------------------------------------------ reassign

    get showReassign() { return !!this.reassignRow; }
    get reassignTitle() { return this.reassignRow ? 'Reassign ' + this.reassignRow.name : ''; }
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

    async handleReassign(event) {
        const id = event.currentTarget.dataset.id;
        const row = ((this.data && this.data.mine) || []).find((r) => r.id === id);
        if (!row) { return; }
        this.reassignRow = row; this.people = []; this.pickId = undefined; this.note = ''; this.modalError = undefined;
        this.peopleLoading = true;
        try {
            this.people = (await reassignTo({ ncId: id })) || [];
        } catch (e) {
            this.modalError = this.errText(e);
        } finally {
            this.peopleLoading = false;
        }
    }
    handlePick(event) { this.pickId = event.target.value; }
    handleNote(event) { this.note = event.target.value; }
    handleReassignClose() { if (!this.saving) { this.reassignRow = undefined; } }
    handleModalKey(event) { if (event.key === 'Escape') { this.handleReassignClose(); } }
    async handleReassignSave() {
        if (this.cantReassign) { return; }
        this.saving = true; this.modalError = undefined;
        const name = this.pickName, nc = this.reassignRow.name;
        try {
            const warning = await reassign({ ncId: this.reassignRow.id, userId: this.pickId, note: this.note });
            this.reassignRow = undefined;
            this.msg = warning ? { tone: 'warn', text: warning } : { tone: 'pos', text: nc + ' is reassigned to ' + name + '.' };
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
