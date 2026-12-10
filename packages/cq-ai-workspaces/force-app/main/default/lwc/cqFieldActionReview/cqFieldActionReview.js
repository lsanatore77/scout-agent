import { LightningElement, api } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import getGlance from '@salesforce/apex/CqTriageController.getGlance';
import setFieldAction from '@salesforce/apex/CqTriageDecide.setFieldAction';

/**
 * Field Action Review on a Nonconformance: CQ.AI suggests, the triager decides. Saved on the NC as soon as it is chosen.
 * One card, built like the other Next Steps decisions: name and state, the suggestion, then the two choices as chips.
 * The card never grows: who set it and why sit behind Details. Send for Review asks for the reason in a popup, and
 * shows as chosen while that popup is open. Once the review has been decided the choice can no longer change.
 * Turned off by default (Lou, 29 Nov): greyed out, nothing clickable, until Field Action Settings > Field Action Review in
 * Triage is on.
 */
export default class CqFieldActionReview extends NavigationMixin(LightningElement) {
    @api recordId;
    fa;
    asking = false;
    reason = '';
    decision = 'Sent for Review';
    busy = false;
    focusNext = false;
    detailing = false;
    error;

    connectedCallback() { this.load(); }

    async load() {
        try { this.fa = (await getGlance({ recordId: this.recordId })).fieldAction; this.error = undefined; }
        catch (e) { this.error = this.msg(e); }
    }

    get status() { return this.fa && this.fa.status; }
    get isSent() { return this.status === 'Sent for Review'; }
    get isDone() { return !!this.status && !this.asking; }
    // a review can exist without a decision on the NC (opened from the review side): show it, don't ask again
    get reviewOnly() { return !!this.fa && !this.status && !!this.fa.reviewId; }
    get isOpen() { return !!this.fa && !this.status && !this.reviewOnly && !this.asking; }
    get statusText() { if (this.off) { return 'Turned off'; } return this.asking ? (this.sending ? 'Sending for review' : 'Not Needed: different from CQ.AI') : this.status || (this.reviewOnly ? 'Review opened' : 'Not set'); }
    get sending() { return this.decision === 'Sent for Review'; }
    // one box asks for the review's reason, or why Not Needed differs from CQ.AI's suggestion to send it (Lou, 3 Dec)
    get dialogTitle() { return this.sending ? 'Send for Field Action Review' : 'Not Needed: Different From CQ.AI'; }
    get dialogLabel() { return this.sending ? 'Why Does This Need Field Action Review?' : 'Why Did You Choose Differently From CQ.AI?'; }
    get dialogHint() { return this.sending ? 'For example: this lot may have shipped before the hold' : 'For example: the lot never left the building'; }
    get dialogNote() { return this.sending ? 'The reviewer sees this reason. Sending opens a Field Action Review for this nonconformance.' : 'CQ.AI suggested sending this for review. Your reason is kept in the Audit Trail.'; }
    get dialogButton() { return this.sending ? 'Send for Review' : 'Save Not Needed'; }
    get cannotSend() { return this.busy || !this.reason.trim(); }
    get doneNote() {
        if (!this.isDone) { return ''; }
        const who = this.fa.setBy ? ' by ' + this.fa.setBy : '';
        return this.isSent
            ? 'Sent for review' + who + '. Reason: ' + (this.fa.reason || '')
            : 'Set to Not Needed' + who + '.' + (this.fa.reason ? ' Reason: ' + this.fa.reason : '');
    }
    // the Field Action Review created by Send for Review
    get hasReview() { return !this.off && ((this.isDone && this.isSent) || this.reviewOnly) && !this.asking && !!this.fa.reviewId; }
    get reviewLine() {
        const f = this.fa;
        return f.reviewStatus === 'Decided' ? 'Decided: ' + (f.reviewOutcome || '') : f.reviewStatus;
    }
    get hasFa() { return this.hasReview && !!this.fa.faId; }
    get decided() { return !!this.fa && (this.fa.reviewStatus === 'Decided' || (this.fa.reviewStatus === 'Withdrawn' && !!this.fa.reviewOutcome)); }
    /** The choice is fixed once the review is decided, or when a review was opened from the review side. */
    get locked() { return this.busy || !this.fa || this.off || this.reviewOnly || (this.isSent && this.decided); }
    /** Turned off (Lou, 29 Nov): the whole card is greyed and nothing on it can be clicked, until Field Action Settings turns it on. */
    get off() { return !!this.fa && this.fa.enabled !== true; }
    get kardCls() { return 'kard' + (this.off ? ' off' : ''); }
    get opts() {
        const sug = this.fa && this.fa.suggestion;
        return [['Not Needed', 'Not Needed', 'Not Needed'], ['Sent for Review', 'Send for Review', 'Send for Review']].map(([id, label, sugName]) => ({
            id, label,
            cls: 'cq-chip' + (sug === sugName ? ' ai' : ''),     // the suggested choice is purple, chosen or not
            pressed: String(this.asking ? id === this.decision : this.status === id),     // the choice shows as chosen while its popup is open
            off: this.locked
        }));
    }
    get rowError() { return !!this.error && !this.asking; }
    get canDetail() { return this.isDone && !this.off; }
    get details() {
        const f = this.fa || {};
        const rows = [{ k: 'Decision', v: this.status }];
        if (f.setBy) { rows.push({ k: 'Set By', v: f.setBy }); }
        if (f.setOn) { rows.push({ k: 'Set On', v: new Date(f.setOn).toLocaleString() }); }
        if (this.isSent || f.reason) { rows.push({ k: 'Reason', v: f.reason || '' }); }
        if (this.hasReview) { rows.push({ k: 'Review', v: f.reviewName + ' · ' + this.reviewLine }); }
        return rows;
    }
    handleDetails() { this.detailing = true; }
    handleCloseDetails() { this.detailing = false; }
    handleOpen(event) {
        this[NavigationMixin.Navigate]({ type: 'standard__recordPage', attributes: { recordId: event.currentTarget.dataset.id, actionName: 'view' } });
    }

    handlePick(event) {
        const id = event.currentTarget.dataset.id;
        if (this.locked || id === this.status) { return; }
        if (id === 'Sent for Review' || this.fa.suggestion === 'Send for Review') { this.decision = id; this.asking = true; this.reason = ''; this.error = undefined; this.focusNext = true; }
        else { this.save('Not Needed', null); }
    }
    handleCancel() { this.asking = false; this.error = undefined; }
    handleKey(event) { if (event.key === 'Escape') { this.handleCancel(); this.detailing = false; } }
    renderedCallback() {
        if (!this.focusNext || !this.asking) { return; }
        const ta = this.template.querySelector('textarea.reason');
        if (ta) { ta.focus(); this.focusNext = false; }
    }
    handleReason(event) { this.reason = event.target.value; }
    handleSend() { if (!this.cannotSend) { this.save(this.decision, this.reason); } }

    async save(decision, reason) {
        this.busy = true; this.error = undefined;
        try {
            this.fa = await setFieldAction({ recordId: this.recordId, decision, reason });
            this.asking = false;
            this.dispatchEvent(new CustomEvent('changed', { bubbles: true, composed: true }));
        } catch (e) { this.error = this.msg(e); }
        finally { this.busy = false; }
    }
    msg(e) { return (e && e.body && e.body.message) || (e && e.message) || 'Something went wrong.'; }
}
