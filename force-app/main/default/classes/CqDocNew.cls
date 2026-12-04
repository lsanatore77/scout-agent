/**
 * CqDocNew: the New Document screen (c-cq-doc-new), step 1 of document control (Lou, 3 Dec 2026: "before we talk about
 * revisions, we have to be able to create a document"; "use the Controlled Document Agent as a guide").
 *
 * The file comes first (Lou, 3 Dec 2026). The person adds the PDF or Word (.docx) file, the screen saves it as the person's own
 * private file (inspect), then reads it the way the Controlled Document Agent does and suggests the details (read):
 *   - the text: a Word file is read in Apex, a PDF by Google Vision (GoogleVisionPdfService, as the agent's flow does);
 *   - title, description and category: the agent's AI prompt template first (DocPdfAiSuggestions), then its rules
 *     (DocPdfFieldParser: first line, Purpose section; DocPdfNumbering: the category whose template headings the file has);
 *   - number: the agent's numbering (DocPdfNumbering: the category's prefix and the next free number).
 * create() makes the Controlled Document (record type Controlled Document) as a Draft with that file, in one transaction, and sets
 * the Draft and Release Library like CQ's own create screen. CQ itself sets revision 001, the name Number[001], the 365-day
 * review interval and Secondary Content Disabled when it is given a document number. Nothing here releases, approves or signs.
 */
