import { LightningElement, api, wire } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import { getRecord } from 'lightning/uiRecordApi';
import { getLayout } from 'lightning/uiLayoutApi';
import { getRelatedListsInfo, getRelatedListInfoBatch, getRelatedListRecordsBatch } from 'lightning/uiRelatedListApi';

const OPEN_SECTIONS = 2;     // the first sections with values start open; the rest show a one-line summary
const ROWS = 5;              // rows shown per related list
const COLS = 4;              // columns shown per related list
const WIDE = 80;             // a value longer than this takes both columns

/**
 * More Details (Lou, 28 Nov 2026; board "More Details on an NC", option C; tabs and two columns, board "More Details: tabs
 * and two columns"): the record's fields and related lists in our own style, under the workspace, so the record page
 * needs no standard Salesforce or CQ sections. Two tabs: Details (fields in two columns, a line under each) and Related
 * (the lists with records, two to a row).
 *
 * Works on any record with no setup: the fields and their sections come from the record's page layout (an admin's change
 * to the layout shows here too), the related lists from the layout's related lists. Salesforce's record and layout
 * services read them, so people only see the fields and records they are allowed to. Read-only: Edit in the header
 * changes fields. Empty fields are left out; a section with nothing in it is named on one line at the end. Each related
 * list shows its first rows and opens a row's record. Open in CQ opens the full record page in a new tab (History,
 * Workflow, activities, files, notes, approval history and CQ's own buttons).
 */
export default class CqMoreDetails extends NavigationMixin(LightningElement) {
    @api recordId;
    objectApiName;
    recordTypeId;
    rec;
    layout;
    lists = [];          // the layout's related lists: { relatedListId, label }
    infos = {};          // relatedListId -> display columns
    listRecs = {};       // relatedListId -> { records, more }
    error;
    toggled = {};        // section key -> open/closed when the person changed it
    tab = 'details';     // details or related

    // the record, with every field on its layout
    @wire(getRecord, { recordId: '$recordId', layoutTypes: ['Full'], modes: ['View'] })
    wiredRecord({ data, error }) {
        if (data) { this.rec = data; this.objectApiName = data.apiName; this.recordTypeId = data.recordTypeId; }
        else if (error) { this.error = this.msg(error); }
    }

    @wire(getLayout, { objectApiName: '$objectApiName', layoutType: 'Full', mode: 'View', recordTypeId: '$recordTypeId' })
    wiredLayout({ data, error }) {
        if (data) { this.layout = data; }
        else if (error) { this.error = this.msg(error); }
    }

    @wire(getRelatedListsInfo, { parentObjectApiName: '$objectApiName', recordTypeId: '$recordTypeId' })
    wiredLists({ data }) {
        // lists Salesforce's list services cannot read (activities, files, notes, approval history) are left to Open in CQ
        if (data) {
            this.lists = (data.relatedLists || []).filter((l) => l.uiApiEnabledLayout !== false)
                .map((l) => ({ relatedListId: l.relatedListId, label: l.label, objectApiName: l.objectApiName }));
            this.listNames = this.lists.length ? this.lists.map((l) => l.relatedListId) : undefined;
        }
    }
    listNames;           // set once, so the wires below ask once
    listParams;
    /** The rows are asked for once the columns are known, naming the column fields (optional: one a person cannot read is skipped). */
    askRows() {
        if (!this.lists.length || this.listParams) { return; }
        this.listParams = this.lists.map((l) => ({ relatedListId: l.relatedListId, pageSize: ROWS,
            optionalFields: (this.infos[l.relatedListId] || []).slice(0, COLS).map((c) => l.objectApiName + '.' + c.fieldApiName) }));
    }

    @wire(getRelatedListInfoBatch, { parentObjectApiName: '$objectApiName', relatedListNames: '$listNames' })
    wiredInfos({ data, error }) {
        if (error) { this.askRows(); return; }   // no columns: the rows still come, with their counts
        if (!data) { return; }
        const m = {};
        (data.results || []).forEach((r, i) => {
            const res = r.result || {};
            const id = (res.listReference && res.listReference.relatedListId) || res.relatedListId || (this.lists[i] || {}).relatedListId;
            if (id) { m[id] = res.displayColumns || []; }
        });
        this.infos = m;
        this.askRows();
    }

