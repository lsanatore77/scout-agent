/** Record Quality at triage for every NC, also in CQ's standard screens: scored when it leaves Triage (CqQualityScoreJob). */
trigger CqQualityScoreNc on compliancequest__SQX_Nonconformance__c (after update) {
    CqQualityScoreJob.afterUpdate(Trigger.new, Trigger.oldMap);
}
