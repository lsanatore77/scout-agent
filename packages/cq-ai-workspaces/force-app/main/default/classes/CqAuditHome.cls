/**
 * The Audits card on Quality Home (Lou, 7 Dec 2026): how many open audits wait on the person, as lead auditor or as the
 * auditor of one of its checklists (Audit Checklist Assignment). Open = not Closed and not Void.
 */
public with sharing class CqAuditHome {
    @AuraEnabled
    public static Integer waitingOnMe() {
        Id me = UserInfo.getUserId();
        Set<Id> ids = new Set<Id>();
        for (compliancequest__SQX_Audit__c a : [SELECT Id FROM compliancequest__SQX_Audit__c
                                                WHERE compliancequest__SQX_Lead_Auditor__c = :me
                                                AND compliancequest__Status__c NOT IN ('Closed', 'Void') LIMIT 2000]) {
            ids.add(a.Id);
        }
        for (Audit_Checklist_Assignment__c r : [SELECT Audit__c FROM Audit_Checklist_Assignment__c
                                                WHERE Auditor__c = :me
                                                AND Audit__r.compliancequest__Status__c NOT IN ('Closed', 'Void') LIMIT 2000]) {
            ids.add(r.Audit__c);
        }
        return ids.size();
    }
}