    @wire(getRelatedListRecordsBatch, { parentRecordId: '$recordId', relatedListParameters: '$listParams' })
    wiredRecs({ data }) {
        if (!data) { return; }
        const m = {};
        (data.results || []).forEach((r, i) => {
            const res = r.result || {};
            const id = res.listReference && res.listReference.relatedListId ? res.listReference.relatedListId : (this.lists[i] || {}).relatedListId;
            if (id) { m[id] = { records: res.records || [], more: !!res.nextPageUrl }; }
        });
        this.listRecs = m;
    }

    get ready() { return !!(this.rec && this.layout); }

    // ------------------------------------------------------------ fields
    value(apiName) {
        const f = this.rec && this.rec.fields ? this.rec.fields[apiName] : null;
        if (!f) { return null; }
        if (f.value !== null && typeof f.value === 'object' && f.value.fields) { return this.nameOf(f.value); }
        // a lookup: its record's name sits on the relationship
        const rel = apiName.endsWith('__c') ? apiName.slice(0, -1) + 'r' : apiName.endsWith('Id') ? apiName.slice(0, -2) : null;
        if (rel && this.rec.fields[rel] && this.rec.fields[rel].value) { return this.nameOf(this.rec.fields[rel].value) || f.displayValue || f.value; }
        if (f.displayValue !== null && f.displayValue !== undefined && f.displayValue !== '') { return this.plain(f.displayValue); }
        if (f.value === true) { return 'Yes'; }
        if (f.value === false) { return null; }       // an unticked box is left out like an empty field
        if (f.value === null || f.value === undefined || f.value === '') { return null; }
        if (typeof f.value === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(f.value)) { return new Date(f.value + 'T00:00:00').toLocaleDateString(); }
        return this.plain(String(f.value));
    }
    nameOf(rv) {
        const fl = rv && rv.fields ? rv.fields : {};
        const n = fl.Name || fl.CaseNumber || fl.Title;
        return n ? (n.displayValue || n.value) : null;
    }
    plain(s) { return String(s).replace(/<br\s*\/?>/gi, '\n').replace(/<[^>]+>/g, '').replace(/&nbsp;/g, ' ').replace(/&amp;/g, '&').trim(); }

    get sections() {
        if (!this.ready) { return []; }
        const out = [];
        let opened = 0;
        (this.layout.sections || []).forEach((s, si) => {
            const items = [];
            (s.layoutRows || []).forEach((row) => (row.layoutItems || []).forEach((it) => {
                // one item can hold several fields (Created By: who, then when): they show together
                const comps = (it.layoutComponents || []).filter((c) => c.componentType === 'Field' && c.apiName);
                const vals = comps.map((c) => this.value(c.apiName)).filter((v) => v !== null && v !== undefined && v !== '');
                if (!comps.length || !vals.length) { return; }
                const v = vals.join(', ');
                items.push({ key: s.id + '-' + comps[0].apiName, label: it.label || comps[0].label || comps[0].apiName, value: v, wide: v.length > WIDE });
            }));
            const key = s.id || 's' + si;
            const heading = s.useHeading && s.heading ? s.heading : (si === 0 ? 'Details' : 'More');
            const defOpen = items.length > 0 && opened < OPEN_SECTIONS;
            if (defOpen) { opened++; }
            const open = this.toggled[key] !== undefined ? this.toggled[key] : defOpen;
            out.push({ key, heading, items, cells: this.cells(key, items), has: items.length > 0, open, mark: open ? '▾' : '▸',
                summary: items.slice(0, 3).map((i) => i.label + ' ' + String(i.value).split('\n')[0].slice(0, 40)).join(' · ') });
        });
        return out;
    }
    /** Two columns: a wide value takes the whole row; a field left alone in its row gets an empty partner, so the lines stay even. */
    cells(key, items) {
        const out = [];
        let col = 0;
        const fill = () => { if (col === 1) { out.push({ key: key + '-f' + out.length, cls: 'fr blank', blank: true }); col = 0; } };
        items.forEach((i) => {
            if (i.wide) { fill(); out.push({ ...i, cls: 'fr wide' }); return; }
            out.push({ ...i, cls: 'fr' });
            col = col ? 0 : 1;
        });
        fill();
        return out;
    }
    get shownSections() { return this.sections.filter((s) => s.has); }
    get emptySections() { const e = this.sections.filter((s) => !s.has).map((s) => s.heading); return e.length ? e.join(', ') : null; }
    handleSection(event) {
        const k = event.currentTarget.dataset.key;
        const s = this.sections.find((x) => x.key === k);
        this.toggled = { ...this.toggled, [k]: !(s && s.open) };
    }

