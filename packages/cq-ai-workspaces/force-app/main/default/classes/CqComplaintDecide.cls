/**
 * CqComplaintDecide: the complaint workspace's decisions that CQ.AI suggests on (Lou, 3 Dec): what the record is and the kind
 * of problem (step 1), and the Field Action Review choice. Choosing differently from CQ.AI needs a reason; nothing is saved
 * without one. The decision is then saved by CqComplaintWorkspace as before, and the Audit Trail records CQ.AI's suggestion,
 * what was chosen, and the reason (CqComplaintAudit).
 */
public with sharing class CqComplaintDecide {
    /** Saves step 1. A Resolution or Complaint Type other than CQ.AI's suggestion needs a reason. */
    @AuraEnabled
    public static CqComplaintWorkspace.View saveDecision(Id recordId, String resolution, String complaintType, Id duplicateOf, String reason) {
        CqComplaintWorkspace.View now = CqComplaintWorkspace.getView(recordId);
        if (differs(now, resolution, complaintType) && String.isBlank(reason)) {
            throw new AuraHandledException('Give a reason for choosing differently from CQ.AI.');
        }
        CqComplaintWorkspace.View saved = CqComplaintWorkspace.saveDecision(recordId, resolution, complaintType, duplicateOf);
        CqComplaintAudit.resolution(recordId, now.name, now.suggestResolution, now.suggestType, now.suggestWhy, resolution, complaintType, reason);
        return saved;
    }

    /** Saves the Field Action Review choice. Not Needed, where CQ.AI suggested sending it for review, needs a reason. */
    @AuraEnabled
    public static CqComplaintWorkspace.View setFieldAction(Id recordId, String decision, String reason) {
        CqComplaintWorkspace.View now = CqComplaintWorkspace.getView(recordId);
        if (decision == 'Not Needed' && now.fa.suggestion == 'Send for Review' && String.isBlank(reason)) {
            throw new AuraHandledException('Give a reason for choosing differently from CQ.AI: it suggested sending this for review.');
        }
        CqComplaintWorkspace.View saved = CqComplaintWorkspace.setFieldAction(recordId, decision, reason);
        CqComplaintAudit.fieldAction(recordId, now.name, now.fa.suggestion, now.fa.suggestionWhy, decision, reason);
        return saved;
    }

    @TestVisible
    static Boolean differs(CqComplaintWorkspace.View v, String resolution, String complaintType) {
        return v.suggestResolution != null && (resolution != v.suggestResolution
            || (resolution == 'Complaint' && v.suggestType != null && complaintType != v.suggestType));
    }
}
