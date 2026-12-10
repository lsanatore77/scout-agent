import LightningModal from 'lightning/modal';
import options from '@salesforce/apex/CqAuditCreate.options';
import create from '@salesforce/apex/CqAuditCreate.create';

const NONE = 'none';
const opt = (list, value, blank) => (blank ? [{ value: '', label: blank }] : []).concat((list || []).map((o) => ({ value: o.value, label: o.label }))).map((o) => ({ ...o, sel: o.value === (value || '') }));

/**
 * Create an Audit (Lou, 7 Dec 2026; mockup "Audit Program Mockup", board Create an Audit): opened by the + on the Audits card
 * on Quality Home. Program (or none, a one-off audit), Internal or Supplier, CQ's audit fields, and the checklists the audit
 * gets, each with its auditor (one auditor per checklist; the same person can hold several). CqAuditCreate saves CQ's audit
 * and an Audit Checklist Assignment per checklist. Closes with { recordId } so Quality Home opens the new audit.
 */
export default class CqAuditCreateModal extends LightningModal {
    loading = true;
    saving = false;
    error;
    o;                      // CqAuditCreate.Options
    programId = NONE;
    type = 'Internal';
    title = '';
    division = '';
    locationId = '';
    supplierId = '';
    supplierLocation = '';
    category = '';
    format = '';
    startDate = '';
    endDate = '';
    leadAuditorId = '';
    auditeeContactId = '';
    picks = {};             // checklist id -> { on, auditorId }

    connectedCallback() {
        options().then((o) => {
            this.o = o;
            this.leadAuditorId = o.me;
            const has = (list, v) => (list || []).some((x) => x.value === v);
            this.category = has(o.categories, 'Process') ? 'Process' : '';
            this.format = has(o.formats, 'Onsite') ? 'Onsite' : '';
            this.programId = (o.programs || []).length ? o.programs[0].id : NONE;
            this.resetPicks();
        }).catch((e) => { this.error = this.errText(e); })
            .finally(() => { this.loading = false; });
    }

    // ------------------------------------------------------------ program and type
    get program() { return ((this.o && this.o.programs) || []).find((p) => p.id === this.programId); }
    get programOptions() {
        const list = ((this.o && this.o.programs) || []).map((p) => ({ value: p.id, label: p.name + ' · ' + (p.title || '') + ' (' + p.status + ')' }));
        list.push({ value: NONE, label: 'No program (a one-off audit)' });
        return list.map((x) => ({ ...x, sel: x.value === this.programId }));
    }
    get programHint() { return this.program ? 'The audit is added to this program and shows on its year schedule.' : 'A one-off audit stands alone. It does not show on any program’s year schedule.'; }
    handleProgram(event) { this.programId = event.target.value; this.resetPicks(); }
    get isInternal() { return this.type === 'Internal'; }
    get isSupplier() { return this.type === 'Supplier'; }
    get internalPressed() { return String(this.isInternal); }
    get supplierPressed() { return String(this.isSupplier); }
    handleType(event) { this.type = event.currentTarget.dataset.type; }
    get titleHint() { return this.isInternal ? 'For example: Molding – Line 3 process audit' : 'For example: Resin supply'; }

    // ------------------------------------------------------------ fields
    get divisionOptions() { return opt(this.o && this.o.divisions, this.division, 'Pick a division'); }
    get locationOptions() { return opt(this.o && this.o.locations, this.locationId, 'None'); }
    get supplierOptions() { return opt(this.o && this.o.suppliers, this.supplierId, 'Pick a supplier'); }
    get categoryOptions() { return opt(this.o && this.o.categories, this.category, 'Pick a category'); }
    get formatOptions() { return opt(this.o && this.o.formats, this.format, 'None'); }
    get leadOptions() { return opt(this.o && this.o.people, this.leadAuditorId, 'Pick the lead auditor'); }
    get auditeeOptions() { return opt(this.o && this.o.people, this.auditeeContactId, 'Pick the auditee contact'); }
    handleTitle(event) { this.title = event.target.value; }
    handleInput(event) { this[event.target.dataset.name] = event.target.value; }
    handleSelect(event) { this[event.target.dataset.name] = event.target.value; }

