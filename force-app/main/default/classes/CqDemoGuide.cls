/**
 * CQ.AI Demo Guide (Lou, 8 Dec 2026): a page for people who demo CQ. Each use case names its record by number (COM-…, NC-…),
 * so the same page works in any org; this finds each one here, with its stage now, so the page can open it at the right
 * step and warn when a record has moved on since the demo was set up. Proof of concept: the use cases are listed in the
 * page itself for now; per org they would move to a list an admin keeps.
 */
public with sharing class CqDemoGuide {
    public class Found {
        @AuraEnabled public String name; @AuraEnabled public Id id; @AuraEnabled public String stage; @AuraEnabled public String title;
    }

    @AuraEnabled(cacheable=false)
    public static List<Found> find(List<String> names) {
        List<Found> out = new List<Found>();
        if (names == null || names.isEmpty()) { return out; }
        Set<String> want = new Set<String>(names);
        for (compliancequest__SQX_Complaint__c c : [SELECT Id, Name, compliancequest__Record_Stage__c, compliancequest__Status__c, compliancequest__Complaint_Title__c
                FROM compliancequest__SQX_Complaint__c WHERE Name IN :want]) {
            out.add(found(c.Name, c.Id, c.compliancequest__Status__c == 'Closed' ? 'Closed' : c.compliancequest__Record_Stage__c, c.compliancequest__Complaint_Title__c));
        }
        for (compliancequest__SQX_Nonconformance__c n : [SELECT Id, Name, compliancequest__Record_Stage__c, compliancequest__Status__c, compliancequest__NC_Title__c
                FROM compliancequest__SQX_Nonconformance__c WHERE Name IN :want]) {
            out.add(found(n.Name, n.Id, n.compliancequest__Status__c == 'Closed' ? 'Closed' : n.compliancequest__Record_Stage__c, n.compliancequest__NC_Title__c));
        }
        return out;
    }

    static Found found(String name, Id id, String stage, String title) {
        Found f = new Found(); f.name = name; f.id = id; f.stage = stage; f.title = title; return f;
    }
}
