import { LightningElement, api } from 'lwc';
import getSetup from '@salesforce/apex/CqDocTemplate.getSetup';
import create from '@salesforce/apex/CqDocTemplate.create';

const msg = (e) => (e && e.body && e.body.message) || (e && e.message) || 'Something went wrong.';
const KINDS = [{ value: 'text', label: 'Text' }, { value: 'table', label: 'Table' }, { value: 'rule', label: 'Rule' }];
const DEFAULT_SPOTS = ['Document Number', 'Title', 'Revision', 'Owner', 'Effective Date'];

/**
 * Build a Template (c-cq-doc-template), board 42 (Lou, 3 Dec 2026), simplified: one page. The template is a Template Document, so it
 * is approved like any document before anyone can use it. Written In (App or Word) and Default Reviewers are not here, because CQ
 * has nowhere to save them yet.
 */
export default class CqDocTemplate extends LightningElement {
    @api embedded = false;
    ready = false; loadError = ''; error = ''; busy = false;
    setup = { matrices: [], jobFunctions: [], people: [], categories: [], spots: [], nextNumber: '' };
    name = ''; category = ''; whenToUse = '';
    sections = []; spots = []; extraSpot = ''; jobFunctionIds = [];
    mode = 'existing'; matrixId = ''; newMatrixName = ''; steps = [];
    _key = 0; _drag = -1;

    connectedCallback() {
        getSetup().then((s) => {
            this.setup = s; this.spots = s.spots.filter((x) => DEFAULT_SPOTS.includes(x));
            this.sections = [this.blank('Purpose', 'Say why this document exists.'), this.blank('Scope', '')];
            this.mode = s.matrices.length ? 'existing' : 'new';
            if (this.mode === 'new') { this.handleAddStep(); }
            this.ready = true;
        }).catch((e) => { this.loadError = msg(e); });
    }
    blank(title, instruction) { return { key: 'k' + (this._key++), title, instruction, required: true, kind: 'text', columns: '', rule: '' }; }

    // ---- fields
    handleField(event) { this[event.target.dataset.f] = event.target.value; this.error = ''; }
    get categoryOptions() { return this.setup.categories.map((c) => ({ value: c, label: c, selected: c === this.category })); }

    // ---- sections
    get sectionRows() {
        const n = this.sections.length;
        return this.sections.map((s, i) => ({
            ...s, i, first: i === 0, last: i === n - 1, num: i + 1, isTable: s.kind === 'table', isRule: s.kind === 'rule',
            kinds: KINDS.map((k) => ({ ...k, selected: k.value === s.kind })), reqLabel: s.required ? 'Required' : 'Optional', cantRemove: n < 2
        }));
    }
    get sectionCount() { return this.sections.length; }
    set1(i, patch) { this.sections = this.sections.map((s, j) => (j === i ? { ...s, ...patch } : s)); this.error = ''; }
    handleSection(event) { const d = event.target.dataset; this.set1(Number(d.i), { [d.f]: event.target.value }); }
    handleKind(event) { this.set1(Number(event.target.dataset.i), { kind: event.target.value }); }
    handleRequired(event) { const i = Number(event.currentTarget.dataset.i); this.set1(i, { required: !this.sections[i].required }); }
    handleAddSection() { this.sections = [...this.sections, this.blank('', '')]; }
    handleRemoveSection(event) { const i = Number(event.currentTarget.dataset.i); this.sections = this.sections.filter((s, j) => j !== i); }
    move(list, i, by) {
        const j = i + by; if (j < 0 || j >= list.length) { return list; }
        const a = [...list]; [a[i], a[j]] = [a[j], a[i]]; return a;
    }
    handleSectionUp(event) { this.sections = this.move(this.sections, Number(event.currentTarget.dataset.i), -1); }
    handleSectionDown(event) { this.sections = this.move(this.sections, Number(event.currentTarget.dataset.i), 1); }
    handleDragStart(event) { this._drag = Number(event.currentTarget.dataset.i); event.dataTransfer.effectAllowed = 'move'; event.dataTransfer.setData('text/plain', String(this._drag)); }
    handleDragOver(event) { event.preventDefault(); }
    handleDrop(event) {
        event.preventDefault();
        const to = Number(event.currentTarget.dataset.i), from = this._drag; this._drag = -1;
        if (from < 0 || from === to) { return; }
        const a = [...this.sections]; const [m] = a.splice(from, 1); a.splice(to, 0, m); this.sections = a;
    }

