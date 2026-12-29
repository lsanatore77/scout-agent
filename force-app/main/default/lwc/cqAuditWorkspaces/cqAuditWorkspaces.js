import { LightningElement, api } from 'lwc';
import closingHeld from '@salesforce/apex/CqAuditReport.closingHeld';

const TAGS = { 'C-CQ-AUDIT-WORKSPACE': 'conduct', 'C-CQ-AUDIT-REPORT-WORKSPACE': 'report' };

/**
 * The internal audit's record page: the Conduct and Report workspaces, one at a time (Lou, 29 Dec 2026), switched with
 * Change Workspace in the workspace header, as on NCs (cqNcWorkspaces). The header (cqWsShell) asks this page for the
 * choices with the cqworkspacehost event. It opens on Report once the closing meeting is held, otherwise on Conduct.
 * A workspace is loaded the first time it is opened and kept, so switching back does not reload it. Prepare will join
 * the choices when it is built.
 */
export default class CqAuditWorkspaces extends LightningElement {
    @api recordId;
    part;
    seen = {};

    connectedCallback() {
        this.template.addEventListener('cqworkspacehost', this.answerHost);
        this.pickFirst();
    }
    disconnectedCallback() { this.template.removeEventListener('cqworkspacehost', this.answerHost); }
    async pickFirst() {
        let held = false;
        try { held = await closingHeld({ auditId: this.recordId }); } catch (e) { held = false; }
        if (!this.part) { this.open(held ? 'report' : 'conduct'); }
    }

    answerHost = (event) => {
        const current = TAGS[event.target && String(event.target.tagName).toUpperCase()];
        if (!current) { return; }
        event.stopPropagation();
        const ask = event.detail;
        ask.choices = [{ key: 'conduct', label: 'Conduct Workspace' }, { key: 'report', label: 'Report Workspace' }];
        ask.current = current;
        ask.pick = (key) => this.open(key);
    };
    open(p) {
        this.part = p;
        this.seen = { ...this.seen, [p]: true };
    }
    get loadConduct() { return !!this.seen.conduct; }
    get loadReport() { return !!this.seen.report; }
    get conductCls() { return this.part === 'conduct' ? 'pane' : 'pane hidden'; }
    get reportCls() { return this.part === 'report' ? 'pane' : 'pane hidden'; }
}
