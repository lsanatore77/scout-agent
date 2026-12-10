import { LightningElement, api } from 'lwc';
import lotsFor from '@salesforce/apex/CqLotSearch.lotsFor';
import lotsForPart from '@salesforce/apex/CqLotSearch.lotsForPart';

/**
 * A lot box on an NC that searches the NC's part's lots in CQ (Lou, 28 Nov 2026; board "Lots on an NC", + Add Lot).
 * Click in and the part's lots show, newest first, with when each was made and its status; typing narrows them (any part
 * of the lot number). Arrow keys and Enter, or a click, pick one. The last line always uses what was typed, since a lot
 * need not be in CQ's lot records. Lots already on the NC are not listed; lots CQ.AI suggests are marked.
 *
 * Works like a text box for the page around it: value, and an input event whenever the lot changes (typed or picked).
 * Enter and Escape while the list is open stay in the box; otherwise they go on to the page (Enter adds the lot).
 */
export default class CqNcLotPicker extends LightningElement {
    @api recordId;      // an NC: its part's lots, less the lots already on it
    _partId;            // no NC yet (Report an NC): the part chosen on the form
    @api get partId() { return this._partId; }
    set partId(v) { const changed = v !== this._partId; this._partId = v; if (changed && this.connected) { this.load(); } }
    connected = false;
    @api placeholder = 'Lot number';
    @api label = 'Lot number';
    @api full = false;  // as wide as the field around it (a form), not the narrow table cell
    get wrapCls() { return 'cq-pick wrap' + (this.full ? ' full' : ''); }
    _value = '';
    @api get value() { return this._value; }
    set value(v) { this._value = v == null ? '' : String(v); }

    options = [];
    loaded = false;
    open = false;
    active = 0;

    connectedCallback() { this.connected = true; this.load(); }
    async load() {
        try {
            this.options = this.recordId ? (await lotsFor({ recordId: this.recordId })) || []
                : this._partId ? (await lotsForPart({ partId: this._partId })) || [] : [];
        } catch (e) { this.options = []; }
        this.loaded = true;
    }

    get term() { return this._value.trim(); }
    get matches() {
        const t = this.term.toUpperCase();
        return this.options.filter((o) => !t || o.lot.toUpperCase().includes(t));
    }
    get exact() { return this.options.some((o) => o.lot.toUpperCase() === this.term.toUpperCase()); }
    /** Every line of the list, the typed text last; the highlighted one is active. */
    get rows() {
        const out = this.matches.map((o) => ({ key: 'l-' + o.lot, lot: o.lot, made: o.made ? 'Made ' + new Date(o.made + 'T00:00:00').toLocaleDateString() : 'No made date',
            status: o.status, pill: 'cq-pill soft ' + this.tone(o.status), suggested: o.suggested, typed: false }));
        if (this.term && !this.exact) { out.push({ key: 'typed', lot: this.term, typed: true }); }
        return out.map((r, i) => ({ ...r, cls: 'opt' + (r.typed ? ' typed' : '') + (i === this.active ? ' on' : ''), idx: i, sel: String(i === this.active) }));
    }
    get showList() { return this.open && this.loaded && this.rows.length > 0; }
    get headText() {
        const n = this.matches.length;
        if (!this.recordId && !this._partId) { return 'Choose the part to see its lots'; }
        if (!this.options.length) { return 'No lot records for this part in CQ'; }
        return 'Lots of this part in CQ · ' + n + (this.term ? (n === 1 ? ' match' : ' matches') : (n === 1 ? ' lot' : ' lots'));
    }
    tone(s) {
        const v = (s || '').toLowerCase();
        return v.includes('reject') || v.includes('hold') || v.includes('quarant') ? 'crit' : v.includes('releas') ? 'pos' : 'neu';
    }

    choose(v) {
        this._value = v;
        this.dispatchEvent(new CustomEvent('input', { bubbles: true, composed: true }));
    }
    handleInput(event) {
        this._value = event.target.value;   // the box's own input event goes on to the page, which reads value
        this.open = true;
        this.active = 0;
    }
    handleFocus() { this.open = true; this.active = 0; }
    handleBlur() { this.open = false; }
    handleKey(event) {
        const n = this.rows.length;
        if (event.key === 'ArrowDown') { event.preventDefault(); this.open = true; this.active = n ? (this.active + 1) % n : 0; return; }
        if (event.key === 'ArrowUp') { event.preventDefault(); this.open = true; this.active = n ? (this.active - 1 + n) % n : 0; return; }
        if (!this.showList) { return; }
        if (event.key === 'Enter') { event.preventDefault(); event.stopPropagation(); this.pick(this.rows[this.active]); }
        else if (event.key === 'Escape') { event.stopPropagation(); this.open = false; }
    }
    // mousedown, not click: picking must happen before the box loses focus and the list closes
    handlePick(event) {
        event.preventDefault();
        this.pick(this.rows[Number(event.currentTarget.dataset.idx)]);
    }
    pick(r) {
        if (!r) { return; }
        this.open = false;
        this.choose(r.lot);
        const box = this.template.querySelector('input');
        if (box) { box.value = r.lot; }
    }
}
