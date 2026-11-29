/** A Draft disposition left behind when the NC moves past Disposition / Investigate is voided (CqStaleDispositions). */
trigger CqNcStaleDispositions on compliancequest__SQX_Nonconformance__c (after update) {
    CqStaleDispositions.afterUpdate(Trigger.new, Trigger.oldMap);
}
