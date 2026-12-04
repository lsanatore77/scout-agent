import { LightningElement, api } from 'lwc';
import getState from '@salesforce/apex/CqDocRelease.getState';
import release from '@salesforce/apex/CqDocRelease.release';

const msg = (e) => (e && e.body && e.body.message) || (e && e.message) || 'Something went wrong.';
const today = () => {
    const d = new Date();
    return d.getFullYear() + '-' + String(d.getMonth() + 1).padStart(2, '0') + '-' + String(d.getDate()).padStart(2, '0');
};

/**
 * Release (c-cq-doc-release), the last step of document control (Lou, 3 Dec 2026): the author chooses the date an approved
 * document becomes Current. Today (or earlier) releases it now; a later date keeps it in Pre-Release until then.
 */
export default class CqDocRelease extends LightningElement {
    _recordId;
    state; error = ''; busy = false; date = today();

    @api get recordId() { return this._recordId; }
    set recordId(v) { this._recordId = v; this.load(); }

    load() {
        if (!this._recordId) { return; }
        getState({ recordId: this._recordId }).then((s) => { this.state = s; this.error = ''; }).catch((e) => { this.error = msg(e); });
    }

    get line() { return this.state ? this.state.line : ''; }
    get canRelease() { return !!(this.state && this.state.canRelease); }
    get minDate() { return today(); }
    get isLater() { return !!this.date && this.date > today(); }
    get buttonLabel() { return this.busy ? 'Releasing…' : (this.isLater ? 'Release on This Date' : 'Release Now'); }

    handleDate(event) { this.date = event.target.value || today(); }
    handleRelease() {
        this.busy = true; this.error = '';
        release({ recordId: this._recordId, onDate: this.date }).then((s) => {
            this.state = s;
            this.dispatchEvent(new CustomEvent('released', { detail: { status: s.status } }));
        }).catch((e) => { this.error = msg(e); }).finally(() => { this.busy = false; });
    }
}
