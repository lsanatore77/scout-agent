/**
 * CqComplaintInvNote: what is still open on a complaint when its investigation is done (Lou, 3 Dec).
 * Completing a complaint investigation completes CQ's Investigation task only. The Product History Review task stays open until
 * its review is complete, so the Investigation workspace's done page says so. Read only; an investigation on an NC returns nothing.
 */
public with sharing class CqComplaintInvNote {
    /** A line such as "PHR-000012 is still Draft", or null when the review is complete, there is none, or this is not a complaint. */
    @AuraEnabled
    public static String phrNote(Id investigationId) {
        if (investigationId == null) { return null; }
        Id complaintId;
        for (compliancequest__SQX_Investigation__c i : [
                SELECT compliancequest__SQX_Complaint__c FROM compliancequest__SQX_Investigation__c WHERE Id = :investigationId WITH SYSTEM_MODE]) {
            complaintId = i.compliancequest__SQX_Complaint__c;
        }
        if (complaintId == null) { return null; }
        for (compliancequest__SQX_Product_History_Review__c p : [
                SELECT Name, compliancequest__Status__c FROM compliancequest__SQX_Product_History_Review__c
                WHERE compliancequest__SQX_Complaint__c = :complaintId ORDER BY CreatedDate DESC LIMIT 1]) {
            return note(p.Name, p.compliancequest__Status__c);
        }
        return null;
    }

    @TestVisible
    static String note(String name, String status) {
        if (status == 'Completed' || status == 'Complete' || status == 'Void') { return null; }
        return name + ' is still ' + (String.isBlank(status) ? 'open' : status);
    }
}
