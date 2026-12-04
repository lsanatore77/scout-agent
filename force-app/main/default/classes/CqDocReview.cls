/**
 * CqDocReview: the review and approve workspace for a Controlled Document (c-cq-doc-review), step 2 of document control
 * (Lou, 3 Dec 2026). What Changed, Content, Who Is Affected (the training the document brings), Approve (signed) and
 * Release. getView reads everything the five steps show; saveChange and submit are the author's two actions; approving and
 * sending back go through CqApprovals.act (the step's own signature), so there is one way to sign.
 * Release is CQ's own: after the last approval CQ marks the document Approved and its scheduler makes it Current.
 */
public with sharing class CqDocReview {
    public class Step {
        @AuraEnabled public Id id; @AuraEnabled public String seat; @AuraEnabled public String person; @AuraEnabled public String status;
        @AuraEnabled public String remark; @AuraEnabled public Datetime decidedOn; @AuraEnabled public Boolean mine = false;
    }
    public class Req {
        @AuraEnabled public Id id; @AuraEnabled public String jobFunction; @AuraEnabled public Boolean optional; @AuraEnabled public Boolean active;
        @AuraEnabled public Boolean refresher;
    }
    public class Signed {
        @AuraEnabled public String who; @AuraEnabled public String action; @AuraEnabled public Datetime at; @AuraEnabled public String comment;
    }
    public class View {
        @AuraEnabled public Id id; @AuraEnabled public String name; @AuraEnabled public String title; @AuraEnabled public String docNumber;
        @AuraEnabled public String revision; @AuraEnabled public String category; @AuraEnabled public String description;
        @AuraEnabled public String status; @AuraEnabled public String approvalStatus; @AuraEnabled public String owner;
        @AuraEnabled public String whatChanged; @AuraEnabled public String changeScope; @AuraEnabled public String matrix;
        @AuraEnabled public Id matrixId; @AuraEnabled public Date effectiveDate; @AuraEnabled public Date dateApproved;
        @AuraEnabled public Date nextReview; @AuraEnabled public Integer pendingTraining = 0;
        @AuraEnabled public Boolean hasFile = false; @AuraEnabled public String fileName; @AuraEnabled public Id fileId;
        @AuraEnabled public Id prevId; @AuraEnabled public String prevName; @AuraEnabled public String prevStatus;
        @AuraEnabled public Boolean canEdit = false;       // an author's draft: its owner (or an administrator)
        @AuraEnabled public Boolean inApproval = false;
        @AuraEnabled public Id myStepId; @AuraEnabled public String myStepWhat; @AuraEnabled public String mySeat; @AuraEnabled public Boolean mySign = false;
        @AuraEnabled public List<Step> steps = new List<Step>();
        @AuraEnabled public List<Req> reqs = new List<Req>();
        @AuraEnabled public List<Signed> signed = new List<Signed>();
        @AuraEnabled public List<String> blockers = new List<String>();   // what stops it going for approval
    }

    @AuraEnabled
    public static View getView(Id recordId) {
        compliancequest__SQX_Controlled_Document__c d = load(recordId);
        View v = new View();
        v.id = d.Id; v.name = d.Name; v.title = d.compliancequest__Title__c; v.docNumber = d.compliancequest__Document_Number__c;
        v.revision = d.compliancequest__Revision__c; v.category = d.compliancequest__Document_Category__c;
        v.description = d.compliancequest__Description__c; v.status = d.compliancequest__Document_Status__c;
        v.approvalStatus = d.compliancequest__Approval_Status__c; v.owner = d.Owner.Name;
        v.whatChanged = d.compliancequest__What_Changed__c; v.changeScope = d.compliancequest__Change_Scope__c;
        v.matrixId = d.compliancequest__SQX_Approval_Matrix__c; v.matrix = d.compliancequest__SQX_Approval_Matrix__r.Name;
        v.effectiveDate = d.compliancequest__Effective_Date__c; v.dateApproved = d.compliancequest__Date_Approved__c;
        v.nextReview = d.compliancequest__Next_Review_Date__c;
        v.pendingTraining = d.compliancequest__Pending_Document_Training__c == null ? 0 : Integer.valueOf(d.compliancequest__Pending_Document_Training__c);
        v.canEdit = d.compliancequest__Document_Status__c == 'Draft' && String.isBlank(d.compliancequest__Approval_Status__c)
            && (d.OwnerId == UserInfo.getUserId() || CqAccess.isAdmin());

        if (String.isNotBlank(d.compliancequest__Content_Reference__c)) {
            for (ContentDocument c : [SELECT Id, Title, FileExtension FROM ContentDocument WHERE Id = :d.compliancequest__Content_Reference__c LIMIT 1]) {
                v.hasFile = true; v.fileId = c.Id; v.fileName = c.Title + (String.isBlank(c.FileExtension) ? '' : '.' + c.FileExtension);
            }
        }
        for (compliancequest__SQX_Controlled_Document__c p : [
                SELECT Id, Name, compliancequest__Document_Status__c FROM compliancequest__SQX_Controlled_Document__c
                WHERE compliancequest__Document_Number__c = :d.compliancequest__Document_Number__c AND Id != :d.Id
                AND CreatedDate < :d.CreatedDate ORDER BY CreatedDate DESC LIMIT 1]) {
            v.prevId = p.Id; v.prevName = p.Name; v.prevStatus = p.compliancequest__Document_Status__c;
        }
        for (compliancequest__SQX_Requirement__c r : [
                SELECT Id, compliancequest__SQX_Job_Function__r.Name, compliancequest__Optional__c, compliancequest__Active__c, compliancequest__Require_Refresher__c
                FROM compliancequest__SQX_Requirement__c WHERE compliancequest__SQX_Controlled_Document__c = :recordId
                ORDER BY compliancequest__SQX_Job_Function__r.Name LIMIT 200]) {
            Req q = new Req(); q.id = r.Id; q.jobFunction = r.compliancequest__SQX_Job_Function__r.Name;
            q.optional = r.compliancequest__Optional__c; q.active = r.compliancequest__Active__c; q.refresher = r.compliancequest__Require_Refresher__c;
            v.reqs.add(q);
        }
        Id me = UserInfo.getUserId();
        String short15 = String.valueOf(recordId).left(15);
        for (cqext__CQAPR_Approval_Step__c t : [
                SELECT Id, cqext__Status__c, cqext__Remark__c, LastModifiedDate, cqext__CQAPR_Assignee_User__c, cqext__CQAPR_Delegate_User__c,
                       cqext__CQAPR_Assignee_User__r.Name, cqext__CQAPR_Job_Function__r.Name, cqext__CQAPR_Approval__r.cqext__Approval_Type__c
                FROM cqext__CQAPR_Approval_Step__c
                WHERE cqext__CQAPR_Approval__r.cqext__Main_Record_Id__c IN :new List<String>{ String.valueOf(recordId), short15 }
                ORDER BY CreatedDate ASC LIMIT 100]) {
            Step s = new Step(); s.id = t.Id; s.seat = t.cqext__CQAPR_Job_Function__r?.Name; s.person = t.cqext__CQAPR_Assignee_User__r?.Name;
            s.status = t.cqext__Status__c; s.remark = t.cqext__Remark__c; s.decidedOn = t.cqext__Status__c == 'Open' ? null : t.LastModifiedDate;
            s.mine = t.cqext__CQAPR_Assignee_User__c == me || t.cqext__CQAPR_Delegate_User__c == me;
            v.steps.add(s);
            if (t.cqext__Status__c == 'Open') {
                v.inApproval = true;
                if (s.mine && v.myStepId == null) {
                    v.myStepId = t.Id; v.myStepWhat = t.cqext__CQAPR_Approval__r.cqext__Approval_Type__c; v.mySeat = s.seat; v.mySign = true;
                }
            }
        }
        for (compliancequest__SQX_Controlled_Doc_Record_Activity__c a : [
                SELECT CreatedBy.Name, CreatedDate, compliancequest__Activity_Code__c, compliancequest__Comment_Long__c
                FROM compliancequest__SQX_Controlled_Doc_Record_Activity__c
                WHERE compliancequest__SQX_Controlled_Document__c = :recordId AND compliancequest__Type_of_Activity__c = 'E-Signature'
                ORDER BY CreatedDate DESC LIMIT 50]) {
            Signed g = new Signed(); g.who = a.CreatedBy.Name; g.action = a.compliancequest__Activity_Code__c; g.at = a.CreatedDate; g.comment = a.compliancequest__Comment_Long__c;
            v.signed.add(g);
        }
        v.blockers = blockers(d, v);
        return v;
    }

    /** What stops a draft going for approval: a file, someone to approve, and the change written down (from the second revision on). */
    static List<String> blockers(compliancequest__SQX_Controlled_Document__c d, View v) {
        List<String> b = new List<String>();
        if (d.compliancequest__Document_Status__c != 'Draft' || String.isNotBlank(d.compliancequest__Approval_Status__c)) { return b; }
        if (!v.hasFile) { b.add('Add the file for this document.'); }
        if (d.compliancequest__SQX_Approval_Matrix__c == null) { b.add('Choose who approves it.'); }
        if (v.prevId != null && String.isBlank(d.compliancequest__What_Changed__c)) { b.add('Say what changed from ' + v.prevName + '.'); }
        // Reviews (Lou, 3 Dec 2026): the author completes the review and answers every comment before it goes for approval.
        for (compliancequest__SQX_Record_Review__c r : [
                SELECT compliancequest__Status__c, compliancequest__Number_of_Open_Comments__c FROM compliancequest__SQX_Record_Review__c
                WHERE compliancequest__SQX_Controlled_Document__c = :d.Id ORDER BY CreatedDate DESC LIMIT 1]) {
            if (r.compliancequest__Status__c == 'In Progress') { b.add('Complete the review first.'); }
            Integer open = r.compliancequest__Number_of_Open_Comments__c == null ? 0 : Integer.valueOf(r.compliancequest__Number_of_Open_Comments__c);
            if (open > 0) { b.add('Answer the ' + open + ' open review ' + (open == 1 ? 'comment' : 'comments') + ': merged or not accepted.'); }
        }
        return b;
    }

    @AuraEnabled
    public static View saveChange(Id recordId, String whatChanged, String changeScope) {
        compliancequest__SQX_Controlled_Document__c d = load(recordId);
        requireAuthor(d);
        if (String.isNotBlank(changeScope) && changeScope != 'Major Change' && changeScope != 'Minor Change') { throw new AuraHandledException('Choose Major Change or Minor Change.'); }
        try {
            update as user new compliancequest__SQX_Controlled_Document__c(Id = recordId,
                compliancequest__What_Changed__c = String.isBlank(whatChanged) ? null : whatChanged.trim().left(32768),
                compliancequest__Change_Scope__c = String.isBlank(changeScope) ? null : changeScope);
        } catch (DmlException e) { throw new AuraHandledException(e.getDmlMessage(0)); }
        return getView(recordId);
    }

    /** Sends the draft for approval the way CQ's own button does: its Activity Code is set to submitforapproval. */
    @AuraEnabled
    public static View submit(Id recordId) {
        compliancequest__SQX_Controlled_Document__c d = load(recordId);
        requireAuthor(d);
        View v = getView(recordId);
        if (!v.blockers.isEmpty()) { throw new AuraHandledException(v.blockers[0]); }
        try {
            update as user new compliancequest__SQX_Controlled_Document__c(Id = recordId, compliancequest__Activity_Code__c = 'submitforapproval');
        } catch (DmlException e) { throw new AuraHandledException(e.getDmlMessage(0)); }
        return getView(recordId);
    }

    static void requireAuthor(compliancequest__SQX_Controlled_Document__c d) {
        if (d.compliancequest__Document_Status__c != 'Draft' || String.isNotBlank(d.compliancequest__Approval_Status__c)) {
            throw new AuraHandledException('Only a draft that is not already in approval can be changed here.');
        }
        if (d.OwnerId != UserInfo.getUserId() && !CqAccess.isAdmin()) { throw new AuraHandledException('Only ' + d.Owner.Name + ', the author, can change this draft.'); }
    }

    static compliancequest__SQX_Controlled_Document__c load(Id recordId) {
        return [SELECT Id, Name, OwnerId, Owner.Name, CreatedDate, compliancequest__Title__c, compliancequest__Document_Number__c, compliancequest__Revision__c,
                       compliancequest__Document_Category__c, compliancequest__Description__c, compliancequest__Document_Status__c,
                       compliancequest__Approval_Status__c, compliancequest__What_Changed__c, compliancequest__Change_Scope__c,
                       compliancequest__SQX_Approval_Matrix__c, compliancequest__SQX_Approval_Matrix__r.Name, compliancequest__Effective_Date__c,
                       compliancequest__Date_Approved__c, compliancequest__Next_Review_Date__c, compliancequest__Pending_Document_Training__c,
                       compliancequest__Content_Reference__c
                FROM compliancequest__SQX_Controlled_Document__c WHERE Id = :recordId];
    }
}
