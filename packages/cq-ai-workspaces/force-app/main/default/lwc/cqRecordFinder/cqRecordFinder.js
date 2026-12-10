import { LightningElement } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import find from '@salesforce/apex/CqRecordFinder.find';

// which shared columns each type has (Part, Lot)
const HAS = {
    nc: { part: true, lot: true }, complaint: { part: true, lot: true }, capa: { part: true },
    audit: {}, document: { part: true }, training: {}
};
const OPENED = [{ value: '', label: 'Any time' }, { value: '30', label: 'Last 30 days' }, { value: '90', label: 'Last 90 days' }, { value: '365', label: 'Last 365 days' }];
const OWNERS = [{ value: '', label: 'Anyone' }, { value: 'me', label: 'Me' }];
const KEY = 'cqRecordFinder.kind';

/**
 * All Quality Records (Lou, 28 Nov 2026; board "All Quality Records"): the Inbox's Find view.
 * A visible type picker (All, Nonconformances, Complaints, CAPAs, Audits, Documents, Training) with a count on each, one
 * search across number, title, part and lot, and Owner and Opened filters. All shows the shared columns; picking a type
 * shows its own columns and adds its Stage filter. The search stays when the type changes. A row opens the record: an NC
 * opens in its workspace (the NC page), the other types their CQ page until their workspaces are built.
 * The picker remembers the last type in this browser.
 */
export default class CqRecordFinder extends NavigationMixin(LightningElement) {
    kind = 'all';
    term = '';
    owner = '';
    days = '';
    stage = '';
    res;
    loading = true;
    error;
    timer;
    seq = 0;

    connectedCallback() {
        try { const k = window.localStorage.getItem(KEY); if (k) { this.kind = k; } } catch (e) { /* no storage: start on All */ }
        this.load();
    }

    async load() {
        const seq = ++this.seq;
        this.error = undefined;
        try {
            const r = await find({ kind: this.kind, term: this.term, owner: this.owner || null,
                days: this.days ? Number(this.days) : null, stage: this.stage || null });
            if (seq !== this.seq) { return; }
            this.res = r;
        } catch (e) {
            if (seq === this.seq) { this.error = (e && e.body && e.body.message) || 'Could not search the records.'; }
        } finally {
            if (seq === this.seq) { this.loading = false; }
        }
    }

    // ---- the picker
    get kinds() {
        const list = (this.res && this.res.kinds) || [];
        return list.map((k) => ({ ...k, pressed: String(k.value === this.kind), text: k.label, n: k.count }));
    }
    handleKind(event) {
        const k = event.currentTarget.dataset.kind;
        if (k === this.kind) { return; }
        this.kind = k;
        this.stage = '';
        try { window.localStorage.setItem(KEY, k); } catch (e) { /* fine */ }
        this.load();
    }
    get isAll() { return this.kind === 'all'; }
    get has() { return this.isAll ? { part: true, lot: true } : (HAS[this.kind] || {}); }
    get showPart() { return !!this.has.part; }
    get showLot() { return !!this.has.lot; }
    get showType() { return this.isAll; }
    get showOpened() { return !this.isAll; }
    get colCount() { return 4 + (this.showType ? 1 : 0) + (this.showPart ? 1 : 0) + (this.showLot ? 1 : 0) + (this.showOpened ? 1 : 0); }

    // ---- filters
    get ownerOpts() { return OWNERS.map((o) => ({ ...o, selected: o.value === this.owner })); }
    get openedOpts() { return OPENED.map((o) => ({ ...o, selected: o.value === this.days })); }
    get showStage() { return !this.isAll && this.stageOpts.length > 1; }
    get stageOpts() {
        const s = (this.res && this.res.stages) || [];
        return [{ value: '', label: 'Any stage', selected: !this.stage }].concat(s.map((x) => ({ value: x.value, label: x.label, selected: x.value === this.stage })));
    }
    get stageLabel() { return this.kind === 'nc' ? 'Stage' : 'Status'; }
    handleTerm(event) {
        this.term = event.target.value;
        clearTimeout(this.timer);
        // eslint-disable-next-line @lwc/lwc/no-async-operation
        this.timer = setTimeout(() => this.load(), 300);
    }
    handleOwner(event) { this.owner = event.target.value; this.load(); }
    handleDays(event) { this.days = event.target.value; this.load(); }
    handleStage(event) { this.stage = event.target.value; this.load(); }

    // ---- rows
    get rows() {
        return ((this.res && this.res.rows) || []).map((r) => ({
            ...r,
            url: '/' + r.id,
            typeText: (r.kindLabel || '').replace(/s$/, '').replace(/^Nonconformance$/, 'NC').replace(/^Document$/, 'Document'),
            part: r.part || '–', lot: r.lot || '–', stage: r.stage || '–', owner: r.owner || '–',
            openedText: r.opened ? new Date(r.opened).toLocaleDateString() : '–'
        }));
    }
    get hasRows() { return this.rows.length > 0; }
    get countLine() {
        if (!this.res) { return ''; }
        const n = this.res.total, shown = this.res.rows.length;
        return (n === 1 ? '1 record' : n + ' records') + (shown < n ? ' · showing the newest ' + shown + '; search or filter to narrow' : '') + ' · Newest first';
    }
    get emptyText() { return this.term ? 'Nothing matches “' + this.term + '”.' : 'No records.'; }
    handleOpen(event) {
        event.preventDefault();
        const id = event.currentTarget.dataset.id;
        this[NavigationMixin.Navigate]({ type: 'standard__recordPage', attributes: { recordId: id, actionName: 'view' } });
    }
}
