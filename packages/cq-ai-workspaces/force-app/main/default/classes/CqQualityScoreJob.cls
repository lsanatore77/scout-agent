/**
 * CqQualityScoreJob: the Record Quality score at triage for every complaint and NC, also when the work is done in CQ's
 * standard screens and nobody opens the CQ.AI Workspaces triage (Lou, 27 Dec 2026). When a record's Record Stage moves off
 * Triage, the triggers CqQualityScoreComplaint and CqQualityScoreNc hand it to this job, which scores it afterwards in its own
 * transaction, so the save is never slowed or undone.
 *
 * One record per step: CQ.AI (Prompt Builder) cannot be asked after a score row has been saved in the same transaction,
 * so the job saves one record and queues the next. A record already scored and unchanged gets no new row (CqQualityScore).
 */
public without sharing class CqQualityScoreJob implements Queueable, Database.AllowsCallouts {
    public static final String STAGE_TRIAGE = 'Triage';
    final List<Id> ids;

    public CqQualityScoreJob(List<Id> ids) { this.ids = ids == null ? new List<Id>() : ids; }

    public void execute(QueueableContext qc) {
        if (ids.isEmpty()) { return; }
        scoreOne(ids[0]);
        List<Id> rest = new List<Id>();
        for (Integer i = 1; i < ids.size(); i++) { rest.add(ids[i]); }
        if (!rest.isEmpty() && !Test.isRunningTest() && Limits.getQueueableJobs() < Limits.getLimitQueueableJobs()) {
            System.enqueueJob(new CqQualityScoreJob(rest));
        }
    }

    /** Scores one complaint or NC; never throws. */
    @TestVisible
    static void scoreOne(Id recordId) {
        try {
            Schema.SObjectType t = recordId.getSObjectType();
            if (t == compliancequest__SQX_Nonconformance__c.SObjectType) { CqQualityScore.nonconformance(recordId); }
            else if (t == compliancequest__SQX_Complaint__c.SObjectType) { CqQualityScore.complaint(recordId); }
        } catch (Exception e) { /* a score that cannot be worked out never blocks the work */ }
    }

    /** The records whose Record Stage just moved off Triage (Void ones are left out). */
    @TestVisible
    static List<Id> leftTriage(List<SObject> rows, Map<Id, SObject> oldMap) {
        List<Id> out = new List<Id>();
        for (SObject r : rows) {
            SObject o = oldMap == null ? null : oldMap.get(r.Id);
            if (o == null) { continue; }
            String was = (String) o.get('compliancequest__Record_Stage__c'), now = (String) r.get('compliancequest__Record_Stage__c');
            if (was == STAGE_TRIAGE && now != STAGE_TRIAGE && (String) r.get('compliancequest__Status__c') != 'Void') { out.add(r.Id); }
        }
        return out;
    }

    /** Called by the triggers after update. Queues one job for the records that left triage in this save. */
    public static Integer afterUpdate(List<SObject> rows, Map<Id, SObject> oldMap) {
        List<Id> left = leftTriage(rows, oldMap);
        if (left.isEmpty() || Limits.getQueueableJobs() >= Limits.getLimitQueueableJobs()) { return 0; }
        try { System.enqueueJob(new CqQualityScoreJob(left)); } catch (Exception e) { return 0; }
        return left.size();
    }
}
