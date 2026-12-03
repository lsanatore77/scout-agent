/**
 * CqDocNew: the New Document screen (c-cq-doc-new), step 1 of document control (Lou, 3 Dec 2026: "before we talk about
 * revisions, we have to be able to create a document").
 *
 * create() makes a Controlled Document (record type Controlled Document) as a Draft. CQ itself sets revision 001, the name
 * Number[001], the 365-day review interval and Secondary Content Disabled when it is given a document number, so the screen
 * always gives one (CQ refuses a blank number: it matches an existing draft). The number is suggested from the category
 * (POL-000001 style) and can be changed. The file (PDF or Word .docx, required, as the Controlled Document Agent takes) comes
 * with the details and is attached in the same transaction, so a draft never exists without it (Lou, 3 Dec 2026). Like CQ's own
 * screen it sets the document's Draft and Release Library (CQ's default libraries) and puts the file in the Draft library.
 * The document's Content Reference points at it, as the documents already in the org do.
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

    /** Largest file taken here (bytes): the Word reader the agent uses stops at 4 MB, so does this. */
    public static final Integer MAX_BYTES = 4 * 1024 * 1024;

    /** The file type from its name: pdf or docx are taken, the older .doc gets its own message. */
    static void checkFile(String fileName, String fileBase64) {
        if (String.isBlank(fileName) || String.isBlank(fileBase64)) { throw new AuraHandledException('Add the document\'s file. A new document needs its PDF or Word (.docx) file.'); }
        String n = fileName.trim().toLowerCase();
        if (n.endsWith('.doc')) { throw new AuraHandledException(fileName + ' is an older Word file (.doc). Open it in Word, save it as .docx, and add that.'); }
        if (!n.endsWith('.pdf') && !n.endsWith('.docx')) { throw new AuraHandledException(fileName + ' is not a PDF or a Word (.docx) file. Add a PDF or a .docx file.'); }
        if (fileBase64.length() > MAX_BYTES * 4 / 3 + 8) { throw new AuraHandledException(fileName + ' is larger than 4 MB. Add a smaller file.'); }
    }

    /** CQ's own default library for controlled documents (Draft or Release), by the names in its CQ Default Library setting. Null if not set up. */
    static Id library(Boolean draft) {
        for (compliancequest__CQ_Default_Library__mdt m : [
                SELECT compliancequest__Draft_Library__c, compliancequest__Release_Library__c FROM compliancequest__CQ_Default_Library__mdt
                WHERE DeveloperName = 'CQ_Controlled_Document_Default_Library' LIMIT 1]) {
            String n = draft ? m.compliancequest__Draft_Library__c : m.compliancequest__Release_Library__c;
            for (ContentWorkspace w : [SELECT Id FROM ContentWorkspace WHERE Name = :n LIMIT 1]) { return w.Id; }
        }
        return null;
    }

    /** Makes the draft and attaches its file in one step: if either fails, neither is kept. */
    @AuraEnabled
    public static Made create(String title, String category, String documentNumber, String description, Decimal reviewIntervalDays, Id approvalMatrixId,
                              String fileName, String fileBase64) {
        if (String.isBlank(title)) { throw new AuraHandledException('Give the document a title.'); }
        checkFile(fileName, fileBase64);
        Savepoint sp = Database.setSavepoint();
        try { return make(title, category, documentNumber, description, reviewIntervalDays, approvalMatrixId, fileName, fileBase64); }
        catch (Exception e) {
            Database.rollback(sp);
            if (e instanceof AuraHandledException) { throw e; }
            throw new AuraHandledException(e.getMessage());
        }
    }

    static Made make(String title, String category, String documentNumber, String description, Decimal reviewIntervalDays, Id approvalMatrixId,
                     String fileName, String fileBase64) {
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
        Id draftLib = library(true); Id releaseLib = library(false);
        d.compliancequest__Draft_Vault__c = draftLib; d.compliancequest__Release_Vault__c = releaseLib;
        if (reviewIntervalDays != null && reviewIntervalDays > 0) { d.compliancequest__Review_Interval__c = reviewIntervalDays; }
        try { insert as user d; }
        catch (DmlException e) { throw new AuraHandledException(e.getDmlMessage(0)); }
        ContentVersion cv = new ContentVersion(Title = fileName.substringBeforeLast('.'), PathOnClient = fileName, VersionData = EncodingUtil.base64Decode(fileBase64),
            FirstPublishLocationId = draftLib != null ? draftLib : d.Id);
        try { insert as user cv; }
        catch (DmlException e) { throw new AuraHandledException(e.getDmlMessage(0)); }
        Id cdId = [SELECT ContentDocumentId FROM ContentVersion WHERE Id = :cv.Id].ContentDocumentId;
        if (draftLib != null) {
            try { insert as user new ContentDocumentLink(ContentDocumentId = cdId, LinkedEntityId = d.Id, ShareType = 'V'); }
            catch (DmlException e) { throw new AuraHandledException(e.getDmlMessage(0)); }
        }
        try {
            update as user new compliancequest__SQX_Controlled_Document__c(
                Id = d.Id, compliancequest__Content_Reference__c = cdId, compliancequest__Primary_Content_Check_In_Method__c = 'Manual');
        } catch (DmlException e) { throw new AuraHandledException(e.getDmlMessage(0)); }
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
