/** NC audit entries are never changed or deleted once written. */
trigger CqNcAuditLock on NC_Audit__c (before update, before delete) {
    CqNcAudit.refuseChange(Trigger.isDelete ? Trigger.old : Trigger.new);
}
