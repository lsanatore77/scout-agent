/** Complaint audit entries are never changed or deleted once written. */
trigger CqComplaintAuditLock on Complaint_Audit__c (before update, before delete) {
    CqComplaintAudit.refuseChange(Trigger.isDelete ? Trigger.old : Trigger.new);
}