    // ------------------------------------------------------------ related lists
    cell(record, fieldApiName) {
        const path = String(fieldApiName).split('.');
        let fl = record.fields || {};
        let f;
        for (let i = 0; i < path.length; i++) {
            f = fl[path[i]];
            if (!f) { return null; }
            if (i < path.length - 1) { fl = f.value && f.value.fields ? f.value.fields : {}; }
        }
        if (f.value && typeof f.value === 'object' && f.value.fields) { return this.nameOf(f.value); }
        const v = f.displayValue !== null && f.displayValue !== undefined ? f.displayValue : f.value;
        if (v === true) { return 'Yes'; }
        if (v === false) { return 'No'; }
        if (typeof v === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(v)) { return new Date(v + 'T00:00:00').toLocaleDateString(); }
        return v === null || v === undefined ? null : this.plain(v);
    }
    get related() {
        return this.lists.map((l) => {
            const cols = (this.infos[l.relatedListId] || []).slice(0, COLS).map((c) => ({ key: c.fieldApiName, label: c.label, api: c.fieldApiName }));
            const lr = this.listRecs[l.relatedListId];
            const recs = lr ? lr.records : null;
            const rows = (recs || []).map((r) => ({
                key: r.id, id: r.id,
                cells: cols.map((c, ci) => ({ key: r.id + c.key, text: this.cell(r, c.api) || '–', link: ci === 0 }))
            }));
            const n = recs ? recs.length : null;
            return { key: l.relatedListId, label: l.label, cols, rows, loaded: !!lr, has: n > 0,
                count: n === null ? '' : (lr.more ? n + '+' : String(n)), open: this.listOpen(l.relatedListId, n),
                mark: this.listOpen(l.relatedListId, n) ? '▾' : '▸' };
        });
    }
    listOpen(id, n) { return this.toggled['rl-' + id] !== undefined ? this.toggled['rl-' + id] : n > 0; }
    get shownLists() { return this.related.filter((l) => !l.loaded || l.has); }
    get emptyLists() {
        const e = this.related.filter((l) => l.loaded && !l.has).map((l) => l.label);
        return e.length ? e.join(', ') : null;
    }
    get hasLists() { return this.lists.length > 0; }
    get relatedCount() { const r = this.related.filter((l) => l.loaded && l.has).length; return r ? String(r) : ''; }

    // ------------------------------------------------------------ tabs
    get onDetails() { return this.tab === 'details'; }
    get onRelated() { return this.tab === 'related'; }
    get detailsTabCls() { return 'tab' + (this.onDetails ? ' on' : ''); }
    get relatedTabCls() { return 'tab' + (this.onRelated ? ' on' : ''); }
    get detailsSel() { return String(this.onDetails); }
    get relatedSel() { return String(this.onRelated); }
    get detailsTabIndex() { return this.onDetails ? '0' : '-1'; }
    get relatedTabIndex() { return this.onRelated ? '0' : '-1'; }
    handleTab(event) { this.tab = event.currentTarget.dataset.tab; }
    handleTabKey(event) {
        if (event.key !== 'ArrowRight' && event.key !== 'ArrowLeft') { return; }
        this.tab = this.onDetails ? 'related' : 'details';
        const b = this.template.querySelector('[data-tab="' + this.tab + '"]');
        if (b) { b.focus(); }
    }
    handleList(event) {
        const k = event.currentTarget.dataset.key;
        const l = this.related.find((x) => x.key === k);
        this.toggled = { ...this.toggled, ['rl-' + k]: !(l && l.open) };
    }
    handleRow(event) {
        event.preventDefault();
        this[NavigationMixin.Navigate]({ type: 'standard__recordPage', attributes: { recordId: event.currentTarget.dataset.id, actionName: 'view' } });
    }
    get cqUrl() { return '/lightning/r/' + this.recordId + '/view'; }

    msg(e) { return (e && e.body && e.body.message) || (e && e.message) || 'Could not read the details.'; }
}
