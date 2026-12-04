/**
 * CqDocInbox: the Document Inbox (c-cq-doc-inbox) and the Controlled Documents card on Quality Home (Lou, 3 Dec 2026:
 * "a tile on Quality Home for controlled documents that moves you to the inbox; the inbox moves you to the first step").
 *
 * Two lists for the running user: documents waiting for their approval (CQ's open approval steps on a Controlled Document)
 * and their own drafts (the ones they own that are still Draft). counts() is the light call the home card makes.
 * Nothing here changes a record.
 */
public with sharing class CqDocInbox {
    static final String DOC_PREFIX = 'a1I%';   // Controlled Document record ids

    public class Row {
        @AuraEnabled public Id id; @AuraEnabled public String name; @AuraEnabled public String title;
        @AuraEnabled public String category; @AuraEnabled public String status; @AuraEnabled public String approvalStatus;
        @AuraEnabled public Datetime since; @AuraEnabled public String what;      // what is asked (approvals)
        @AuraEnabled public Boolean noFile = false;                                  // a draft with no file yet
        @AuraEnabled public Id fileId; @AuraEnabled public Id versionId;             // the file, and its newest version (the thumbnail's page 1)
    }
    public class Inbox {
        @AuraEnabled public List<Row> approvals = new List<Row>();
        @AuraEnabled public List<Row> drafts = new List<Row>();
        @AuraEnabled public List<Row> reviews = new List<Row>();                      // review requests waiting on the person
    }
    public class Counts { @AuraEnabled public Integer approvals = 0; @AuraEnabled public Integer drafts = 0; }

    @AuraEnabled
    public static Counts counts() {
        Counts c = new Counts();
        Id me = UserInfo.getUserId();
        c.approvals = [SELECT COUNT() FROM cqext__CQAPR_Approval_Step__c
                       WHERE cqext__Status__c = 'Open' AND cqext__CQAPR_Approval__r.cqext__Main_Record_Id__c LIKE :DOC_PREFIX
                       AND (cqext__CQAPR_Assignee_User__c = :me OR cqext__CQAPR_Delegate_User__c = :me)];
        c.drafts = [SELECT COUNT() FROM compliancequest__SQX_Controlled_Document__c
                    WHERE OwnerId = :me AND compliancequest__Document_Status__c = 'Draft' AND RecordType.Name = 'Controlled Document'];
        return c;
    }

    @AuraEnabled
    public static Inbox load() {
        Inbox out = new Inbox();
        Id me = UserInfo.getUserId();
        Map<Id, String> asked = new Map<Id, String>();
        Map<Id, Datetime> since = new Map<Id, Datetime>();
        List<Id> order = new List<Id>();
        for (cqext__CQAPR_Approval_Step__c t : [
                SELECT CreatedDate, cqext__CQAPR_Approval__r.cqext__Main_Record_Id__c, cqext__CQAPR_Approval__r.cqext__Approval_Type__c
                FROM cqext__CQAPR_Approval_Step__c
                WHERE cqext__Status__c = 'Open' AND cqext__CQAPR_Approval__r.cqext__Main_Record_Id__c LIKE :DOC_PREFIX
                AND (cqext__CQAPR_Assignee_User__c = :me OR cqext__CQAPR_Delegate_User__c = :me)
                ORDER BY CreatedDate ASC LIMIT 100]) {
            Id rec = CqApprovals.toId(t.cqext__CQAPR_Approval__r.cqext__Main_Record_Id__c);
            if (rec == null || asked.containsKey(rec)) { continue; }
            asked.put(rec, t.cqext__CQAPR_Approval__r.cqext__Approval_Type__c);
            since.put(rec, t.CreatedDate);
            order.add(rec);
        }
        Map<Id, compliancequest__SQX_Controlled_Document__c> docs = new Map<Id, compliancequest__SQX_Controlled_Document__c>([
            SELECT Id, Name, compliancequest__Title__c, compliancequest__Document_Category__c, compliancequest__Document_Status__c,
                   compliancequest__Approval_Status__c, compliancequest__Content_Reference__c, LastModifiedDate
            FROM compliancequest__SQX_Controlled_Document__c WHERE Id IN :order]);
        for (Id id : order) {
            compliancequest__SQX_Controlled_Document__c d = docs.get(id);
            if (d == null) { continue; }
            Row r = row(d); r.since = since.get(id); r.what = asked.get(id);
            out.approvals.add(r);
        }
        List<Id> rorder = new List<Id>(); Map<Id, Datetime> rsince = new Map<Id, Datetime>();
        for (compliancequest__SQX_Record_Reviewer__c v : [
                SELECT CreatedDate, compliancequest__SQX_Record_Review__r.compliancequest__SQX_Controlled_Document__c
                FROM compliancequest__SQX_Record_Reviewer__c
                WHERE compliancequest__SQX_Reviewer__c = :me AND compliancequest__Review_Status__c = 'Open'
                AND compliancequest__SQX_Record_Review__r.compliancequest__Status__c = 'In Progress'
                AND compliancequest__SQX_Record_Review__r.compliancequest__SQX_Controlled_Document__c != null
                ORDER BY CreatedDate ASC LIMIT 100]) {
            Id rec = v.compliancequest__SQX_Record_Review__r.compliancequest__SQX_Controlled_Document__c;
            if (rsince.containsKey(rec)) { continue; }
            rsince.put(rec, v.CreatedDate); rorder.add(rec);
        }
        Map<Id, compliancequest__SQX_Controlled_Document__c> rdocs = new Map<Id, compliancequest__SQX_Controlled_Document__c>([
            SELECT Id, Name, compliancequest__Title__c, compliancequest__Document_Category__c, compliancequest__Document_Status__c,
                   compliancequest__Approval_Status__c, compliancequest__Content_Reference__c, LastModifiedDate
            FROM compliancequest__SQX_Controlled_Document__c WHERE Id IN :rorder]);
        for (Id id : rorder) {
            compliancequest__SQX_Controlled_Document__c d = rdocs.get(id);
            if (d == null) { continue; }
            Row r = row(d); r.since = rsince.get(id); r.what = 'Review';
            out.reviews.add(r);
        }
        for (compliancequest__SQX_Controlled_Document__c d : [
                SELECT Id, Name, compliancequest__Title__c, compliancequest__Document_Category__c, compliancequest__Document_Status__c,
                       compliancequest__Approval_Status__c, compliancequest__Content_Reference__c, LastModifiedDate
                FROM compliancequest__SQX_Controlled_Document__c
                WHERE OwnerId = :me AND compliancequest__Document_Status__c = 'Draft' AND RecordType.Name = 'Controlled Document'
                ORDER BY LastModifiedDate DESC LIMIT 100]) {
            Row r = row(d); r.since = d.LastModifiedDate;
            out.drafts.add(r);
        }
        thumbs(out.approvals); thumbs(out.reviews); thumbs(out.drafts);
        return out;
    }

    /** The newest version of each row's file, so the list can show page 1 as a thumbnail (Lou, 3 Dec 2026). */
    static void thumbs(List<Row> rows) {
        Set<Id> files = new Set<Id>();
        for (Row r : rows) { if (r.fileId != null) { files.add(r.fileId); } }
        if (files.isEmpty()) { return; }
        Map<Id, Id> latest = new Map<Id, Id>();
        for (ContentVersion v : [SELECT Id, ContentDocumentId FROM ContentVersion WHERE ContentDocumentId IN :files AND IsLatest = true]) { latest.put(v.ContentDocumentId, v.Id); }
        for (Row r : rows) { if (r.fileId != null) { r.versionId = latest.get(r.fileId); } }
    }

    static Row row(compliancequest__SQX_Controlled_Document__c d) {
        Row r = new Row();
        r.id = d.Id; r.name = d.Name; r.title = d.compliancequest__Title__c; r.category = d.compliancequest__Document_Category__c;
        r.status = d.compliancequest__Document_Status__c; r.approvalStatus = d.compliancequest__Approval_Status__c;
        r.noFile = String.isBlank(d.compliancequest__Content_Reference__c);
        if (!r.noFile && d.compliancequest__Content_Reference__c.length() >= 15 && d.compliancequest__Content_Reference__c.startsWith('069')) { r.fileId = d.compliancequest__Content_Reference__c; }
        return r;
    }
}
