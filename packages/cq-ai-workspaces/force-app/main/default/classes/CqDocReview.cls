/**
 * CqDocReview: the review and approve workspace for a Controlled Document (c-cq-doc-review), step 2 of document control
 * (Lou, 3 Dec 2026). What Changed, Content, Who Is Affected (the training the document brings), Approve (signed) and
 * Release. getView reads everything the five steps show; saveChange and submit are the author's two actions; approving and
 * sending back go through CqApprovals.act (the step's own signature), so there is one way to sign.
 * Send for Approval creates CQ's Document Release Approval through the engine, with the approvers from the document's matrix.
 * Release: after the last approval the document is Pre-Release; the author can release it on a chosen date.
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
        v.canEdit = d.compliancequest__Document_Status__c == 'Draft' && (String.isBlank(d.compliancequest__Approval_Status__c) || d.compliancequest__Approval_Status__c == 'Rejected')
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
        if (v.inApproval) { v.canEdit = false; }
        v.blockers = blockers(d, v);
        return v;
    }

    /** What stops a draft going for approval: a file, someone to approve, and the change written down (from the second revision on). */
    static List<String> blockers(compliancequest__SQX_Controlled_Document__c d, View v) {
        List<String> b = new List<String>();
        if (d.compliancequest__Document_Status__c != 'Draft' || (String.isNotBlank(d.compliancequest__Approval_Status__c) && d.compliancequest__Approval_Status__c != 'Rejected')) { return b; }
        if (!v.hasFile) { b.add('Add the file for this document.'); }
        if (v.inApproval) { b.add('It is already waiting for approval.'); }
        if (d.compliancequest__SQX_Approval_Matrix__c == null) { b.add('This document has no approval matrix. It is chosen when the document is made.'); }
        if (v.prevId != null && String.isBlank(d.compliancequest__What_Changed__c)) { b.add('Say what changed from ' + v.prevName + '.'); }
        // Reviews (Lou, 3 Dec 2026): a review in progress must be completed first. Open comments do not block approval.
        for (compliancequest__SQX_Record_Review__c r : [
                SELECT compliancequest__Status__c FROM compliancequest__SQX_Record_Review__c
                WHERE compliancequest__SQX_Controlled_Document__c = :d.Id ORDER BY CreatedDate DESC LIMIT 1]) {
            if (r.compliancequest__Status__c == 'In Progress') { b.add('Complete the review first.'); }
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

    /**
     * Sends the draft for approval through CQ's approval engine (Lou, 3 Dec 2026). CQ's own Submit save does nothing on a draft here,
     * so the Document Release Approval is created the way CqFarCommittee creates its approvals (CqApprovalGateway), one open step
     * per step of the approval matrix chosen when the document was made. The matrix is decided before this point.
     */
    @AuraEnabled
    public static View submit(Id recordId) {
        compliancequest__SQX_Controlled_Document__c d = load(recordId);
        requireAuthor(d);
        View v = getView(recordId);
        if (!v.blockers.isEmpty()) { throw new AuraHandledException(v.blockers[0]); }
        List<cqext__CQAPR_Approval_Step__c> steps = new List<cqext__CQAPR_Approval_Step__c>();
        for (compliancequest__SQX_Approval_Matrix_Step__c m : [
                SELECT compliancequest__Step__c, compliancequest__SQX_User__c, compliancequest__SQX_Job_Function__c
                FROM compliancequest__SQX_Approval_Matrix_Step__c
                WHERE compliancequest__SQX_Approval_Matrix__c = :d.compliancequest__SQX_Approval_Matrix__c
                ORDER BY compliancequest__Step__c, CreatedDate LIMIT 50]) {
            if (m.compliancequest__SQX_User__c == null) { throw new AuraHandledException('Step ' + m.compliancequest__Step__c + ' of the approval matrix has no person. Choose a person for every step.'); }
            steps.add(new cqext__CQAPR_Approval_Step__c(
                cqext__Step__c = m.compliancequest__Step__c, cqext__CQAPR_Assignee_User__c = m.compliancequest__SQX_User__c,
                cqext__Assignee_Id__c = m.compliancequest__SQX_User__c, cqext__CQAPR_Job_Function__c = m.compliancequest__SQX_Job_Function__c));
        }
        if (steps.isEmpty()) { throw new AuraHandledException('The approval matrix ' + v.matrix + ' has no approvers.'); }
        cqext__CQAPR_Approval__c approval = new cqext__CQAPR_Approval__c(
            cqext__Approval_Record__c = 'Controlled Document', cqext__Approval_Type__c = 'Document Release Approval',
            cqext__Main_Record_Id__c = String.valueOf(recordId), cqext__Child_Record_Id__c = String.valueOf(recordId));
        try {
            ((CqApprovalGateway) Type.forName('CqApprovalBridge').newInstance()).submit(d, approval, steps);
        } catch (Exception e) { throw new AuraHandledException(e.getMessage()); }
        View after = getView(recordId);
        if (!after.inApproval) { throw new AuraHandledException('CQ Approvals did not accept the submission.'); }
        List<String> people = new List<String>();
        for (Step s : after.steps) { people.add(s.person); }
        CqDocAudit.note(d.Id, d.Name, CqDocAudit.SENT_FOR_APPROVAL, 'Sent to ' + String.join(people, ', ') + ' (matrix ' + v.matrix + ')');
        return after;
    }

    static void requireAuthor(compliancequest__SQX_Controlled_Document__c d) {
        if (d.compliancequest__Document_Status__c != 'Draft' || (String.isNotBlank(d.compliancequest__Approval_Status__c) && d.compliancequest__Approval_Status__c != 'Rejected')) {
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
