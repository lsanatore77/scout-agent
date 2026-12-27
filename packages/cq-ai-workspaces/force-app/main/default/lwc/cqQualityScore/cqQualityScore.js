import { LightningElement, api } from 'lwc';
import scoreComplaint from '@salesforce/apex/CqQualityScore.complaint';

/**
 * CQ.AI Record Quality (Lou, 17 Dec 2026): one line with the score and links to each fix; Show all checks opens the
 * table. A fix that needs a field is filled in right here; "decide" asks the parent to open the Decide step.
 */
const FIELDS = {
    _Contact: ['compliancequest__SQX_External_Contact__c'],
    _Traceable: ['compliancequest__SQX_Part__c', 'compliancequest__Lot_Number__c'],
    _Dates: ['compliancequest__Occurrence_Date__c', 'compliancequest__Aware_Date__c', 'compliancequest__Reported_Date__c'],
    _Description: ['compliancequest__Description__c'],
    _Patient: ['compliancequest__Description__c']
};
const SHORT = {
    _Required: 'fill in the missing fields', _Description: 'improve the description', _Traceable: 'add the part and lot',
    _Patient: 'say whether anyone was hurt', _Dates: 'check the dates', _Contact: 'add a contact', _Same_Lot: 'decide on the same-lot complaints',
    _Made: 'record where and when it was made on the lot'
};
const RESULT_CLS = { Pass: 'cq-pill soft pos', Partly: 'cq-pill soft info', Fix: 'cq-pill soft warn', 'N/A': 'cq-pill soft neu' };

function suffix(key) {
    return Object.keys(SHORT).find((s) => key && key.endsWith(s));
}

export default class CqQualityScore extends LightningElement {
    @api recordId;
    s;
    error;
    open = false;
    editing;   // the check key whose fields are open

    connectedCallback() { this.load(); }

    /** The parent calls this after it saves something on the complaint. */
    @api refresh() { return this.load(); }

    async load() {
        try {
            this.s = await scoreComplaint({ recordId: this.recordId });
            this.error = undefined;
        } catch (e) {
            this.error = (e && e.body && e.body.message) || 'The quality score could not be worked out.';
        }
    }

    get ready() { return !!this.s; }
    get pillCls() {
        const b = this.s && this.s.band;
        return 'cq-pill ' + (b === 'Strong' ? 'pos' : b === 'Good' ? 'warn' : 'crit');
    }
    get barCls() { return 'qbar ' + (this.s && this.s.fixes === 0 ? 'ok' : 'todo'); }
    get toggleLabel() { return this.open ? 'Hide checks' : 'Show all checks'; }
    get fixLinks() {
        return (this.s ? this.s.checks : []).filter((k) => k.result === 'Fix' || k.result === 'Partly')
            .map((k, i) => ({ key: k.key, label: SHORT[suffix(k.key)] || k.label, sep: i > 0 }));
    }
    get hasFixes() { return this.fixLinks.length > 0; }
    get rows() {
        // fixes first, then the rest, as in the mockup
        const order = { Fix: 0, Partly: 1, Pass: 2, 'N/A': 3 };
        return (this.s ? [...this.s.checks] : []).sort((a, b) => order[a.result] - order[b.result]).map((k) => {
            const sfx = suffix(k.key);
            return {
                ...k,
                resultCls: RESULT_CLS[k.result] || 'cq-pill soft neu',
                points: k.result === 'N/A' ? '—' : this.num(k.earned) + ' / ' + this.num(k.weight),
                hasFix: !!k.fix,
                canEdit: k.action === 'edit' && !!FIELDS[sfx],
                canDecide: k.action === 'decide',
                isEditing: this.editing === k.key,
                fields: FIELDS[sfx] || [],
                by: k.method === 'Keywords' ? 'Keywords (CQ.AI not set up)' : k.method
            };
        });
    }
    get pointsLine() { return this.s ? this.num(this.s.earned) + ' / ' + this.num(this.s.possible) : ''; }
    num(n) { return n === undefined || n === null ? '0' : String(Number(n) % 1 === 0 ? Number(n) : Number(n).toFixed(1)); }

    toggle() { this.open = !this.open; }

    /** A link in the line: open the table at that check. */
    openFix(event) {
        const key = event.currentTarget.dataset.key;
        const k = this.s.checks.find((c) => c.key === key);
        if (k && k.action === 'decide') { this.dispatchEvent(new CustomEvent('qualityaction', { detail: { action: 'decide' } })); return; }
        this.open = true;
        this.editing = k && k.action === 'edit' && FIELDS[suffix(key)] ? key : undefined;
    }
    startEdit(event) { this.editing = event.currentTarget.dataset.key; }
    cancelEdit() { this.editing = undefined; }
    decide() { this.dispatchEvent(new CustomEvent('qualityaction', { detail: { action: 'decide' } })); }
    async saved() {
        this.editing = undefined;
        await this.load();
        this.dispatchEvent(new CustomEvent('qualitysaved'));
    }
    saveError(event) { this.error = (event.detail && event.detail.message) || 'CQ did not save it.'; }
}
