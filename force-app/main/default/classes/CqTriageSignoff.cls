/**
 * Waiting for Your Triage Sign-off (Lou, 8 Dec 2026): the Quality Home card under Waiting for Your Approval. Only the
 * complaints the person owns in Triage whose triage work is done, so all that is left is their sign-off: Finish Triage,
 * signed when CQ's policy asks (CqComplaintTriage.finish, CQ's action takeownershipandinitiate). Done means what Finish
 * Triage checks: nothing CQ still needs (CqComplaintTriage.gaps), decided as a Complaint with its type, the first
 * reportability call made, and Field Action Review decided when it is on. Oldest first. Complaints still being triaged are
 * in the Inbox (My Records, Triage), and those nobody has taken in Waiting for Triage.
 */
public with sharing class CqTriageSignoff {
    public class Item {
        @AuraEnabled public Id id;
        @AuraEnabled public String name;
        @AuraEnabled public String title;
        @AuraEnabled public String part;
        @AuraEnabled public Datetime since;   // when the complaint was created
    }

    @AuraEnabled
    public static List<Item> mine() {
        List<Item> out = new List<Item>();
        Boolean faOn = CqTriageController.reviewOn() == true;
        for (compliancequest__SQX_Complaint__c c : [SELECT Id, Name, CreatedDate, compliancequest__SQX_Part__r.Name, compliancequest__Record_Stage__c,
                    compliancequest__Complaint_Title__c, compliancequest__Description__c, compliancequest__SQX_Part__c,
                    compliancequest__Occurrence_Date__c, compliancequest__Aware_Date__c, compliancequest__Reported_Date__c,
                    compliancequest__Complaint_Quantity__c, compliancequest__Requested_Action__c, compliancequest__Country_of_Origin__c,
                    compliancequest__Resolution__c, compliancequest__Complaint_Record_Type__c, Triage_Reportability__c, Field_Action_Review__c
                FROM compliancequest__SQX_Complaint__c
                WHERE OwnerId = :UserInfo.getUserId() AND compliancequest__Record_Stage__c = 'Triage'
                ORDER BY CreatedDate LIMIT 200]) {
            if (!ready(c, faOn)) { continue; }
            Item i = new Item();
            i.id = c.Id; i.name = c.Name; i.title = c.compliancequest__Complaint_Title__c;
            i.part = c.compliancequest__SQX_Part__r?.Name; i.since = c.CreatedDate;
            out.add(i);
        }
        return out;
    }

    /** Everything Finish Triage checks before it signs is done: the same check as the button (CqComplaintTriage.blocker). */
    @TestVisible
    static Boolean ready(compliancequest__SQX_Complaint__c c, Boolean faOn) {
        return CqComplaintTriage.blocker(c, faOn) == null;
    }
}
