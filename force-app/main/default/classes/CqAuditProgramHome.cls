/**
 * The Audit Programs card on Quality Home (Lou, 7 Dec 2026): the Draft and Active audit programs, newest year first,
 * each with how many audits it holds and how many are still open. Our own program page comes later (mockup "Audit
 * Program Mockup", board Main); until then the card opens CQ's program pages.
 */
public with sharing class CqAuditProgramHome {
    public class Program {
        @AuraEnabled public Id id; @AuraEnabled public String name; @AuraEnabled public String title;
        @AuraEnabled public String status; @AuraEnabled public String year;
        @AuraEnabled public Integer audits = 0; @AuraEnabled public Integer open = 0;
    }
    public class Card {
        @AuraEnabled public Integer active = 0;
        @AuraEnabled public List<Program> programs = new List<Program>();
    }

    @AuraEnabled
    public static Card load() {
        Card c = new Card();
        Map<Id, Program> byId = new Map<Id, Program>();
        for (compliancequest__SQX_Audit_Program__c p : [SELECT Id, Name, compliancequest__Title__c, compliancequest__Status__c, compliancequest__Audit_Program_Year__c
                                                        FROM compliancequest__SQX_Audit_Program__c
                                                        WHERE compliancequest__Status__c IN ('Draft', 'Active')
                                                        ORDER BY compliancequest__Audit_Program_Year__c DESC, Name LIMIT 50]) {
            Program g = new Program();
            g.id = p.Id; g.name = p.Name; g.title = p.compliancequest__Title__c; g.status = p.compliancequest__Status__c;
            g.year = p.compliancequest__Audit_Program_Year__c;
            byId.put(p.Id, g); c.programs.add(g);
            if (p.compliancequest__Status__c == 'Active') { c.active++; }
        }
        if (!byId.isEmpty()) {
            for (compliancequest__SQX_Audit__c a : [SELECT compliancequest__SQX_Audit_Program__c, compliancequest__Status__c FROM compliancequest__SQX_Audit__c
                                                    WHERE compliancequest__SQX_Audit_Program__c IN :byId.keySet() LIMIT 5000]) {
                Program g = byId.get(a.compliancequest__SQX_Audit_Program__c);
                g.audits++;
                if (a.compliancequest__Status__c != 'Closed' && a.compliancequest__Status__c != 'Void') { g.open++; }
            }
        }
        return c;
    }
}
