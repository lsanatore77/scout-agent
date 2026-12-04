/**
 * CqDocRevise: revising a Controlled Document (Lou, 3 Dec 2026: "the workflow should be the same as creating a document. The
 * difference is it's a revision"). The author picks a Current document; the New Document screen opens filled in from it with the
 * number locked and the next revision shown; Create Draft makes that revision as a Draft with a COPY of the current file (so replacing
 * the file in the draft never changes the released one) and the same training requirements. CQ's own "revise" save does nothing in
 * this org, so the revision is made the way CqDocNew makes a document: a new record with the same number and the next revision.
 * compare() gives the side-by-side comparison (c-cq-doc-compare) the two files, for the author to use at any point while drafting.
 */
public with sharing class CqDocRevise {
    public class Found { @AuraEnabled public Id id; @AuraEnabled public String name; @AuraEnabled public String title; @AuraEnabled public String category; @AuraEnabled public String why; }
    public class Info {
        @AuraEnabled public Id fromId; @AuraEnabled public String fromName; @AuraEnabled public String title; @AuraEnabled public String category;
        @AuraEnabled public String description; @AuraEnabled public String documentNumber; @AuraEnabled public String revision;
        @AuraEnabled public Decimal reviewInterval; @AuraEnabled public Id matrixId; @AuraEnabled public String fileName; @AuraEnabled public String fileKind;
        @AuraEnabled public Integer fileSize;
    }
    public class Made { @AuraEnabled public Id id; @AuraEnabled public String name; }
    public class Side { @AuraEnabled public Id id; @AuraEnabled public String name; @AuraEnabled public String status; @AuraEnabled public Id fileId; }
    public class Compare { @AuraEnabled public Side previous; @AuraEnabled public Side current; @AuraEnabled public String whatChanged; }

    /** Current documents the person can revise, by number or title. Those that already have a revision in progress say so. */
    @AuraEnabled
    public static List<Found> search(String text) {
        String q = '%' + String.escapeSingleQuotes(String.isBlank(text) ? '' : text.trim()) + '%';
        List<Found> out = new List<Found>();
        List<compliancequest__SQX_Controlled_Document__c> docs = [
            SELECT Id, Name, compliancequest__Title__c, compliancequest__Document_Category__c, compliancequest__Document_Number__c
            FROM compliancequest__SQX_Controlled_Document__c
            WHERE compliancequest__Document_Status__c = 'Current' AND RecordType.Name = 'Controlled Document'
              AND (compliancequest__Document_Number__c LIKE :q OR compliancequest__Title__c LIKE :q)
            ORDER BY compliancequest__Document_Number__c LIMIT 20];
        Set<String> numbers = new Set<String>();
        for (compliancequest__SQX_Controlled_Document__c d : docs) { numbers.add(d.compliancequest__Document_Number__c); }
        Map<String, String> open = new Map<String, String>();
        for (compliancequest__SQX_Controlled_Document__c o : [
                SELECT Name, compliancequest__Document_Number__c FROM compliancequest__SQX_Controlled_Document__c
                WHERE compliancequest__Document_Number__c IN :numbers AND compliancequest__Document_Status__c IN ('Draft', 'Approved', 'Pre-Release')]) {
            open.put(o.compliancequest__Document_Number__c, o.Name);
        }
        for (compliancequest__SQX_Controlled_Document__c d : docs) {
            Found f = new Found(); f.id = d.Id; f.name = d.Name; f.title = d.compliancequest__Title__c; f.category = d.compliancequest__Document_Category__c;
            if (open.containsKey(d.compliancequest__Document_Number__c)) { f.why = open.get(d.compliancequest__Document_Number__c) + ' is already being revised.'; }
            out.add(f);
        }
        return out;
    }

    @AuraEnabled
    public static Info getInfo(Id fromId) {
        compliancequest__SQX_Controlled_Document__c d = source(fromId);
        Info i = new Info();
        i.fromId = d.Id; i.fromName = d.Name; i.title = d.compliancequest__Title__c; i.category = d.compliancequest__Document_Category__c;
        i.description = d.compliancequest__Description__c; i.documentNumber = d.compliancequest__Document_Number__c;
        i.revision = nextRevision(d.compliancequest__Revision__c); i.reviewInterval = d.compliancequest__Review_Interval__c;
        i.matrixId = d.compliancequest__SQX_Approval_Matrix__c;
        for (ContentVersion v : [SELECT Title, FileExtension, ContentSize FROM ContentVersion WHERE ContentDocumentId = :d.compliancequest__Content_Reference__c AND IsLatest = true LIMIT 1]) {
            i.fileName = v.Title + (String.isBlank(v.FileExtension) ? '' : '.' + v.FileExtension);
            i.fileKind = String.isBlank(v.FileExtension) ? 'File' : v.FileExtension.toUpperCase(); i.fileSize = v.ContentSize;
        }
        return i;
    }

    @AuraEnabled
    public static Made create(Id fromId, String title, String category, String description, Decimal reviewIntervalDays, Id approvalMatrixId) {
        if (String.isBlank(title)) { throw new AuraHandledException('Give the document a title.'); }
        if (approvalMatrixId == null) { throw new AuraHandledException('Choose who approves it. The approval matrix is decided when the revision is made.'); }
        compliancequest__SQX_Controlled_Document__c cur = source(fromId);
        Savepoint sp = Database.setSavepoint();
        try { return make(cur, title, category, description, reviewIntervalDays, approvalMatrixId); }
        catch (Exception e) {
            Database.rollback(sp);
            if (e instanceof AuraHandledException) { throw e; }
            throw new AuraHandledException(e.getMessage());
        }
    }

    static Made make(compliancequest__SQX_Controlled_Document__c cur, String title, String category, String description, Decimal interval, Id matrixId) {
        compliancequest__SQX_Controlled_Document__c d = new compliancequest__SQX_Controlled_Document__c(
            RecordTypeId = cur.RecordTypeId, compliancequest__Title__c = title.trim().left(255),
            compliancequest__Document_Number__c = cur.compliancequest__Document_Number__c, compliancequest__Revision__c = nextRevision(cur.compliancequest__Revision__c),
            compliancequest__Document_Category__c = String.isBlank(category) ? null : category,
            compliancequest__Description__c = String.isBlank(description) ? null : description.left(32768),
            compliancequest__SQX_Approval_Matrix__c = matrixId,
            compliancequest__Draft_Vault__c = cur.compliancequest__Draft_Vault__c, compliancequest__Release_Vault__c = cur.compliancequest__Release_Vault__c);
        if (interval != null && interval > 0) { d.compliancequest__Review_Interval__c = interval; }
        try { insert as user d; } catch (DmlException e) { throw new AuraHandledException(e.getDmlMessage(0)); }
        // a copy of the current file, so replacing it in this draft never changes the released document
        ContentVersion src = [SELECT Title, PathOnClient, VersionData FROM ContentVersion WHERE ContentDocumentId = :cur.compliancequest__Content_Reference__c AND IsLatest = true LIMIT 1];
        ContentVersion cv = new ContentVersion(Title = src.Title, PathOnClient = src.PathOnClient, VersionData = src.VersionData);
        try { insert as user cv; } catch (DmlException e) { throw new AuraHandledException(e.getDmlMessage(0)); }
        Id docId = [SELECT ContentDocumentId FROM ContentVersion WHERE Id = :cv.Id].ContentDocumentId;
        List<ContentDocumentLink> links = new List<ContentDocumentLink>{ new ContentDocumentLink(ContentDocumentId = docId, LinkedEntityId = d.Id, ShareType = 'V') };
        if (cur.compliancequest__Draft_Vault__c != null) { links.add(new ContentDocumentLink(ContentDocumentId = docId, LinkedEntityId = cur.compliancequest__Draft_Vault__c, ShareType = 'I')); }
        try { insert as user links; } catch (DmlException e) { throw new AuraHandledException(e.getDmlMessage(0)); }
        try {
            update as user new compliancequest__SQX_Controlled_Document__c(Id = d.Id, compliancequest__Content_Reference__c = docId, compliancequest__Primary_Content_Check_In_Method__c = 'Manual');
        } catch (DmlException e) { throw new AuraHandledException(e.getDmlMessage(0)); }
        // the same people are trained
        List<compliancequest__SQX_Requirement__c> reqs = new List<compliancequest__SQX_Requirement__c>();
        for (compliancequest__SQX_Requirement__c r : [
                SELECT compliancequest__SQX_Job_Function__c, compliancequest__Optional__c, compliancequest__Active__c, compliancequest__Require_Refresher__c
                FROM compliancequest__SQX_Requirement__c WHERE compliancequest__SQX_Controlled_Document__c = :cur.Id AND compliancequest__Active__c = true LIMIT 200]) {
            reqs.add(new compliancequest__SQX_Requirement__c(compliancequest__SQX_Controlled_Document__c = d.Id, compliancequest__SQX_Job_Function__c = r.compliancequest__SQX_Job_Function__c,
                compliancequest__Optional__c = r.compliancequest__Optional__c, compliancequest__Active__c = true, compliancequest__Require_Refresher__c = r.compliancequest__Require_Refresher__c));
        }
        if (!reqs.isEmpty()) { try { insert as user reqs; } catch (DmlException e) { throw new AuraHandledException(e.getDmlMessage(0)); } }
        Made m = new Made();
        compliancequest__SQX_Controlled_Document__c r = [SELECT Id, Name FROM compliancequest__SQX_Controlled_Document__c WHERE Id = :d.Id];
        m.id = r.Id; m.name = r.Name;
        CqDocAudit.note(r.Id, r.Name, CqDocAudit.REVISED, 'Revision ' + d.compliancequest__Revision__c + ' made from ' + cur.Name);
        return m;
    }

    /** The two files for the side-by-side comparison: the revision before this one and this one. Open to anyone who can see the document. */
    @AuraEnabled
    public static Compare compare(Id recordId) {
        compliancequest__SQX_Controlled_Document__c d = [
            SELECT Id, Name, CreatedDate, compliancequest__Document_Number__c, compliancequest__Document_Status__c, compliancequest__Content_Reference__c, compliancequest__What_Changed__c
            FROM compliancequest__SQX_Controlled_Document__c WHERE Id = :recordId];
        Compare c = new Compare();
        c.whatChanged = d.compliancequest__What_Changed__c;
        c.current = side(d);
        for (compliancequest__SQX_Controlled_Document__c p : [
                SELECT Id, Name, compliancequest__Document_Status__c, compliancequest__Content_Reference__c FROM compliancequest__SQX_Controlled_Document__c
                WHERE compliancequest__Document_Number__c = :d.compliancequest__Document_Number__c AND Id != :d.Id AND CreatedDate < :d.CreatedDate
                ORDER BY CreatedDate DESC LIMIT 1]) { c.previous = side(p); }
        return c;
    }

    static Side side(compliancequest__SQX_Controlled_Document__c d) {
        Side s = new Side(); s.id = d.Id; s.name = d.Name; s.status = d.compliancequest__Document_Status__c;
        if (String.isNotBlank(d.compliancequest__Content_Reference__c)) { s.fileId = d.compliancequest__Content_Reference__c; }
        return s;
    }

    /** The next revision label: 001 to 002 (the same width), A to B. Anything else cannot be worked out here. */
    public static String nextRevision(String rev) {
        if (String.isBlank(rev)) { throw new AuraHandledException('This document has no revision to continue from.'); }
        String r = rev.trim();
        if (r.isNumeric()) {
            String n = String.valueOf(Long.valueOf(r) + 1);
            return n.length() >= r.length() ? n : '0'.repeat(r.length() - n.length()) + n;
        }
        if (r.length() == 1 && r.isAlpha() && r.toUpperCase() != 'Z') {
            return String.fromCharArray(new List<Integer>{ r.toUpperCase().charAt(0) + 1 });
        }
        throw new AuraHandledException('The next revision after ' + r + ' cannot be worked out. Revise it in CQ.');
    }

    static compliancequest__SQX_Controlled_Document__c source(Id fromId) {
        compliancequest__SQX_Controlled_Document__c d = [
            SELECT Id, Name, RecordTypeId, compliancequest__Title__c, compliancequest__Document_Number__c, compliancequest__Revision__c, compliancequest__Document_Category__c,
                   compliancequest__Description__c, compliancequest__Draft_Vault__c, compliancequest__Release_Vault__c, compliancequest__Review_Interval__c,
                   compliancequest__SQX_Approval_Matrix__c, compliancequest__Document_Status__c, compliancequest__Content_Reference__c
            FROM compliancequest__SQX_Controlled_Document__c WHERE Id = :fromId];
        if (d.compliancequest__Document_Status__c != 'Current') { throw new AuraHandledException('Only a Current document can be revised.'); }
        if (String.isBlank(d.compliancequest__Content_Reference__c)) { throw new AuraHandledException(d.Name + ' has no file to revise.'); }
        for (compliancequest__SQX_Controlled_Document__c o : [
                SELECT Name FROM compliancequest__SQX_Controlled_Document__c
                WHERE compliancequest__Document_Number__c = :d.compliancequest__Document_Number__c AND Id != :d.Id
                AND compliancequest__Document_Status__c IN ('Draft', 'Approved', 'Pre-Release') LIMIT 1]) {
            throw new AuraHandledException(o.Name + ' is already being revised.');
        }
        return d;
    }
}
