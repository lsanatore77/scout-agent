/**
 * CqDocMatrix: build an approval matrix on the spot (Lou, 3 Dec 2026), from New Document and Revise. It makes the same kind of
 * matrix the template builder makes: a Controlled Document approval matrix with numbered steps, each a person or a job function.
 * The person writing the document cannot be one of the approvers. If anything fails nothing is kept.
 */
public with sharing class CqDocMatrix {
    public class Opt { @AuraEnabled public String id; @AuraEnabled public String name; }
    public class Choices { @AuraEnabled public List<Opt> people = new List<Opt>(); @AuraEnabled public List<Opt> jobFunctions = new List<Opt>(); }
    public class Made { @AuraEnabled public Id value; @AuraEnabled public String label; }
    public class Step { public String userId; public String jobFunctionId; public Decimal days; }

    @AuraEnabled
    public static Choices getChoices() {
        Choices c = new Choices();
        for (compliancequest__SQX_Job_Function__c j : [SELECT Id, Name FROM compliancequest__SQX_Job_Function__c WHERE compliancequest__Active__c = true ORDER BY Name LIMIT 500]) {
            Opt o = new Opt(); o.id = j.Id; o.name = j.Name; c.jobFunctions.add(o);
        }
        Id me = UserInfo.getUserId();
        for (SObject u : Database.query('SELECT Id, Name FROM User WHERE IsActive = true AND UserType = \'Standard\' AND Id != :me ORDER BY Name LIMIT 500')) {
            Opt o = new Opt(); o.id = u.Id; o.name = (String) u.get('Name'); c.people.add(o);
        }
        return c;
    }

    @AuraEnabled
    public static Made create(String name, String stepsJson) {
        if (String.isBlank(name)) { throw err('Name the new approval matrix.'); }
        List<Step> steps = String.isBlank(stepsJson) ? new List<Step>() : (List<Step>) JSON.deserialize(stepsJson, List<Step>.class);
        if (steps.isEmpty()) { throw err('Add at least one approval step.'); }
        for (Step st : steps) {
            if (String.isBlank(st.userId) && String.isBlank(st.jobFunctionId)) { throw err('Each approval step needs a person or a job function.'); }
            if (st.userId == UserInfo.getUserId()) { throw err('The person who writes a document cannot approve it.'); }
        }
        Savepoint sp = Database.setSavepoint();
        try {
            Schema.RecordTypeInfo rt = Schema.SObjectType.compliancequest__SQX_Approval_Matrix__c.getRecordTypeInfosByDeveloperName().get('Controlled_Document');
            Schema.RecordTypeInfo srt = Schema.SObjectType.compliancequest__SQX_Approval_Matrix_Step__c.getRecordTypeInfosByDeveloperName().get('Controlled_Document');
            compliancequest__SQX_Approval_Matrix__c m = new compliancequest__SQX_Approval_Matrix__c(Name = name.trim().left(80));
            if (rt != null) { m.RecordTypeId = rt.getRecordTypeId(); }
            insert m;
            List<compliancequest__SQX_Approval_Matrix_Step__c> rows = new List<compliancequest__SQX_Approval_Matrix_Step__c>();
            Integer i = 1;
            for (Step st : steps) {
                compliancequest__SQX_Approval_Matrix_Step__c r = new compliancequest__SQX_Approval_Matrix_Step__c(compliancequest__SQX_Approval_Matrix__c = m.Id, compliancequest__Step__c = i++,
                    compliancequest__SQX_User__c = String.isBlank(st.userId) ? null : (Id) st.userId,
                    compliancequest__SQX_Job_Function__c = String.isBlank(st.jobFunctionId) ? null : (Id) st.jobFunctionId,
                    compliancequest__Allowed_Days__c = st.days);
                if (srt != null) { r.RecordTypeId = srt.getRecordTypeId(); }
                rows.add(r);
            }
            insert rows;
            Made out = new Made(); out.value = m.Id; out.label = m.Name;
            return out;
        } catch (Exception e) {
            Database.rollback(sp);
            if (e instanceof AuraHandledException) { throw e; }
            throw err(e.getMessage());
        }
    }

    static AuraHandledException err(String m) { AuraHandledException e = new AuraHandledException(m); e.setMessage(m); return e; }
}
