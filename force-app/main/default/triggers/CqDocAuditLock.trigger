/** Controlled Document audit entries are never changed or deleted once written. */
trigger CqDocAuditLock on Document_Audit__c (before update, before delete) {
    CqDocAudit.refuseChange(Trigger.isDelete ? Trigger.old : Trigger.new);
}
