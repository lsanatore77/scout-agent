/**
 * The Field Action reviews waiting on the person, for the Inbox's Field Actions process (Lou, 6 Dec 2026: one Inbox for
 * everything). Same rule as the Quality Home card (CqQmHome): reviews where the person is the reviewer and the review is still open.
 */
public with sharing class CqFaInbox {
    public class Row {
        @AuraEnabled public Id id; @AuraEnabled public String name; @AuraEnabled public String title;
        @AuraEnabled public String part; @AuraEnabled public String status; @AuraEnabled public String risk;
        @AuraEnabled public String step; @AuraEnabled public Date due; @AuraEnabled public Boolean overdue = false;
        @AuraEnabled public Integer daysOpen;
    }

    @AuraEnabled
    public static List<Row> load() {
        List<Row> out = new List<Row>();
        if (!Schema.sObjectType.Field_Action_Review__c.isAccessible()) { return out; }
        for (Field_Action_Review__c r : [SELECT Id, Name, Title__c, Proposed_Title__c, Part__r.Name, Status__c, Risk_Level__c, Review_Step__c,
                                                Due_Date__c, Overdue__c, Days_Open__c
                                         FROM Field_Action_Review__c
                                         WHERE Reviewer__c = :UserInfo.getUserId() AND Status__c IN ('New', 'In Review', 'Escalated', 'With Committee')
                                         ORDER BY Due_Date__c ASC NULLS LAST, CreatedDate ASC LIMIT 200]) {
            Row w = new Row();
            w.id = r.Id; w.name = r.Name; w.title = String.isNotBlank(r.Title__c) ? r.Title__c : r.Proposed_Title__c;
            w.part = r.Part__r == null ? null : r.Part__r.Name; w.status = r.Status__c; w.risk = r.Risk_Level__c;
            w.step = r.Review_Step__c; w.due = r.Due_Date__c; w.overdue = r.Overdue__c == true;
            w.daysOpen = r.Days_Open__c == null ? null : Integer.valueOf(r.Days_Open__c);
            out.add(w);
        }
        return out;
    }
}