    // ---- spots
    get spotRows() {
        const all = [...this.setup.spots, ...this.spots.filter((s) => !this.setup.spots.includes(s))];
        return all.map((s) => ({ name: s, on: this.spots.includes(s) }));
    }
    handleSpot(event) {
        const s = event.target.dataset.name;
        this.spots = event.target.checked ? [...this.spots, s] : this.spots.filter((x) => x !== s);
    }
    handleExtraSpot(event) { this.extraSpot = event.target.value; }
    handleAddSpot() {
        const s = (this.extraSpot || '').trim();
        if (s && !this.spots.includes(s)) { this.spots = [...this.spots, s]; }
        this.extraSpot = '';
    }
    get spotLine() { return this.spots.map((s) => s + ': {{' + s + '}}').join('   '); }
    get hasSpots() { return this.spots.length > 0; }

    // ---- who must read and sign
    get jfRows() { return this.setup.jobFunctions.map((j) => ({ ...j, on: this.jobFunctionIds.includes(j.id) })); }
    handleJf(event) {
        const id = event.target.dataset.id;
        this.jobFunctionIds = event.target.checked ? [...this.jobFunctionIds, id] : this.jobFunctionIds.filter((x) => x !== id);
    }

    // ---- approval
    get hasMatrices() { return this.setup.matrices.length > 0; }
    get isExisting() { return this.mode === 'existing'; }
    get isNew() { return this.mode === 'new'; }
    handleMode(event) { this.mode = event.target.value; this.error = ''; if (this.mode === 'new' && !this.steps.length) { this.handleAddStep(); } }
    get existingChecked() { return this.mode === 'existing'; }
    get newChecked() { return this.mode === 'new'; }
    get matrixOptions() { return this.setup.matrices.map((m) => ({ value: m.id, label: m.name + ' (' + m.more + ')', selected: m.id === this.matrixId })); }
    get stepRows() {
        const n = this.steps.length;
        return this.steps.map((s, i) => ({
            ...s, i, num: i + 1, first: i === 0, last: i === n - 1,
            people: this.setup.people.map((p) => ({ value: p.id, label: p.name, selected: p.id === s.userId })),
            jfs: this.setup.jobFunctions.map((j) => ({ value: j.id, label: j.name, selected: j.id === s.jobFunctionId }))
        }));
    }
    handleAddStep() { this.steps = [...this.steps, { key: 's' + (this._key++), userId: '', jobFunctionId: '', days: '' }]; }
    handleRemoveStep(event) { const i = Number(event.currentTarget.dataset.i); this.steps = this.steps.filter((s, j) => j !== i); }
    handleStepUp(event) { this.steps = this.move(this.steps, Number(event.currentTarget.dataset.i), -1); }
    handleStepDown(event) { this.steps = this.move(this.steps, Number(event.currentTarget.dataset.i), 1); }
    handleStep(event) {
        const d = event.target.dataset, i = Number(d.i);
        // a step is a person or a job function, not both
        const patch = { [d.f]: event.target.value };
        if (d.f === 'userId' && event.target.value) { patch.jobFunctionId = ''; }
        if (d.f === 'jobFunctionId' && event.target.value) { patch.userId = ''; }
        this.steps = this.steps.map((s, j) => (j === i ? { ...s, ...patch } : s)); this.error = '';
    }

    // ---- create
    get cantCreate() { return this.busy || !this.name.trim(); }
    handleBack() { this.dispatchEvent(new CustomEvent('close')); }
    handleCreate() {
        this.error = '';
        const spec = {
            name: this.name, category: this.category, whenToUse: this.whenToUse,
            sections: this.sections.map((s) => ({ title: s.title, instruction: s.instruction, required: s.required, kind: s.kind, columns: s.columns, rule: s.rule })),
            spots: this.spots, jobFunctionIds: this.jobFunctionIds
        };
        if (this.mode === 'existing') { spec.matrixId = this.matrixId; }
        else {
            spec.newMatrixName = this.newMatrixName;
            spec.newSteps = this.steps.map((s) => ({ userId: s.userId || null, jobFunctionId: s.jobFunctionId || null, days: s.days === '' ? null : Number(s.days) }));
        }
        this.busy = true;
        create({ specJson: JSON.stringify(spec) })
            .then((m) => { this.dispatchEvent(new CustomEvent('created', { detail: { id: m.id, name: m.name } })); })
            .catch((e) => { this.error = msg(e); })
            .finally(() => { this.busy = false; });
    }
}
