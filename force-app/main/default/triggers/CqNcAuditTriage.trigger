/**
 * NC audit trail (version 1): when triage is completed, or the Field Action Review choice is made, the trail records what CQ.AI
 * suggested and what was chosen. Written afterwards in its own transaction (CqNcAuditJob), so it never slows or undoes the save.
 */
trigger CqNcAuditTriage on compliancequest__SQX_Nonconformance__c (after update) {
    if (System.isFuture() || System.isBatch() || System.isQueueable()) { return; }
    for (compliancequest__SQX_Nonconformance__c nc : Trigger.new) {
        compliancequest__SQX_Nonconformance__c old = Trigger.oldMap.get(nc.Id);
        if (nc.compliancequest__Triage_Result__c == 'Proceed' && old.compliancequest__Triage_Result__c != 'Proceed') {
            System.enqueueJob(new CqNcAuditJob(CqNcAuditJob.TRIAGE, nc.Id, nc.Triage_Risk__c, nc.compliancequest__Investigation_Required__c == true, null, CqNcAudit.pendingReason));
        }
        if (nc.Field_Action_Review__c != old.Field_Action_Review__c && nc.Field_Action_Review__c != null) {
            System.enqueueJob(new CqNcAuditJob(CqNcAuditJob.FIELD_ACTION, nc.Id, null, null, nc.Field_Action_Review__c, String.isNotBlank(nc.Field_Action_Review_Reason__c) ? nc.Field_Action_Review_Reason__c : CqNcAudit.pendingReason));
        }
    }
}
