/**
 * CqDocFromTemplate: the "Start from a template" path of New Document (Lou, 3 Dec 2026: "New documents should start from a template,
 * but it's not required"). It sits beside the file upload.
 *   - getTemplates(): the Current Template Documents (record type Template Document), for the person to pick from.
 *   - pick(): what the new draft starts with: title, category, approval matrix, the next number, and who must read it.
 *   - copyFile(): used by CqDocNew.create. Copies the template's Word file into a new file of its own, with the spots filled in
 *     ({{Document Number}}, {{Title}}, {{Revision}}, {{Owner}}); the spots CQ cannot know (Effective Date, Part, Lot) stay marked.
 *   - copyReaders(): the template's must-read job functions go on the new draft as requirements that are NOT yet active
 *     (CQ will not activate a requirement until the document is Pre-Release or Current).
 * Nothing here releases, approves or signs.
 */
public with sharing class CqDocFromTemplate {
    public class Tpl {
        @AuraEnabled public Id id; @AuraEnabled public String documentNumber; @AuraEnabled public String title; @AuraEnabled public String category;
        @AuraEnabled public String description; @AuraEnabled public Id matrixId; @AuraEnabled public String fileName;
        @AuraEnabled public Decimal fileSize; @AuraEnabled public String fileKind; @AuraEnabled public Integer readers = 0;
        @AuraEnabled public String nextNo;      // pick() only: the next free number for the category
    }
    public class Copy { public Id docId; public String note; }

    static AuraHandledException err(String m) { AuraHandledException e = new AuraHandledException(m); e.setMessage(m); return e; }

    static Id templateTypeId() {
        Schema.RecordTypeInfo rt = Schema.SObjectType.compliancequest__SQX_Controlled_Document__c.getRecordTypeInfosByName().get('Template Document');
        return rt == null ? null : rt.getRecordTypeId();
    }

    static List<compliancequest__SQX_Controlled_Document__c> currentTemplates(Id onlyId) {
        Id rt = templateTypeId();
        String q = 'SELECT Id, compliancequest__Document_Number__c, compliancequest__Title__c, compliancequest__Document_Category__c, compliancequest__Description__c, '
            + 'compliancequest__SQX_Approval_Matrix__c, compliancequest__Content_Reference__c FROM compliancequest__SQX_Controlled_Document__c '
            + 'WHERE RecordTypeId = :rt AND compliancequest__Document_Status__c = \'Current\' AND compliancequest__Content_Reference__c != null '
            + (onlyId == null ? '' : 'AND Id = :onlyId ') + 'ORDER BY compliancequest__Title__c LIMIT 200';
        return Database.query(q);
    }

    static Tpl toTpl(compliancequest__SQX_Controlled_Document__c d) {
        Tpl t = new Tpl();
        t.id = d.Id; t.documentNumber = d.compliancequest__Document_Number__c; t.title = d.compliancequest__Title__c;
        t.category = d.compliancequest__Document_Category__c; t.description = d.compliancequest__Description__c; t.matrixId = d.compliancequest__SQX_Approval_Matrix__c;
        for (ContentVersion v : [SELECT PathOnClient, Title, FileType, ContentSize FROM ContentVersion WHERE ContentDocumentId = :d.compliancequest__Content_Reference__c AND IsLatest = true LIMIT 1]) {
            t.fileName = String.isBlank(v.PathOnClient) ? v.Title : v.PathOnClient; t.fileSize = v.ContentSize;
            t.fileKind = v.FileType == 'WORD_X' ? 'Word' : (v.FileType == 'PDF' ? 'PDF' : v.FileType);
        }
        t.readers = [SELECT COUNT() FROM compliancequest__SQX_Requirement__c WHERE compliancequest__SQX_Controlled_Document__c = :d.Id AND compliancequest__SQX_Job_Function__c != null];
        return t;
    }

    @AuraEnabled
    public static List<Tpl> getTemplates() {
        List<Tpl> out = new List<Tpl>();
        for (compliancequest__SQX_Controlled_Document__c d : currentTemplates(null)) { out.add(toTpl(d)); }
        return out;
    }

    /** What the new draft starts with, for the template the person chose. */
    @AuraEnabled
    public static Tpl pick(Id templateId) {
        List<compliancequest__SQX_Controlled_Document__c> l = currentTemplates(templateId);
        if (l.isEmpty()) { throw err('That template is not available. It must be a Current template with a file.'); }
        Tpl t = toTpl(l[0]);
        t.nextNo = CqDocNew.nextNumber(t.category);
        return t;
    }

    /** Fills the spots in the Word parts that can hold them (body, headers, footers). Returns the new file; left gets the spots still unfilled. */
    public static Blob fill(Blob src, Map<String, String> vals, Set<String> left) {
        Compression.ZipReader r = new Compression.ZipReader(src);
        Compression.ZipWriter w = new Compression.ZipWriter();
        Pattern spot = Pattern.compile('\\{\\{([^{}<>]{1,60})\\}\\}');
        for (Compression.ZipEntry e : r.getEntries()) {
            String n = e.getName();
            if (n.endsWith('/')) { continue; }
            Blob b = r.extract(e);
            if (n == 'word/document.xml' || (n.startsWith('word/header') && n.endsWith('.xml')) || (n.startsWith('word/footer') && n.endsWith('.xml'))) {
                String x = b.toString();
                for (String k : vals.keySet()) { x = x.replace('{{' + k + '}}', vals.get(k).escapeXml()); }
                Matcher m = spot.matcher(x);
                while (m.find()) { left.add(m.group(1)); }
                b = Blob.valueOf(x);
            }
            w.addEntry(n, b);
        }
        return w.getArchive();
    }

    /** A new file of its own from the template's file, spots filled. Called inside CqDocNew.create's transaction. */
    public static Copy copyFile(Id templateId, String num, String title) {
        List<compliancequest__SQX_Controlled_Document__c> l = currentTemplates(templateId);
        if (l.isEmpty()) { throw err('That template is not available. It must be a Current template with a file.'); }
        List<ContentVersion> src = [SELECT Title, PathOnClient, FileType, VersionData FROM ContentVersion WHERE ContentDocumentId = :l[0].compliancequest__Content_Reference__c AND IsLatest = true LIMIT 1];
        if (src.isEmpty()) { throw err('That template has no file.'); }
        Blob data = src[0].VersionData;
        Copy c = new Copy();
        String ext = String.isBlank(src[0].PathOnClient) || !src[0].PathOnClient.contains('.') ? 'docx' : src[0].PathOnClient.substringAfterLast('.');
        if (src[0].FileType == 'WORD_X') {
            Map<String, String> vals = new Map<String, String>{
                'Document Number' => num, 'Title' => title, 'Revision' => '001', 'Owner' => UserInfo.getName()};
            Set<String> left = new Set<String>();
            data = fill(data, vals, left);
            if (!left.isEmpty()) { c.note = 'Still to fill in the file: ' + String.join(new List<String>(left), ', ') + '.'; }
        } else {
            c.note = 'The template is a ' + src[0].FileType + ' file, so nothing in it was filled in.';
        }
        String base = title.replaceAll('[^\\w \\-\\.\\(\\)]', ' ').normalizeSpace().left(100);
        ContentVersion nv = new ContentVersion(Title = title.left(200), PathOnClient = (String.isBlank(base) ? num : base) + '.' + ext, VersionData = data);
        insert nv;
        c.docId = [SELECT ContentDocumentId FROM ContentVersion WHERE Id = :nv.Id].ContentDocumentId;
        return c;
    }

    /** The template's must-read job functions, on the new draft, not yet active. */
    public static Integer copyReaders(Id templateId, Id newDocId) {
        List<compliancequest__SQX_Requirement__c> reqs = new List<compliancequest__SQX_Requirement__c>();
        for (compliancequest__SQX_Requirement__c r : [
                SELECT compliancequest__SQX_Job_Function__c, compliancequest__Level_of_Competency__c FROM compliancequest__SQX_Requirement__c
                WHERE compliancequest__SQX_Controlled_Document__c = :templateId AND compliancequest__SQX_Job_Function__c != null]) {
            reqs.add(new compliancequest__SQX_Requirement__c(
                compliancequest__SQX_Controlled_Document__c = newDocId, compliancequest__SQX_Job_Function__c = r.compliancequest__SQX_Job_Function__c,
                compliancequest__Active__c = false,
                compliancequest__Level_of_Competency__c = String.isBlank(r.compliancequest__Level_of_Competency__c) ? 'Read and Understand' : r.compliancequest__Level_of_Competency__c));
        }
        if (!reqs.isEmpty()) { try { insert as user reqs; } catch (DmlException e) { throw err(e.getDmlMessage(0)); } }
        return reqs.size();
    }
}
