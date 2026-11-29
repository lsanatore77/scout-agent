/**
 * CqStaleDispositions: a Draft disposition left on an NC that has moved past Disposition / Investigate is voided
 * (Lou, 29 Nov: NC-000197's Draft "Scrap" stayed in Needs You and Assigned to You though CQ no longer completes it).
 *
 * Only Draft: an Open or In Approval disposition is real work, and it holds the close (Implement shows it with CQ's
 * Reopen Investigation). The void is CQ's own (Activity Code disposition_void), run after the stage change in a
 * Queueable so it never adds to or breaks CQ's own save. Nothing is deleted.
 */
public with sharing class CqStaleDispositions {
    public static final String VOID_CODE = 'disposition_void';
    static final Set<String> PAST = new Set<String>{ 'Implement', 'Verification', 'Closed' };

    /** From the NC trigger: the NCs that just moved past Disposition / Investigate. */
    public static void afterUpdate(List<compliancequest__SQX_Nonconformance__c> rows, Map<Id, compliancequest__SQX_Nonconformance__c> old) {
        Set<Id> moved = new Set<Id>();
        for (compliancequest__SQX_Nonconformance__c n : rows) {
            compliancequest__SQX_Nonconformance__c was = old == null ? null : old.get(n.Id);
            if (PAST.contains(n.compliancequest__Record_Stage__c) && (was == null || !PAST.contains(was.compliancequest__Record_Stage__c))) { moved.add(n.Id); }
        }
        if (moved.isEmpty()) { return; }
        try {
            if (Limits.getQueueableJobs() < Limits.getLimitQueueableJobs() && !System.isBatch() && !System.isFuture()) {
                System.enqueueJob(new Later(moved));
            } else {
                voidDrafts(moved);
            }
        } catch (Exception e) { /* never stop CQ's own save; the draft stays and can be voided by hand */ }
    }

    /** Voids the Draft dispositions on these NCs; returns how many CQ voided. */
    public static Integer voidDrafts(Set<Id> ncIds) {
        List<compliancequest__SQX_Disposition__c> drafts = new List<compliancequest__SQX_Disposition__c>();
        for (compliancequest__SQX_Disposition__c d : [SELECT Id FROM compliancequest__SQX_Disposition__c
                WHERE compliancequest__SQX_Nonconformance__c IN :ncIds AND compliancequest__Status__c = 'Draft' WITH SYSTEM_MODE LIMIT 200]) {
            drafts.add(new compliancequest__SQX_Disposition__c(Id = d.Id, compliancequest__Activity_Code__c = VOID_CODE));
        }
        if (drafts.isEmpty()) { return 0; }
        Integer n = 0;
        for (Database.SaveResult r : Database.update(drafts, false, AccessLevel.SYSTEM_MODE)) { if (r.isSuccess()) { n++; } }
        return n;
    }

    public class Later implements Queueable {
        Set<Id> ncIds;
        public Later(Set<Id> ncIds) { this.ncIds = ncIds; }
        public void execute(QueueableContext ctx) { voidDrafts(ncIds); }
    }
}
