import { LightningElement, api } from 'lwc';
import getOpen from '@salesforce/apex/CqInvestigationWorkspace.openDispositions';
import remind from '@salesforce/apex/CqInvestigationWorkspace.remindDisposition';

const DAY = 86400000;

/**
 * The open dispositions on an investigation's NC (Lou, 28 Nov): CQ completes a disposition only before Implement, and
 * completing the investigation moves the NC to Implement, so the Conclusion step shows what is still open and who has it.
 * The NC owner can send the dispositioner a reminder; your own opens the Disposition workspace (the page's workspace
 * switch, or the record when there is none). Tells the parent how many are open with the dispositions event.
 */
export default class CqOpenDispositions extends LightningElement {
    @api recordId;
    list;
    note;
    error;
    busy = false;

    connectedCallback() { this.load(); }
    @api refresh() { return this.load(); }

    async load() {
        try {
            this.list = await getOpen({ recordId: this.recordId });
            this.error = undefined;
        } catch (e) {
            this.list = { items: [] };
            this.error = (e && e.body && e.body.message) || 'Could not check the dispositions on this NC.';
        }
        const items = this.list.items || [];
        const text = items.map((d) => (d.lot ? 'lot ' + d.lot : d.name) + (d.assignee ? ' (' + d.assignee + ')' : '')).join(', ');
        this.dispatchEvent(new CustomEvent('dispositions', { detail: { count: items.length, text } }));
    }

    todayIso() { const d = new Date(); const p = (n) => String(n).padStart(2, '0'); return d.getFullYear() + '-' + p(d.getMonth() + 1) + '-' + p(d.getDate()); }
    dueLine(iso) {
        if (!iso) { return ''; }
        const n = Math.round((new Date(iso + 'T00:00:00').getTime() - new Date(this.todayIso() + 'T00:00:00').getTime()) / DAY);
        return n === 0 ? 'Due today' : n > 0 ? 'Due in ' + n + (n === 1 ? ' day' : ' days') : -n + (n === -1 ? ' day late' : ' days late');
    }
    get has() { return !!this.list && (this.list.items || []).length > 0; }
    get rows() {
        const canRemind = this.list && this.list.canRemind;
        return (this.list.items || []).map((d) => {
            const late = d.due && this.dueLine(d.due).endsWith('late');
            return {
                ...d, key: d.id, href: '/lightning/r/' + d.id + '/view', lotText: d.lot ? 'Lot ' + d.lot : d.name,
                qtyText: d.qty === null || d.qty === undefined ? '—' : String(Number(d.qty)),
                who: d.mine ? (d.assignee || '—') + ' (you)' : d.assignee || '—',
                dueText: d.due ? new Date(d.due + 'T00:00:00').toLocaleDateString() : '—', dueSub: this.dueLine(d.due), dueCls: late ? 'sub crit' : 'sub',
                statusText: late ? 'Overdue' : d.status || 'Draft', statusCls: 'cq-pill soft ' + (late ? 'crit' : 'warn'),
                showOpen: d.mine, showRemind: !d.mine && canRemind && !!d.assigneeId
            };
        });
    }
    get head() {
        const n = (this.list.items || []).length;
        const mine = (this.list.items || []).every((d) => d.mine);
        return n + (n === 1 ? ' disposition on ' : ' dispositions on ') + (this.list.ncName || 'this NC') + (n === 1 ? ' is' : ' are') + ' still open' + (mine ? (n === 1 ? ', and it is yours' : ', and they are yours') : '');
    }

    async handleRemind(event) {
        const id = event.currentTarget.dataset.id;
        this.busy = true; this.note = undefined; this.error = undefined;
        try { this.note = await remind({ dispositionId: id }); }
        catch (e) { this.error = (e && e.body && e.body.message) || 'The reminder was not sent.'; }
        this.busy = false;
    }
    /** Your own: the page's workspace switch (cqNcWorkspaces answers cqworkspacehost), otherwise the disposition record. */
    handleOpen(event) {
        const ask = {};
        this.dispatchEvent(new CustomEvent('cqworkspacehost', { bubbles: true, composed: true, detail: ask }));
        if (ask.pick && (ask.choices || []).some((c) => c.key === 'disposition')) { ask.pick('disposition'); return; }
        window.open('/lightning/r/' + event.currentTarget.dataset.id + '/view', '_blank');
    }
}
