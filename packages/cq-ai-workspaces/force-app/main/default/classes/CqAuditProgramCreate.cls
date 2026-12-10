/**
 * Create an Audit Program (Lou, 8 Dec 2026; mockup "Audit Program Mockup", board Create an Audit Program): the popup behind
 * the + on the Audit Programs card on Quality Home, in place of Salesforce's New page. CQ's own program record with its
 * title, year, location, optional division / business unit / region / site, and objective; the checklists its audits use
 * (Audit Program Scope rows, each with an optional suggested auditor, Assigned_Auditor__c); and its approvers, either
 * picked in order (Audit Program Approval rows, step 1 to 5) or an approval matrix of CQ's Audit Program kind. The program
 * is saved in Draft; its audits are added from the program afterwards.
 */
public with sharing class CqAuditProgramCreate {

    public static final Integer MAX_APPROVERS = 5;

    public class Option {
        @AuraEnabled public String value; @AuraEnabled public String label;
        Option(String value, String label) { this.value = value; this.label = label; }
    }
    public class Checklist {
        @AuraEnabled public Id id; @AuraEnabled public String docNumber; @AuraEnabled public String title;
    }
    public class Options {
        @AuraEnabled public List<Option> years = new List<Option>();
        @AuraEnabled public String thisYear;
        @AuraEnabled public List<Option> locations = new List<Option>();
        @AuraEnabled public List<Option> divisions = new List<Option>();
        @AuraEnabled public List<Option> businessUnits = new List<Option>();
        @AuraEnabled public List<Option> regions = new List<Option>();
        @AuraEnabled public List<Option> sites = new List<Option>();
        @AuraEnabled public List<Checklist> checklists = new List<Checklist>();   // every released audit checklist
        @AuraEnabled public List<Option> people = new List<Option>();
        @AuraEnabled public List<Option> matrices = new List<Option>();            // approval matrices for audit programs
        @AuraEnabled public Id me;
    }
    public class Created {
        @AuraEnabled public Id id; @AuraEnabled public String name;
    }

    @AuraEnabled
    public static Options options() {
        Options o = new Options();
        o.me = UserInfo.getUserId();
        o.years = picklist(compliancequest__SQX_Audit_Program__c.compliancequest__Audit_Program_Year__c);
        String y = String.valueOf(Date.today().year());
        for (Option x : o.years) { if (x.value == y) { o.thisYear = y; } }
        o.divisions = picklist(compliancequest__SQX_Audit_Program__c.compliancequest__Org_Division__c);
        o.businessUnits = picklist(compliancequest__SQX_Audit_Program__c.compliancequest__Org_Business_Unit__c);
        o.regions = picklist(compliancequest__SQX_Audit_Program__c.compliancequest__Org_Region__c);
        o.sites = picklist(compliancequest__SQX_Audit_Program__c.compliancequest__Org_Site__c);
        for (compliancequest__SQX_Location__c l : [SELECT Id, Name FROM compliancequest__SQX_Location__c ORDER BY Name LIMIT 200]) {
            o.locations.add(new Option(l.Id, l.Name));
        }
        Schema.RecordTypeInfo criteriaRt = compliancequest__SQX_Controlled_Document__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName().get('Audit_Criteria');
        Id criteriaRtId = criteriaRt == null ? null : criteriaRt.getRecordTypeId();
        for (compliancequest__SQX_Controlled_Document__c d : [SELECT Id, compliancequest__Document_Number__c, compliancequest__Title__c
                                                              FROM compliancequest__SQX_Controlled_Document__c
                                                              WHERE RecordTypeId = :criteriaRtId AND compliancequest__Document_Status__c = 'Current'
                                                              ORDER BY compliancequest__Document_Number__c LIMIT 200]) {
            Checklist c = new Checklist();
            c.id = d.Id; c.docNumber = d.compliancequest__Document_Number__c; c.title = d.compliancequest__Title__c;
            o.checklists.add(c);
        }
        // dynamic: this org's Apex compiler does not see User.IsActive in static SOQL (same as CqAuditCreate)
        for (SObject u : Database.query('SELECT Id, Name FROM User WHERE IsActive = true AND UserType = \'Standard\' ORDER BY Name LIMIT 300')) {
            o.people.add(new Option((String) u.get('Id'), (String) u.get('Name')));
        }
        // the record type from the describe: this org's Apex compiler does not see RecordType.DeveloperName in static SOQL
        Schema.RecordTypeInfo matrixRt = compliancequest__SQX_Approval_Matrix__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName().get('Audit_Program');
        if (matrixRt != null) {
            Id matrixRtId = matrixRt.getRecordTypeId();
            for (compliancequest__SQX_Approval_Matrix__c m : [SELECT Id, Name FROM compliancequest__SQX_Approval_Matrix__c
                                                              WHERE RecordTypeId = :matrixRtId ORDER BY Name LIMIT 50]) {
                o.matrices.add(new Option(m.Id, m.Name));
            }
        }
        return o;
    }

    static List<Option> picklist(Schema.SObjectField f) {
        List<Option> out = new List<Option>();
        for (Schema.PicklistEntry e : f.getDescribe().getPicklistValues()) {
            if (e.isActive()) { out.add(new Option(e.getValue(), e.getLabel())); }
        }
        return out;
    }

    /**
     * payload: title, year, locationId, division, businessUnit, region, site, objective,
     * checklists: [{ id, auditorId (blank = the audit's lead auditor) }], matrixId, approvers: [userId, ...] in step order.
     */
    @AuraEnabled
    public static Created create(String payload) {
        Map<String, Object> p = (Map<String, Object>) JSON.deserializeUntyped(payload);
        String title = str(p.get('title'));
        String year = str(p.get('year'));
        Id matrixId = idOf(p.get('matrixId'));
        List<String> missing = new List<String>();
        if (String.isBlank(title)) { missing.add('Title'); }
        if (String.isBlank(year)) { missing.add('Year'); }

        // the checklists its audits use, each once
        List<compliancequest__SQX_Audit_Program_Scope__c> scope = new List<compliancequest__SQX_Audit_Program_Scope__c>();
        Set<Id> seen = new Set<Id>();
        for (Object x : items(p.get('checklists'))) {
            Map<String, Object> m = (Map<String, Object>) x;
            Id docId = idOf(m.get('id'));
            if (docId == null || seen.contains(docId)) { continue; }
            seen.add(docId);
            scope.add(new compliancequest__SQX_Audit_Program_Scope__c(compliancequest__SQX_Audit_Criteria_Document__c = docId,
                Assigned_Auditor__c = idOf(m.get('auditorId'))));
        }
        if (scope.isEmpty()) { missing.add('at least one checklist'); }

        // approvers in order, each once; or a matrix
        List<Id> approvers = new List<Id>();
        for (Object x : items(p.get('approvers'))) {
            Id u = idOf(x);
            if (u != null && !approvers.contains(u)) { approvers.add(u); }
        }
        if (matrixId == null && approvers.isEmpty()) { missing.add('an approver'); }
        if (!missing.isEmpty()) { throw new AuraHandledException('Fill in ' + String.join(missing, ', ') + '.'); }
        if (approvers.size() > MAX_APPROVERS) { throw new AuraHandledException('A program has at most ' + MAX_APPROVERS + ' approvers.'); }

        compliancequest__SQX_Audit_Program__c g = new compliancequest__SQX_Audit_Program__c(
            compliancequest__Title__c = title.left(120),
            compliancequest__Audit_Program_Year__c = year,
            compliancequest__SQX_Location__c = idOf(p.get('locationId')),
            compliancequest__Objective__c = str(p.get('objective')),
            compliancequest__SQX_Approval_Matrix__c = matrixId);
        if (String.isNotBlank(str(p.get('division')))) { g.compliancequest__Org_Division__c = str(p.get('division')); }
        if (String.isNotBlank(str(p.get('businessUnit')))) { g.compliancequest__Org_Business_Unit__c = str(p.get('businessUnit')); }
        if (String.isNotBlank(str(p.get('region')))) { g.compliancequest__Org_Region__c = str(p.get('region')); }
        if (String.isNotBlank(str(p.get('site')))) { g.compliancequest__Org_Site__c = str(p.get('site')); }

        Savepoint sp = Database.setSavepoint();
        try {
            insert g;
            for (compliancequest__SQX_Audit_Program_Scope__c s : scope) { s.compliancequest__SQX_Audit_Program__c = g.Id; }
            insert scope;
            if (matrixId == null) {
                List<compliancequest__SQX_Audit_Program_Approval__c> rows = new List<compliancequest__SQX_Audit_Program_Approval__c>();
                Integer step = 0;
                for (Id u : approvers) {
                    rows.add(new compliancequest__SQX_Audit_Program_Approval__c(compliancequest__SQX_Audit_Program__c = g.Id,
                        compliancequest__Step__c = ++step, compliancequest__SQX_User__c = u, compliancequest__User_Queue__c = u));
                }
                insert rows;
            }
        } catch (DmlException e) {
            Database.rollback(sp);
            throw new AuraHandledException(e.getDmlMessage(0));
        }
        Created c = new Created();
        c.id = g.Id;
        c.name = [SELECT Name FROM compliancequest__SQX_Audit_Program__c WHERE Id = :g.Id].Name;
        return c;
    }

    static List<Object> items(Object o) { return o == null ? new List<Object>() : (List<Object>) o; }
    static String str(Object o) { return o == null ? null : String.valueOf(o).trim(); }
    static Id idOf(Object o) {
        String s = str(o);
        if (String.isBlank(s)) { return null; }
        try { return Id.valueOf(s); } catch (Exception e) { return null; }
    }
}
