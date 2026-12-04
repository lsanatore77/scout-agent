import { LightningElement } from 'lwc';
import getChoices from '@salesforce/apex/CqDocMatrix.getChoices';
import create from '@salesforce/apex/CqDocMatrix.create';

const msg = (e) => (e && e.body && e.body.message) || (e && e.message) || 'Something went wrong.';

/**
 * Build an approval matrix on the spot (c-cq-doc-matrix), inside New Document and Revise (Lou, 3 Dec 2026). A name and steps, each a
 * person or a job function with the days allowed. Save fires "saved" with {value, label} so the screen can pick it.
 */
export default class CqDocMatrix extends LightningElement {
    choices = { people: [], jobFunctions: [] };
    name = ''; steps = []; error = ''; busy = false; _key = 0;

    connectedCallback() {
        getChoices().then((c) => { this.choices = c; this.handleAddStep(); }).catch((e) => { this.error = msg(e); });
    }
    handleName(event) { this.name = event.target.value; this.error = ''; }
    get stepRows() {
        const n = this.steps.length;
        return this.steps.map((s, i) => ({
            ...s, i, num: i + 1, first: i === 0, last: i === n - 1,
            people: this.choices.people.map((p) => ({ value: p.id, label: p.name, selected: p.id === s.userId })),
            jfs: this.choices.jobFunctions.map((j) => ({ value: j.id, label: j.name, selected: j.id === s.jobFunctionId }))
        }));
    }
    handleAddStep() { this.steps = [...this.steps, { key: 's' + (this._key++), userId: '', jobFunctionId: '', days: '' }]; }
    handleRemove(event) { const i = Number(event.currentTarget.dataset.i); this.steps = this.steps.filter((s, j) => j !== i); }
    move(i, by) {
        const j = i + by; if (j < 0 || j >= this.steps.length) { return; }
        const a = [...this.steps]; [a[i], a[j]] = [a[j], a[i]]; this.steps = a;
    }
    handleUp(event) { this.move(Number(event.currentTarget.dataset.i), -1); }
    handleDown(event) { this.move(Number(event.currentTarget.dataset.i), 1); }
    handleStep(event) {
        const d = event.target.dataset, i = Number(d.i);
        const patch = { [d.f]: event.target.value };
        if (d.f === 'userId' && event.target.value) { patch.jobFunctionId = ''; }
        if (d.f === 'jobFunctionId' && event.target.value) { patch.userId = ''; }
        this.steps = this.steps.map((s, j) => (j === i ? { ...s, ...patch } : s)); this.error = '';
    }
    get cantSave() { return this.busy || !this.name.trim() || this.steps.length === 0; }
    handleCancel() { this.dispatchEvent(new CustomEvent('cancel')); }
    handleSave() {
        this.busy = true; this.error = '';
        const steps = this.steps.map((s) => ({ userId: s.userId || null, jobFunctionId: s.jobFunctionId || null, days: s.days === '' ? null : Number(s.days) }));
        create({ name: this.name, stepsJson: JSON.stringify(steps) })
            .then((m) => { this.dispatchEvent(new CustomEvent('saved', { detail: { value: m.value, label: m.label } })); })
            .catch((e) => { this.error = msg(e); })
            .finally(() => { this.busy = false; });
    }
}
