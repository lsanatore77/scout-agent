/**
 * CqTriageDecide: the triage decisions that CQ.AI suggests on, with the rule that choosing differently needs a reason
 * (Lou, 3 Dec): the risk, Investigate or Log Only, and the Field Action Review choice. Nothing is saved without the reason.
 * The decision is then saved by CqTriageNext and CqTriageController as before; the reason travels to the Audit Trail
 * (CqNcAudit, written afterwards by CqNcAuditJob) through CqNcAudit.pendingReason, which the NC trigger reads in the same transaction.
 */
public with sharing class CqTriageDecide {
    static final String NEEDS_REASON = 'Give a reason for choosing differently from CQ.AI.';

    @AuraEnabled
    public static CqTriageNext.Done completeTriage(Id recordId, String payload) {
        check(recordId, payload);
        return CqTriageNext.completeTriage(recordId, payload);
    }

    @AuraEnabled
    public static CqTriageNext.Done completeTriageSigned(Id recordId, String payload, String comment, String password) {
        check(recordId, payload);
        return CqTriageNext.completeTriageSigned(recordId, payload, comment, password);
    }

    /** A risk or a path other than CQ.AI's needs a reason; the reason is kept for the trail. */
    static void check(Id recordId, String payload) {
        CqTriageNext.Choice c = (CqTriageNext.Choice) JSON.deserialize(payload, CqTriageNext.Choice.class);
        if (c.investigate == null || c.risk == null) { CqNcAudit.pendingReason = null; return; }   // CqTriageNext says what is missing
        String reason = (String) ((Map<String, Object>) JSON.deserializeUntyped(payload)).get('reason');   // not part of CqTriageNext.Choice
        if (CqNcAudit.triageDiffers(recordId, c.risk, c.investigate) && String.isBlank(reason)) { throw new AuraHandledException(NEEDS_REASON); }
        CqNcAudit.pendingReason = String.isBlank(reason) ? null : reason.trim();
    }

    /** The Field Action Review choice. Not Needed, where CQ.AI suggested sending it for review, needs a reason. */
    @AuraEnabled
    public static CqTriageController.FieldAction setFieldAction(Id recordId, String decision, String reason) {
        Boolean differs = decision == 'Not Needed' && CqTriageController.getGlance(recordId).fieldAction.suggestion == 'Send for Review';
        if (differs && String.isBlank(reason)) {
            throw new AuraHandledException('Give a reason for choosing differently from CQ.AI: it suggested sending this for review.');
        }
        CqNcAudit.pendingReason = differs ? reason.trim() : null;
        CqTriageController.FieldAction fa = CqTriageController.setFieldAction(recordId, decision, reason);
        if (differs) {
            // the card keeps the reason beside the choice, as it does for Send for Review
            update as system new compliancequest__SQX_Nonconformance__c(Id = recordId, Field_Action_Review_Reason__c = reason.trim());
            fa.reason = reason.trim();
        }
        return fa;
    }
}
