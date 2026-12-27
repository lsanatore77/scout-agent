/** Record Quality at triage for every complaint, also in CQ's standard screens: scored when it leaves Triage (CqQualityScoreJob). */
trigger CqQualityScoreComplaint on compliancequest__SQX_Complaint__c (after update) {
    CqQualityScoreJob.afterUpdate(Trigger.new, Trigger.oldMap);
}
