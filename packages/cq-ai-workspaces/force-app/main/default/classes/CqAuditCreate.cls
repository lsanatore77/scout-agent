/**
 * Create an Audit (Lou, 7 Dec 2026; mockup "Audit Program Mockup", board Create an Audit): the popup behind the + on the
 * Audits card on Quality Home. The person picks a program (or none, for a one-off audit), Internal or Supplier, the details
 * CQ's audit needs, and the checklists the audit gets, each with its auditor (one auditor per checklist; the same person
 * can hold several). The audit is CQ's own record; each checklist is an Audit Checklist Assignment.
 * The audit is saved with CQ's Copy Checklist set, so CQ does not copy every checklist on the program when the audit
 * starts: the audit gets only the picked checklists (that copy is the next step of the build).
 */
public with sharing class CqAuditCreate {

    public class Option {
        @AuraEnabled public String value; @AuraEnabled public String label; @AuraEnabled public String sub;
        Option(String value, String label, String sub) { this.value = value; this.label = label; this.sub = sub; }
    }
    public class Program {
        @AuraEnabled public Id id; @AuraEnabled public String name; @AuraEnabled public String title; @AuraEnabled public String status;
        @AuraEnabled public List<Checklist> checklists = new List<Checklist>();
    }
    public class Checklist {
        @AuraEnabled public Id id; @AuraEnabled public String docNumber; @AuraEnabled public String title;
        @AuraEnabled public Id auditorId;              // the program's suggested auditor for it, if any
    }
    public class Options {
        @AuraEnabled public List<Program> programs = new List<Program>();
        @AuraEnabled public List<Checklist> checklists = new List<Checklist>();   // every released audit checklist
        @AuraEnabled public List<Option> people = new List<Option>();
        @AuraEnabled public List<Option> locations = new List<Option>();
        @AuraEnabled public List<Option> suppliers = new List<Option>();
        @AuraEnabled public List<Option> categories = new List<Option>();
        @AuraEnabled public List<Option> formats = new List<Option>();
        @AuraEnabled public List<Option> divisions = new List<Option>();
        @AuraEnabled public Id me;
    }
    public class Created {
        @AuraEnabled public Id id; @AuraEnabled public String name;
    }

    @AuraEnabled
    public static Options options() {
        Options o = new Options();
        o.me = UserInfo.getUserId();
        Map<Id, Program> byId = new Map<Id, Program>();
        for (compliancequest__SQX_Audit_Program__c p : [SELECT Id, Name, compliancequest__Title__c, compliancequest__Status__c
                                                        FROM compliancequest__SQX_Audit_Program__c
                                                        WHERE compliancequest__Status__c IN ('Draft', 'Active')
                                                        ORDER BY compliancequest__Audit_Program_Year__c DESC, Name LIMIT 100]) {
            Program g = new Program();
            g.id = p.Id; g.name = p.Name; g.title = p.compliancequest__Title__c; g.status = p.compliancequest__Status__c;
            byId.put(p.Id, g); o.programs.add(g);
        }
        if (!byId.isEmpty()) {
            for (compliancequest__SQX_Audit_Program_Scope__c s : [SELECT compliancequest__SQX_Audit_Program__c, compliancequest__SQX_Audit_Criteria_Document__c,
                                                                     compliancequest__SQX_Audit_Criteria_Document__r.compliancequest__Document_Number__c,
                                                                     compliancequest__SQX_Audit_Criteria_Document__r.compliancequest__Title__c, Assigned_Auditor__c
                                                                  FROM compliancequest__SQX_Audit_Program_Scope__c
                                                                  WHERE compliancequest__SQX_Audit_Program__c IN :byId.keySet()
                                                                  AND compliancequest__SQX_Audit_Criteria_Document__c != null
                                                                  ORDER BY compliancequest__SQX_Audit_Criteria_Document__r.compliancequest__Document_Number__c]) {
                Checklist c = new Checklist();
                c.id = s.compliancequest__SQX_Audit_Criteria_Document__c;
                c.docNumber = s.compliancequest__SQX_Audit_Criteria_Document__r.compliancequest__Document_Number__c;
                c.title = s.compliancequest__SQX_Audit_Criteria_Document__r.compliancequest__Title__c;
                c.auditorId = s.Assigned_Auditor__c;
                byId.get(s.compliancequest__SQX_Audit_Program__c).checklists.add(c);
            }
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
        // dynamic: this org's Apex compiler does not see User.IsActive in static SOQL (same as CqTriageInbox)
        for (SObject u : Database.query('SELECT Id, Name FROM User WHERE IsActive = true AND UserType = \'Standard\' ORDER BY Name LIMIT 300')) {
            o.people.add(new Option((String) u.get('Id'), (String) u.get('Name'), null));
        }
        for (compliancequest__SQX_Location__c l : [SELECT Id, Name FROM compliancequest__SQX_Location__c ORDER BY Name LIMIT 200]) {
            o.locations.add(new Option(l.Id, l.Name, null));
        }
        for (compliancequest__SQX_Supplier__c s : [SELECT Id, Name FROM compliancequest__SQX_Supplier__c ORDER BY Name LIMIT 200]) {
            o.suppliers.add(new Option(s.Id, s.Name, null));
        }
        o.categories = picklist(compliancequest__SQX_Audit__c.compliancequest__Audit_Category__c);
        o.formats = picklist(compliancequest__SQX_Audit__c.compliancequest__Audit_Format__c);
        o.divisions = picklist(compliancequest__SQX_Audit__c.compliancequest__Org_Division__c);
        return o;
    }

    static List<Option> picklist(Schema.SObjectField f) {
        List<Option> out = new List<Option>();
        for (Schema.PicklistEntry e : f.getDescribe().getPicklistValues()) {
            if (e.isActive()) { out.add(new Option(e.getValue(), e.getLabel(), null)); }
        }
        return out;
    }

    /** payload: programId, type (Internal|Supplier), title, category, division, locationId, supplierId, supplierLocation,
     *  format, startDate, endDate (yyyy-mm-dd), leadAuditorId, auditeeContactId, checklists: [{ id, auditorId }]. */
    @AuraEnabled
    public static Created create(String payload) {
        Map<String, Object> p = (Map<String, Object>) JSON.deserializeUntyped(payload);
        String type = str(p.get('type'));
        String title = str(p.get('title'));
        Id programId = idOf(p.get('programId'));
        List<String> missing = new List<String>();
        if (type != 'Internal' && type != 'Supplier') { missing.add('Internal or Supplier'); }
        if (String.isBlank(title)) { missing.add('What is audited'); }
        if (String.isBlank(str(p.get('category')))) { missing.add('Audit Category'); }
        if (type == 'Internal' && String.isBlank(str(p.get('division')))) { missing.add('Division'); }
        if (type == 'Supplier' && idOf(p.get('supplierId')) == null) { missing.add('Supplier'); }
        if (idOf(p.get('leadAuditorId')) == null) { missing.add('Lead Auditor'); }
        if (idOf(p.get('auditeeContactId')) == null) { missing.add('Auditee Contact'); }

        List<Object> picked = p.get('checklists') == null ? new List<Object>() : (List<Object>) p.get('checklists');
        List<Audit_Checklist_Assignment__c> rows = new List<Audit_Checklist_Assignment__c>();
        Set<Id> seen = new Set<Id>();
        Integer order = 0;
        for (Object x : picked) {
            Map<String, Object> m = (Map<String, Object>) x;
            Id docId = idOf(m.get('id'));
            Id auditor = idOf(m.get('auditorId'));
            if (docId == null || seen.contains(docId)) { continue; }
            if (auditor == null) { throw new AuraHandledException('Pick an auditor for every checklist.'); }
            seen.add(docId);
            rows.add(new Audit_Checklist_Assignment__c(Checklist__c = docId, Auditor__c = auditor, Order__c = ++order));
        }
        if (rows.isEmpty()) { missing.add('at least one checklist'); }
        if (!missing.isEmpty()) { throw new AuraHandledException('Fill in ' + String.join(missing, ', ') + '.'); }

        Date startD = dateOf(p.get('startDate'));
        Date endD = dateOf(p.get('endDate'));
        if (startD != null && endD != null && endD < startD) { throw new AuraHandledException('The end date is before the start date.'); }

        if (programId != null) {   // a program's audit takes only that program's checklists
            Set<Id> allowed = new Set<Id>();
            for (compliancequest__SQX_Audit_Program_Scope__c s : [SELECT compliancequest__SQX_Audit_Criteria_Document__c FROM compliancequest__SQX_Audit_Program_Scope__c
                                                                  WHERE compliancequest__SQX_Audit_Program__c = :programId]) {
                allowed.add(s.compliancequest__SQX_Audit_Criteria_Document__c);
            }
            if (!allowed.containsAll(seen)) { throw new AuraHandledException('Pick only checklists from this program.'); }
        }

        Schema.RecordTypeInfo rt = compliancequest__SQX_Audit__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName().get('Standard_Audit');
        compliancequest__SQX_Audit__c a = new compliancequest__SQX_Audit__c(
            compliancequest__Title__c = title.left(255),
            compliancequest__Audit_Type__c = type,
            compliancequest__Audit_Category__c = str(p.get('category')),
            compliancequest__SQX_Lead_Auditor__c = idOf(p.get('leadAuditorId')),
            compliancequest__SQX_Auditee_Contact__c = idOf(p.get('auditeeContactId')),
            compliancequest__SQX_Audit_Program__c = programId,
            compliancequest__Start_Date__c = startD,
            compliancequest__End_Date__c = endD,
            compliancequest__Copy_Checklist__c = true);
        // put by name: CQ's Audit has no record types in a fresh CQ 16 org, so the field is not there to compile against
        if (rt != null) { a.put('RecordTypeId', rt.getRecordTypeId()); }
        if (String.isNotBlank(str(p.get('format')))) { a.compliancequest__Audit_Format__c = str(p.get('format')); }
        if (type == 'Internal') {
            a.compliancequest__Org_Division__c = str(p.get('division'));
            a.compliancequest__SQX_Location__c = idOf(p.get('locationId'));
        } else {
            a.compliancequest__SQX_Supplier__c = idOf(p.get('supplierId'));
            if (String.isNotBlank(str(p.get('supplierLocation')))) { a.compliancequest__Location__c = str(p.get('supplierLocation')).left(80); }
        }

        Savepoint sp = Database.setSavepoint();
        try {
            insert a;
            for (Audit_Checklist_Assignment__c r : rows) { r.Audit__c = a.Id; }
            insert rows;
        } catch (DmlException e) {
            Database.rollback(sp);
            throw new AuraHandledException(e.getDmlMessage(0));
        }
        Created c = new Created();
        c.id = a.Id;
        c.name = [SELECT Name FROM compliancequest__SQX_Audit__c WHERE Id = :a.Id].Name;
        return c;
    }

    static String str(Object o) { return o == null ? null : String.valueOf(o).trim(); }
    static Id idOf(Object o) {
        String s = str(o);
        if (String.isBlank(s)) { return null; }
        try { return Id.valueOf(s); } catch (Exception e) { return null; }
    }
    static Date dateOf(Object o) {
        String s = str(o);
        if (String.isBlank(s)) { return null; }
        try { return Date.valueOf(s); } catch (Exception e) { return null; }
    }
}
