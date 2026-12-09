import LightningModal from 'lightning/modal';
import options from '@salesforce/apex/CqAuditProgramCreate.options';
import create from '@salesforce/apex/CqAuditProgramCreate.create';

const LEAD = '';           // a checklist's suggested auditor left to the audit's lead auditor
const MAX_APPROVERS = 5;
const opt = (list, value, blank) => (blank !== undefined ? [{ value: '', label: blank }] : []).concat((list || []).map((o) => ({ value: o.value, label: o.label }))).map((o) => ({ ...o, sel: o.value === (value || '') }));

/**
 * Create an Audit Program (Lou, 8 Dec 2026; mockup "Audit Program Mockup", board Create an Audit Program): opened by the + on
 * the Audit Programs card on Quality Home, in place of Salesforce's New page. Title, year, location, optional division /
 * business unit / region / site, objective; the checklists the program's audits use, each with a suggested auditor; and the
 * approvers, picked in order (up to 5) or an approval matrix when the org has one for audit programs. CqAuditProgramCreate
 * saves CQ's program in Draft. Closes with { recordId } so Quality Home opens the new program.
 */
export default class CqAuditProgramCreateModal extends LightningModal {
    loading = true;
    saving = false;
    error;
    o;                      // CqAuditProgramCreate.Options
    title = '';
    year = '';
    locationId = '';
    orgOpen = false;
    division = '';
    businessUnit = '';
    region = '';
    site = '';
    objective = '';
    picks = {};             // checklist id -> { on, auditorId }
    approvalBy = 'pick';    // pick or matrix
    matrixId = '';
    approvers = [];         // user ids, in step order

    connectedCallback() {
        options().then((o) => {
            this.o = o;
            this.year = o.thisYear || ((o.years || [])[0] || {}).value || '';
            if ((o.locations || []).length === 1) { this.locationId = o.locations[0].value; }
            const p = {};
            (o.checklists || []).forEach((c) => { p[c.id] = { on: false, auditorId: LEAD }; });
            this.picks = p;
            this.approvers = [''];
        }).catch((e) => { this.error = this.errText(e); })
            .finally(() => { this.loading = false; });
    }

    // ------------------------------------------------------------ fields
    get yearOptions() { return opt(this.o && this.o.years, this.year); }
    get locationOptions() { return opt(this.o && this.o.locations, this.locationId, 'None'); }
    get divisionOptions() { return opt(this.o && this.o.divisions, this.division, 'None'); }
    get businessUnitOptions() { return opt(this.o && this.o.businessUnits, this.businessUnit, 'None'); }
    get regionOptions() { return opt(this.o && this.o.regions, this.region, 'None'); }
    get siteOptions() { return opt(this.o && this.o.sites, this.site, 'None'); }
    get orgExpanded() { return String(this.orgOpen); }
    get orgLabel() { return this.orgOpen ? '− Hide division, business unit, region and site' : '+ Add division, business unit, region and site'; }
    handleOrg() { this.orgOpen = !this.orgOpen; }
    handleInput(event) { this[event.target.dataset.name] = event.target.value; }

    // ------------------------------------------------------------ checklists
    get hasChecklists() { return ((this.o && this.o.checklists) || []).length > 0; }
    get checklistRows() {
        return ((this.o && this.o.checklists) || []).map((c) => {
            const pk = this.picks[c.id] || { on: false, auditorId: LEAD };
            const label = [c.docNumber, c.title].filter((x) => x).join(' – ');
            return { id: c.id, label, on: pk.on, auditorLabel: 'Suggested auditor for ' + label, people: opt(this.o.people, pk.auditorId, 'Lead auditor') };
        });
    }
    handleTick(event) {
        const id = event.target.dataset.id;
        this.picks = { ...this.picks, [id]: { ...(this.picks[id] || { auditorId: LEAD }), on: event.target.checked } };
    }
    handleAuditor(event) {
        const id = event.target.dataset.id;
        this.picks = { ...this.picks, [id]: { ...this.picks[id], auditorId: event.target.value } };
    }
    get tickedCount() { return Object.values(this.picks).filter((p) => p.on).length; }
    get matchLine() { const n = this.tickedCount; return n + (n === 1 ? ' checklist picked' : ' checklists picked'); }

    // ------------------------------------------------------------ approvers
    get hasMatrices() { return ((this.o && this.o.matrices) || []).length > 0; }
    get isPick() { return this.approvalBy === 'pick'; }
    get isMatrix() { return this.approvalBy === 'matrix'; }
    get pickPressed() { return String(this.isPick); }
    get matrixPressed() { return String(this.isMatrix); }
    handleApprovalBy(event) { this.approvalBy = event.currentTarget.dataset.by; }
    get matrixOptions() { return opt(this.o && this.o.matrices, this.matrixId, 'Pick a matrix'); }
    get approverRows() {
        const many = this.approvers.length > 1;
        return this.approvers.map((u, i) => ({ key: 'a' + i, i, step: i + 1, label: 'Approver ' + (i + 1), removeLabel: 'Remove approver ' + (i + 1),
            canRemove: many, people: opt(this.o && this.o.people, u, 'Pick an approver') }));
    }
    get canAddApprover() { return this.approvers.length < MAX_APPROVERS; }
    handleApprover(event) {
        const list = [...this.approvers];
        list[Number(event.target.dataset.i)] = event.target.value;
        this.approvers = list;
    }
    handleAddApprover() { if (this.canAddApprover) { this.approvers = [...this.approvers, '']; } }
    handleRemoveApprover(event) {
        const i = Number(event.currentTarget.dataset.i);
        this.approvers = this.approvers.filter((x, k) => k !== i);
    }

    // ------------------------------------------------------------ create
    get missing() {
        const m = [];
        if (!this.title.trim()) { m.push('a title'); }
        if (!this.year) { m.push('the year'); }
        if (!this.tickedCount) { m.push('a checklist'); }
        if (this.isPick && !this.approvers.some((u) => u)) { m.push('an approver'); }
        if (this.isMatrix && !this.matrixId) { m.push('an approval matrix'); }
        return m;
    }
    get missingText() { return this.missing.length ? 'Still needed: ' + this.missing.join(', ') + '.' : ''; }
    get cantCreate() { return this.loading || this.saving || this.missing.length > 0; }
    get createLabel() { return this.saving ? 'Creating…' : 'Create Program'; }
    async handleCreate() {
        if (this.cantCreate) { return; }
        this.saving = true; this.error = undefined;
        const checklists = ((this.o && this.o.checklists) || []).filter((c) => (this.picks[c.id] || {}).on)
            .map((c) => ({ id: c.id, auditorId: this.picks[c.id].auditorId || null }));
        const payload = {
            title: this.title.trim(), year: this.year, locationId: this.locationId || null, objective: this.objective.trim() || null,
            division: this.division || null, businessUnit: this.businessUnit || null, region: this.region || null, site: this.site || null,
            checklists, matrixId: this.isMatrix ? this.matrixId : null, approvers: this.isPick ? this.approvers.filter((u) => u) : []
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