public with sharing class CqDocNew {
    public class Option { @AuraEnabled public String value; @AuraEnabled public String label; }
    public class Setup {
        @AuraEnabled public List<Option> categories = new List<Option>();
        @AuraEnabled public List<Option> matrices = new List<Option>();
        @AuraEnabled public String author;
    }
    public class Made { @AuraEnabled public Id id; @AuraEnabled public String name; @AuraEnabled public String documentNumber; @AuraEnabled public String revision; @AuraEnabled public String note; @AuraEnabled public Integer readers = 0; }
    public class Staged { @AuraEnabled public Id versionId; @AuraEnabled public String name; @AuraEnabled public String kind; @AuraEnabled public Decimal size; }
    public class Suggestion {
        @AuraEnabled public Boolean read = false;          // the text of the file was read
        @AuraEnabled public Boolean aiUsed = false;        // the AI prompt template gave answers
        @AuraEnabled public String note;                   // plain words when something could not be done
        @AuraEnabled public String title;
        @AuraEnabled public String titleWhy;
        @AuraEnabled public String category;
        @AuraEnabled public String categoryWhy;
        @AuraEnabled public String documentNumber;
        @AuraEnabled public String numberWhy;
        @AuraEnabled public String description;
        @AuraEnabled public String descriptionWhy;
    }

    /** Largest file taken here (bytes): the Word reader the agent uses stops at 4 MB, so does this. */
    public static final Integer MAX_BYTES = 4 * 1024 * 1024;

    @AuraEnabled
    public static Setup getSetup() {
        Setup s = new Setup();
        s.author = UserInfo.getName();
        for (Schema.PicklistEntry p : compliancequest__SQX_Controlled_Document__c.compliancequest__Document_Category__c.getDescribe().getPicklistValues()) {
            if (!p.isActive()) { continue; }
            Option o = new Option(); o.value = p.getValue(); o.label = p.getLabel(); s.categories.add(o);
        }
        // only document approval matrices: a CAPA or Nonconformance matrix has steps that do not fit a document (Lou, 3 Dec 2026)
        Schema.RecordTypeInfo mrt = Schema.SObjectType.compliancequest__SQX_Approval_Matrix__c.getRecordTypeInfosByDeveloperName().get('Controlled_Document');
        Id mrtId = mrt == null ? null : mrt.getRecordTypeId();
        for (compliancequest__SQX_Approval_Matrix__c m : [SELECT Id, Name FROM compliancequest__SQX_Approval_Matrix__c WHERE RecordTypeId = :mrtId ORDER BY Name LIMIT 100]) {
            Option o = new Option(); o.value = m.Id; o.label = m.Name; s.matrices.add(o);
        }
        return s;
    }

    /** The agent's number prefix for a category (its Category Templates line, else its initials). */
    public static String prefixOf(String category) { return DocPdfNumbering.prefixFor(category); }

    /** The next free number for a category: the agent's numbering (prefix, a dash, six digits, one more than the highest in use). */
    @AuraEnabled
    public static String nextNumber(String category) {
        return DocPdfNumbering.nextNumber(DocPdfNumbering.prefixFor(category));
    }

    // ------------------------------------------------------------------------------------------------ the file

    /** A file the person uploaded just now (their own, not yet on any record). */
    static ContentVersion mine(Id versionId) {
        List<ContentVersion> cvs = [
            SELECT Id, Title, PathOnClient, FileType, ContentSize, ContentDocumentId, OwnerId
            FROM ContentVersion WHERE Id = :versionId AND IsLatest = true LIMIT 1];
        if (cvs.isEmpty() || cvs[0].OwnerId != UserInfo.getUserId()) {
            throw new AuraHandledException('That file is not available. Add the file again.');
        }
        if ([SELECT COUNT() FROM ContentDocumentLink WHERE ContentDocumentId = :cvs[0].ContentDocumentId AND LinkedEntityId != :UserInfo.getUserId()] > 0) {
            throw new AuraHandledException('That file is already in use on another record. Add a different file.');
        }
        return cvs[0];
    }

    static void discardFile(ContentVersion cv) {
        try { delete [SELECT Id FROM ContentDocument WHERE Id = :cv.ContentDocumentId]; } catch (Exception e) { /* best effort */ }
    }

    /** Checks the file the person just added: PDF or Word (.docx), up to 4 MB. A file that does not pass is removed. */
    @AuraEnabled
    public static Staged inspect(Id versionId) {
        ContentVersion cv = mine(versionId);
        String name = String.isBlank(cv.PathOnClient) ? cv.Title : cv.PathOnClient;
        if (!DocPdfDocxReader.isSupported(cv.FileType)) {
            String msg = DocPdfDocxReader.unsupportedMessage(name, cv.FileType);
            discardFile(cv);
            throw new AuraHandledException(msg);
        }
        if (cv.ContentSize != null && cv.ContentSize > MAX_BYTES) {
            discardFile(cv);
            throw new AuraHandledException(name + ' is larger than 4 MB. Add a smaller file.');
        }
        Staged s = new Staged();
        s.versionId = cv.Id; s.name = name; s.size = cv.ContentSize;
        s.kind = DocPdfDocxReader.isWord(cv.FileType) ? 'Word' : 'PDF';
        return s;
    }

    /** The person changed their mind: removes the file they added. Only a file that is still only theirs. */
    @AuraEnabled
    public static void discard(Id versionId) {
        discardFile(mine(versionId));
    }

    // ------------------------------------------------------------------------------------------------ suggestions

    /** The category picklist: lower-case label or value to the value. */
    static Map<String, String> categoryValues() {
        Map<String, String> m = new Map<String, String>();
        for (Schema.PicklistEntry p : compliancequest__SQX_Controlled_Document__c.compliancequest__Document_Category__c.getDescribe().getPicklistValues()) {
            if (!p.isActive()) { continue; }
            m.put(p.getValue().toLowerCase(), p.getValue());
            m.put(p.getLabel().toLowerCase(), p.getValue());
        }
        return m;
    }

    static String fromName(String fileName) {
        String s = String.isBlank(fileName) ? '' : fileName.trim().substringBeforeLast('.');
        s = s.replace('_', ' ').normalizeSpace();
        return s.left(255);
    }

    /**
     * Reads the file and suggests the details, as the Controlled Document Agent does. Makes a callout for a PDF (Google Vision), so
     * nothing is written here. A file that cannot be read still gives its name as the title and a note saying why.
     */
    @AuraEnabled
    public static Suggestion read(Id versionId) {
        ContentVersion cv = mine(versionId);
        String fileName = String.isBlank(cv.PathOnClient) ? cv.Title : cv.PathOnClient;
        Suggestion s = new Suggestion();
        String text = '';
        try {
            GoogleVisionPdfService.Extraction ex = GoogleVisionPdfService.extract(cv.Id);
            if (ex.success) { s.read = true; text = ex.text; }
            else { s.note = 'CQ.AI could not read the text of this file. ' + (String.isBlank(ex.message) ? '' : ex.message + ' ') + 'Fill in the details yourself.'; }
        } catch (Exception e) {
            s.note = 'CQ.AI could not read this file (' + e.getMessage() + '). Fill in the details yourself.';
        }

        DocPdfAiSuggestions.Result ai = s.read ? DocPdfAiSuggestions.suggest(text) : null;
        s.aiUsed = ai != null && ai.used;
        Map<String, String> cats = categoryValues();

        // Title: the AI answer, then the first line that reads like a title, then the file name.
        String t = s.aiUsed ? ai.get('title') : null;
        if (String.isNotBlank(t)) { s.title = t.left(255); s.titleWhy = 'Read from the file by CQ.AI'; }
        if (String.isBlank(s.title) && s.read) {
            String first = DocPdfFieldParser.firstLineOf(text);
            if (String.isNotBlank(first)) { s.title = first.left(255); s.titleWhy = 'From the first line of the file'; }
        }
        if (String.isBlank(s.title)) { s.title = fromName(fileName); s.titleWhy = 'From the file name'; }

        // Description: the AI answer, then the first sentence of the Purpose section (the agent's own rule), then Summary.
        String d = s.aiUsed ? ai.get('description') : null;
        if (String.isNotBlank(d)) { s.description = d.left(1000); s.descriptionWhy = 'Read from the file by CQ.AI'; }
        if (String.isBlank(s.description) && s.read) {
            String sec = DocPdfFieldParser.sectionText(text, 'Purpose');
            if (String.isNotBlank(sec)) { s.description = DocPdfFieldParser.firstSentenceOf(sec, 600); s.descriptionWhy = 'From the Purpose section'; }
            else {
                sec = DocPdfFieldParser.sectionText(text, 'Summary');
                if (String.isNotBlank(sec)) { s.description = DocPdfFieldParser.firstSentenceOf(sec, 600); s.descriptionWhy = 'From the Summary section'; }
            }
        }

        // Category: the AI answer, then the category whose template headings the file has (kept only if CQ has that category).
        String c = s.aiUsed ? ai.get('documenttype') : null;
        if (String.isNotBlank(c) && cats.containsKey(c.toLowerCase())) { s.category = cats.get(c.toLowerCase()); s.categoryWhy = 'Read from the file by CQ.AI'; }
        if (String.isBlank(s.category) && s.read) {
            DocPdfNumbering.BestFit bf = DocPdfNumbering.bestFit(text);
            if (bf != null && cats.containsKey(bf.category.toLowerCase())) {
                s.category = cats.get(bf.category.toLowerCase());
                s.categoryWhy = 'Its sections match a ' + bf.category + ' (' + bf.found + ' of ' + bf.total + ' found)';
            }
        }

        // Number: the agent's numbering for the category.
        String pre = DocPdfNumbering.prefixFor(s.category);
        s.documentNumber = DocPdfNumbering.nextNumber(pre);
        s.numberWhy = 'Next free ' + pre + ' number';
        return s;
    }

    // ------------------------------------------------------------------------------------------------ create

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

    /** Makes the draft and puts the file on it in one step: if either fails, neither is kept. */
    @AuraEnabled
    public static Made create(String title, String category, String documentNumber, String description, Decimal reviewIntervalDays, Id approvalMatrixId,
                              Id versionId, Id templateId, String auditJson) {
        if (String.isBlank(title)) { throw new AuraHandledException('Give the document a title.'); }
        ContentVersion cv = null;
        if (templateId == null) {
            cv = mine(versionId);
            if (!DocPdfDocxReader.isSupported(cv.FileType)) { throw new AuraHandledException(DocPdfDocxReader.unsupportedMessage(cv.Title, cv.FileType)); }
        }
        Savepoint sp = Database.setSavepoint();
        try { return make(title, category, documentNumber, description, reviewIntervalDays, approvalMatrixId, cv, templateId, auditJson); }
        catch (Exception e) {
            Database.rollback(sp);
            if (e instanceof AuraHandledException) { throw e; }
            throw new AuraHandledException(e.getMessage());
        }
    }

    static Made make(String title, String category, String documentNumber, String description, Decimal reviewIntervalDays, Id approvalMatrixId,
                     ContentVersion cv, Id templateId, String auditJson) {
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
        // The file goes on the record, and into the Draft library like CQ's own files (link type I for a library, V for a record).
        // From a template (Lou, 3 Dec 2026) the file is a copy of the template's, with its spots filled in.
        Id docId; String note;
        if (templateId != null) {
            CqDocFromTemplate.Copy c = CqDocFromTemplate.copyFile(templateId, num, title.trim());
            docId = c.docId; note = c.note;
        } else { docId = cv.ContentDocumentId; }
        List<ContentDocumentLink> links = new List<ContentDocumentLink>{
            new ContentDocumentLink(ContentDocumentId = docId, LinkedEntityId = d.Id, ShareType = 'V')};
        if (draftLib != null) { links.add(new ContentDocumentLink(ContentDocumentId = docId, LinkedEntityId = draftLib, ShareType = 'I')); }
        try { insert as user links; }
        catch (DmlException e) { throw new AuraHandledException(e.getDmlMessage(0)); }
        try {
            update as user new compliancequest__SQX_Controlled_Document__c(
                Id = d.Id, compliancequest__Content_Reference__c = docId, compliancequest__Primary_Content_Check_In_Method__c = 'Manual');
        } catch (DmlException e) { throw new AuraHandledException(e.getDmlMessage(0)); }
        Integer readers = templateId == null ? 0 : CqDocFromTemplate.copyReaders(templateId, d.Id);
        compliancequest__SQX_Controlled_Document__c r = [
            SELECT Id, Name, compliancequest__Document_Number__c, compliancequest__Revision__c
            FROM compliancequest__SQX_Controlled_Document__c WHERE Id = :d.Id];
        Made m = new Made();
        m.id = r.Id; m.name = r.Name; m.documentNumber = r.compliancequest__Document_Number__c; m.revision = r.compliancequest__Revision__c; m.note = note; m.readers = readers;
        // the audit trail (CqDocAudit): CQ.AI's suggestions and the decisions on them, and a note that it was created
        String tplName = null;
        if (templateId != null) {
            for (compliancequest__SQX_Controlled_Document__c t : [SELECT compliancequest__Title__c FROM compliancequest__SQX_Controlled_Document__c WHERE Id = :templateId]) { tplName = t.compliancequest__Title__c; }
        }
        CqDocAudit.created(r.Id, r.Name, auditJson, new Map<String, String>{
            'Title' => title.trim().left(255), 'Category' => category, 'Number' => num, 'Description' => description, 'Revision' => r.compliancequest__Revision__c }, tplName);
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
