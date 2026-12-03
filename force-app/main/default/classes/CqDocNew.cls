/**
 * CqDocNew: the New Document screen (c-cq-doc-new), step 1 of document control (Lou, 3 Dec 2026: "before we talk about
 * revisions, we have to be able to create a document").
 *
 * create() makes a Controlled Document (record type Controlled Document) as a Draft. CQ itself sets revision 001, the name
 * Number[001], the 365-day review interval and Secondary Content Disabled when it is given a document number, so the screen
 * always gives one (CQ refuses a blank number: it matches an existing draft). The number is suggested from the category
 * (POL-000001 style) and can be changed. The file is attached after the record exists (the upload needs a record to
 * belong to): attachFile() points the document's Content Reference at it, as the documents already in the org do.
 * Nothing here releases, approves or signs anything.
 */
public with sharing class CqDocNew {
    /** Number prefixes by category: the pattern the org's documents already use (POL-000001, PROC-000004, WI-000001). */
    static final Map<String, String> PREFIX = new Map<String, String>{
        'Policy' => 'POL', 'Procedure' => 'PROC', 'Work Instruction' => 'WI', 'Specification' => 'SPEC', 'Report' => 'RPT'
    };
    static final String DEFAULT_PREFIX = 'DOC';

    public class Option { @AuraEnabled public String value; @AuraEnabled public String label; }
    public class Setup {
        @AuraEnabled public List<Option> categories = new List<Option>();
        @AuraEnabled public List<Option> matrices = new List<Option>();
        @AuraEnabled public String author;
    }
    public class Made { @AuraEnabled public Id id; @AuraEnabled public String name; @AuraEnabled public String documentNumber; @AuraEnabled public String revision; }

    @AuraEnabled
    public static Setup getSetup() {
        Setup s = new Setup();
        s.author = UserInfo.getName();
        for (Schema.PicklistEntry p : compliancequest__SQX_Controlled_Document__c.compliancequest__Document_Category__c.getDescribe().getPicklistValues()) {
            if (!p.isActive()) { continue; }
            Option o = new Option(); o.value = p.getValue(); o.label = p.getLabel(); s.categories.add(o);
        }
        for (compliancequest__SQX_Approval_Matrix__c m : [SELECT Id, Name FROM compliancequest__SQX_Approval_Matrix__c ORDER BY Name LIMIT 100]) {
            Option o = new Option(); o.value = m.Id; o.label = m.Name; s.matrices.add(o);
        }
        return s;
    }

    public static String prefixOf(String category) {
        return category != null && PREFIX.containsKey(category) ? PREFIX.get(category) : DEFAULT_PREFIX;
    }

    /** The next free number for a category: its prefix, a dash, six digits, one more than the highest in use. */
    @AuraEnabled
    public static String nextNumber(String category) {
        String pre = prefixOf(category);
        Pattern pat = Pattern.compile('^' + pre + '-(\\d{6})$');
        Integer top = 0;
        for (compliancequest__SQX_Controlled_Document__c d : [
                SELECT compliancequest__Document_Number__c FROM compliancequest__SQX_Controlled_Document__c
                WHERE compliancequest__Document_Number__c LIKE :(pre + '-%') ORDER BY compliancequest__Document_Number__c DESC LIMIT 200]) {
            Matcher m = pat.matcher(d.compliancequest__Document_Number__c == null ? '' : d.compliancequest__Document_Number__c);
            if (m.matches()) { top = Math.max(top, Integer.valueOf(m.group(1))); }
        }
        return pre + '-' + String.valueOf(top + 1).leftPad(6, '0');
    }

    @AuraEnabled
    public static Made create(String title, String category, String documentNumber, String description, Decimal reviewIntervalDays, Id approvalMatrixId) {
        if (String.isBlank(title)) { throw new AuraHandledException('Give the document a title.'); }
        String num = String.isBlank(documentNumber) ? nextNumber(category) : documentNumber.trim();
        if (num.length() > 80) { throw new AuraHandledException('The document number is too long.'); }
        if ([SELECT COUNT() FROM compliancequest__SQX_Controlled_Document__c WHERE compliancequest__Document_Number__c = :num] > 0) {
            throw new AuraHandledException(num + ' is already used. Choose another number, or revise that document instead.');
        }
        Schema.RecordTypeInfo rt = Schema.SObjectType.compliancequest__SQX_Controlled_Document__c.getRecordTypeInfosByName().get('Controlled Document');
        compliancequest__SQX_Controlled_Document__c d = new compliancequest__SQX_Controlled_Document__c(
            compliancequest__Title__c = title.trim().left(255),
            compliancequest__Document_Number__c = num,
            compliancequest__Document_Category__c = String.isBlank(category) ? null : category,
            compliancequest__Description__c = String.isBlank(description) ? null : description.left(32768),
            compliancequest__SQX_Approval_Matrix__c = approvalMatrixId);
        if (rt != null) { d.RecordTypeId = rt.getRecordTypeId(); }
        if (reviewIntervalDays != null && reviewIntervalDays > 0) { d.compliancequest__Review_Interval__c = reviewIntervalDays; }
        try { insert as user d; }
        catch (DmlException e) { throw new AuraHandledException(e.getDmlMessage(0)); }
        compliancequest__SQX_Controlled_Document__c r = [
            SELECT Id, Name, compliancequest__Document_Number__c, compliancequest__Revision__c
            FROM compliancequest__SQX_Controlled_Document__c WHERE Id = :d.Id];
        Made m = new Made();
        m.id = r.Id; m.name = r.Name; m.documentNumber = r.compliancequest__Document_Number__c; m.revision = r.compliancequest__Revision__c;
        return m;
    }

    /** Points the draft at the file just uploaded to it (the upload links the file to the record). Drafts only. */
    @AuraEnabled
    public static void attachFile(Id documentId, Id contentDocumentId) {
        compliancequest__SQX_Controlled_Document__c d = [
            SELECT Id, compliancequest__Document_Status__c FROM compliancequest__SQX_Controlled_Document__c WHERE Id = :documentId];
        if (d.compliancequest__Document_Status__c != 'Draft') { throw new AuraHandledException('A file can only be added while the document is a draft.'); }
        if ([SELECT COUNT() FROM ContentDocumentLink WHERE LinkedEntityId = :documentId AND ContentDocumentId = :contentDocumentId] == 0) {
            throw new AuraHandledException('That file is not on this document.');
        }
        try {
            update as user new compliancequest__SQX_Controlled_Document__c(
                Id = documentId, compliancequest__Content_Reference__c = contentDocumentId, compliancequest__Primary_Content_Check_In_Method__c = 'Manual');
        } catch (DmlException e) { throw new AuraHandledException(e.getDmlMessage(0)); }
    }
}
