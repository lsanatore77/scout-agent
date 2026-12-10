import { LightningElement, api } from 'lwc';

/**
 * The complaint's CQ steps (Lou, 8 Dec 2026): the same table on the Overview and on Verification. mode 'overview': the
 * owner opens a step or reassigns one that is not complete. mode 'verify': every step complete; the owner verifies each one,
 * or sends it back (CqComplaintSteps). Says open, reassign, verify and sendback to the page, with the record or step Id.
 */
export default class CqComplaintSteps extends LightningElement {
    @api rows = [];
    @api mode = 'overview';
    @api canWork = false;
    @api inVerification = false;
    @api busy = false;

    day(d) { return d ? new Date(d + 'T00:00:00').toLocaleDateString(undefined, { month: 'short', day: 'numeric' }) : '—'; }
    get empty() { return !this.rows || this.rows.length === 0; }
    get verifying() { return this.mode === 'verify'; }
    get list() {
        return (this.rows || []).map((r) => {
            let pillText = r.status || '—';
            let pillCls = 'cq-pill soft neu';
            if (r.complete) { pillText = 'Complete'; pillCls = 'cq-pill soft pos'; }
            else if (r.late) { pillText = 'Late'; pillCls = 'cq-pill soft crit'; }
            else if (r.status === 'Open') { pillText = 'In Progress'; pillCls = 'cq-pill soft warn'; }
            else if (r.status === 'Draft') { pillText = 'Waiting'; }
            const statusSub = r.complete ? (r.completedOn ? 'Done ' + this.day(r.completedOn) : null)
                : r.status === 'Draft' ? 'Opens after step ' + ((r.stepNo || 2) - 1) : null;
            const backLine = r.sentBack && !r.complete ? 'Sent back' + (r.sentBackBy ? ' by ' + r.sentBackBy : '') + (r.sentBackWhy ? ': ' + r.sentBackWhy : '') : null;
            const verifiedLine = this.verifying && r.verified ? (r.verifiedBy || '') + (r.verifiedOn ? ', ' + new Date(r.verifiedOn).toLocaleDateString(undefined, { month: 'short', day: 'numeric' }) : '') : null;
            // a decision tree has no record of its own: it runs inside the complaint workspace (Lou, 8 Dec 2026)
            const isTree = r.kind === 'Decision Tree' && (r.status === 'Open' || r.complete);
            return {
                ...r, pillText, isTree, linkable: !!r.recordId || isTree, openLabel: isTree && r.complete ? 'View' : 'Open', pillCls, statusSub, backLine, verifiedLine,
                who: r.assignee || '—',
                dueText: this.day(r.due),
                canReassign: !this.verifying && this.canWork && !r.complete,
                canOpen: !this.verifying && ((!!r.recordId && !r.complete) || isTree),
                canVerify: this.verifying && this.canWork && this.inVerification && r.complete && !r.verified
            };
        });
    }
    fire(name, id) { this.dispatchEvent(new CustomEvent(name, { detail: id })); }
    handleOpen(e) {
        const d = e.currentTarget.dataset;
        if (d.tree === 'true') { this.fire('opentree', d.step); } else { this.fire('open', d.id); }
    }
    handleReassign(e) { this.fire('reassign', e.currentTarget.dataset.id); }
    handleVerify(e) { this.fire('verify', e.currentTarget.dataset.id); }
    handleSendBack(e) { this.fire('sendback', e.currentTarget.dataset.id); }
}
