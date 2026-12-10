import { LightningElement, api } from 'lwc';
import getState from '@salesforce/apex/CqPhrComplete.getState';
import completeReview from '@salesforce/apex/CqPhrComplete.completeReview';

const KEY = 'compliancequest__SQX_Complaint__c';

/**
 * Complete Review for a complaint's Product History Review (Lou, 3 Dec): the checklist done and the summary written, then
 * the person completes it, signing when CQ's policy asks (c-cq-sign-seat). Says done to the page so it can refresh.
 */
export default class CqPhrComplete extends LightningElement {
    @api complaintId;
    st;
    error;
    actions = [{ action: 'completephr', label: 'Complete Review', doing: 'Completing', signing: 'completing the Product History Review' }];

    connectedCallback() { this.load(); }
    async load() {
        try { this.st = await getState({ complaintId: this.complaintId }); this.error = undefined; }
        catch (e) { this.error = (e && e.body && e.body.message) || 'Could not read the review.'; }
    }
    get policyKey() { return KEY; }
    get show() { return !!this.st && !!this.st.phrId && !this.st.complete; }
    get blocked() { return !!(this.st && this.st.blocker); }
    get blockText() { return this.st && this.st.blocker ? this.st.phrName + ' cannot be completed yet. ' + this.st.blocker : ''; }
    get forText() { return this.st ? this.st.phrName : ''; }
    /** The seat signs and completes in one request; a refusal is thrown back so the seat shows it. */
    submit = async (detail) => {
        await completeReview({ complaintId: this.complaintId, comment: detail.comment, password: detail.password });
        await this.load();
        this.dispatchEvent(new CustomEvent('done'));
    };
}