    // ------------------------------------------------------------ checklists
    get sourceChecklists() { return this.program ? this.program.checklists || [] : (this.o && this.o.checklists) || []; }
    resetPicks() {
        const p = {};
        const list = this.sourceChecklists;
        list.forEach((c) => { p[c.id] = { on: list.length === 1, auditorId: c.auditorId || this.leadAuditorId || '' }; });
        this.picks = p;
    }
    get hasChecklists() { return this.sourceChecklists.length > 0; }
    get checkHint() { return this.program ? 'From the program’s checklists. Tick the ones this audit gets.' : 'Pick from every released audit checklist.'; }
    get noChecklistText() { return this.program ? 'This program has no checklists yet. Add them on the program first.' : 'There are no released audit checklists yet.'; }
    get checklistRows() {
        return this.sourceChecklists.map((c) => {
            const pk = this.picks[c.id] || { on: false, auditorId: '' };
            const label = [c.docNumber, c.title].filter((x) => x).join(' – ');
            return { id: c.id, label, on: pk.on, auditorLabel: 'Auditor for ' + label, people: opt(this.o && this.o.people, pk.auditorId, 'Pick an auditor') };
        });
    }
    handleTick(event) {
        const id = event.target.dataset.id;
        const cur = this.picks[id] || { auditorId: this.leadAuditorId };
        this.picks = { ...this.picks, [id]: { ...cur, on: event.target.checked } };
    }
    handleAuditor(event) {
        const id = event.target.dataset.id;
        this.picks = { ...this.picks, [id]: { ...this.picks[id], auditorId: event.target.value } };
    }
    get tickedCount() { return Object.values(this.picks).filter((p) => p.on).length; }
    get matchLine() { const n = this.tickedCount; return n + (n === 1 ? ' checklist · 1 assignment' : ' checklists · ' + n + ' assignments'); }
    get note() { return 'The audit is created in Plan. Its checklist questions are added when it starts (the next step of the build).'; }

    // ------------------------------------------------------------ create
    get missing() {
        const m = [];
        if (!this.title.trim()) { m.push('what is audited'); }
        if (this.isInternal && !this.division) { m.push('a division'); }
        if (this.isSupplier && !this.supplierId) { m.push('a supplier'); }
        if (!this.category) { m.push('a category'); }
        if (!this.leadAuditorId) { m.push('the lead auditor'); }
        if (!this.auditeeContactId) { m.push('the auditee contact'); }
        if (!this.tickedCount) { m.push('a checklist'); }
        if (Object.values(this.picks).some((p) => p.on && !p.auditorId)) { m.push('an auditor for every checklist'); }
        return m;
    }
    get cantCreate() { return this.loading || this.saving || this.missing.length > 0; }
    get createLabel() { return this.saving ? 'Creating…' : 'Create Audit'; }
    async handleCreate() {
        if (this.cantCreate) { return; }
        this.saving = true; this.error = undefined;
        const checklists = this.sourceChecklists.filter((c) => (this.picks[c.id] || {}).on).map((c) => ({ id: c.id, auditorId: this.picks[c.id].auditorId }));
        const payload = {
            programId: this.program ? this.programId : null, type: this.type, title: this.title.trim(), category: this.category, format: this.format,
            division: this.isInternal ? this.division : null, locationId: this.isInternal ? this.locationId : null,
            supplierId: this.isSupplier ? this.supplierId : null, supplierLocation: this.isSupplier ? this.supplierLocation : null,
            startDate: this.startDate || null, endDate: this.endDate || null,
            leadAuditorId: this.leadAuditorId, auditeeContactId: this.auditeeContactId, checklists
        };
        try {
            const r = await create({ payload: JSON.stringify(payload) });
            this.close({ recordId: r.id, name: r.name });
        } catch (e) {
            this.error = this.errText(e);
        } finally {
            this.saving = false;
        }
    }
    handleClose() { if (!this.saving) { this.close(); } }
    errText(e) { return (e && e.body && e.body.message) || (e && e.message) || 'Something went wrong.'; }
}
