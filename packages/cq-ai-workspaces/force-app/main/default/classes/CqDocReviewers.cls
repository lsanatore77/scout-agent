/**
 * CqDocReviewers: the review step of document control (Lou, 3 Dec 2026). The author asks people to review the file (or chooses no
 * reviewers), reviewers comment on pages, the author answers each comment (Merged or Not Accepted) and completes the review.
 * CQ's own review records (review, reviewer) are kept behind the scenes through CqReviewApi; CQ refuses a direct save of its
 * comment record, so the comments live in CqDocComment__c (our own object).
 */
public with sharing class CqDocReviewers {
    public class Rv { @AuraEnabled public Id id; @AuraEnabled public String who; @AuraEnabled public String status; @AuraEnabled public Boolean mine = false; }
    public class Cmt {
        @AuraEnabled public Id id; @AuraEnabled public Integer num; @AuraEnabled public String text; @AuraEnabled public String who;
        @AuraEnabled public Datetime at; @AuraEnabled public Integer page; @AuraEnabled public Decimal x; @AuraEnabled public Decimal y;
        @AuraEnabled public Boolean resolved = false; @AuraEnabled public String decision; @AuraEnabled public String decidedBy;
    }
    public class State {
        @AuraEnabled public Id reviewId; @AuraEnabled public String status;
        @AuraEnabled public List<Rv> reviewers = new List<Rv>();
        @AuraEnabled public List<Cmt> comments = new List<Cmt>();
        @AuraEnabled public Integer openCount = 0;
        @AuraEnabled public Id myReviewerId; @AuraEnabled public String myStatus;
        @AuraEnabled public Boolean canAsk = false;
        @AuraEnabled public Boolean canComment = false;    // a reviewer whose review is open
        @AuraEnabled public Boolean canDecide = false;     // the author, on a draft
        @AuraEnabled public Boolean canComplete = false;   // the author, while the review is in progress
        @AuraEnabled public String submissionNote;
    }

    @AuraEnabled
    public static State getState(Id recordId) {
        compliancequest__SQX_Controlled_Document__c d = doc(recordId);
        State s = new State();
        Id me = UserInfo.getUserId();
        Boolean author = d.OwnerId == me || CqAccess.isAdmin();
        List<compliancequest__SQX_Record_Review__c> rs = [
            SELECT Id, compliancequest__Status__c, compliancequest__Submission_Comment__c FROM compliancequest__SQX_Record_Review__c
            WHERE compliancequest__SQX_Controlled_Document__c = :recordId ORDER BY CreatedDate DESC LIMIT 1];
        if (rs.isEmpty()) {
            s.status = 'none';
            s.canAsk = author && d.compliancequest__Document_Status__c == 'Draft' && String.isBlank(d.compliancequest__Approval_Status__c)
                && String.isNotBlank(d.compliancequest__Content_Reference__c);
            return s;
        }
        compliancequest__SQX_Record_Review__c r = rs[0];
        s.reviewId = r.Id; s.status = r.compliancequest__Status__c; s.submissionNote = r.compliancequest__Submission_Comment__c;
        Boolean live = r.compliancequest__Status__c == 'In Progress';
        for (compliancequest__SQX_Record_Reviewer__c v : [
                SELECT Id, compliancequest__SQX_Reviewer__c, compliancequest__SQX_Reviewer__r.Name, compliancequest__User_Queue_Name__c, compliancequest__Review_Status__c
                FROM compliancequest__SQX_Record_Reviewer__c WHERE compliancequest__SQX_Record_Review__c = :r.Id ORDER BY CreatedDate LIMIT 200]) {
            if (v.compliancequest__Review_Status__c == 'Reassigned' || v.compliancequest__Review_Status__c == 'Cancelled') { continue; }
            Rv x = new Rv(); x.id = v.Id; x.who = v.compliancequest__SQX_Reviewer__r.Name != null ? v.compliancequest__SQX_Reviewer__r.Name : v.compliancequest__User_Queue_Name__c;
            x.status = v.compliancequest__Review_Status__c; x.mine = v.compliancequest__SQX_Reviewer__c == me;
            s.reviewers.add(x);
            if (x.mine) { s.myReviewerId = v.Id; s.myStatus = v.compliancequest__Review_Status__c; }
        }
        Integer n = 0;
        for (CqDocComment__c c : [
                SELECT Id, CreatedDate, CreatedBy.Name, Comment__c, Page__c, X__c, Y__c, Status__c, Decision__c, DecidedBy__r.Name
                FROM CqDocComment__c WHERE Document__c = :recordId AND Review__c = :String.valueOf(r.Id) ORDER BY CreatedDate, Id LIMIT 500]) {
            Cmt m = new Cmt(); n++; m.num = n; m.id = c.Id; m.text = c.Comment__c; m.who = c.CreatedBy.Name; m.at = c.CreatedDate;
            m.resolved = c.Status__c == 'Resolved';
            if (c.Page__c != null && c.X__c != null && c.Y__c != null) { m.page = Integer.valueOf(c.Page__c); m.x = c.X__c; m.y = c.Y__c; }
            m.decision = c.Decision__c; m.decidedBy = c.DecidedBy__r.Name;
            if (!m.resolved) { s.openCount++; }
            s.comments.add(m);
        }
        s.canComment = live && s.myStatus == 'Open';
        s.canDecide = author && d.compliancequest__Document_Status__c == 'Draft';
        s.canComplete = author && live;
        return s;
    }

    @AuraEnabled
    public static State requestReview(Id recordId, List<Id> reviewerIds, String note, Integer allowedDays) {
        compliancequest__SQX_Controlled_Document__c d = doc(recordId);
        author(d);
        if (d.compliancequest__Document_Status__c != 'Draft' || String.isNotBlank(d.compliancequest__Approval_Status__c)) {
            throw new AuraHandledException('Only a draft that is not already in review or approval can be sent for review.');
        }
        if (String.isBlank(d.compliancequest__Content_Reference__c)) { throw new AuraHandledException('Add the file for this document first.'); }
        if (reviewerIds == null || reviewerIds.isEmpty()) { throw new AuraHandledException('Choose at least one reviewer, or choose No Reviewers.'); }
        Set<Id> seen = new Set<Id>();
        for (Id u : reviewerIds) {
            if (u == d.OwnerId) { throw new AuraHandledException('The author cannot review their own document.'); }
            seen.add(u);
        }
        callApi('submit', new Map<String, Object>{
            'parentId' => d.Id, 'parentName' => d.Name, 'contentId' => d.compliancequest__Content_Reference__c,
            'reviewerIds' => new List<Id>(seen), 'note' => String.isBlank(note) ? null : note.trim().left(32768), 'allowedDays' => allowedDays });
        State after = getState(recordId);
        List<String> names = new List<String>();
        for (Rv x : after.reviewers) { names.add(x.who); }
        CqDocAudit.note(d.Id, d.Name, CqDocAudit.SENT_FOR_REVIEW, 'Sent to ' + String.join(names, ', ') + (String.isBlank(note) ? '' : ': ' + note.trim()));
        return after;
    }

    @AuraEnabled
    public static State addComment(Id recordId, Integer page, Decimal x, Decimal y, String text) {
        State s = getState(recordId);
        if (!s.canComment) { throw new AuraHandledException('Only a reviewer whose review is open can comment.'); }
        if (String.isBlank(text)) { throw new AuraHandledException('Write the comment first.'); }
        CqDocComment__c c = new CqDocComment__c(Document__c = recordId, Review__c = String.valueOf(s.reviewId),
            Comment__c = text.trim().left(32768), Status__c = 'Open');
        if (page != null && page > 0 && x != null && y != null) { c.Page__c = page; c.X__c = x.setScale(3); c.Y__c = y.setScale(3); }
        try { insert c; } catch (DmlException e) { throw new AuraHandledException(e.getDmlMessage(0)); }
        return getState(recordId);
    }

    @AuraEnabled
    public static State decide(Id recordId, Id commentId, Boolean merged, String note) {
        compliancequest__SQX_Controlled_Document__c d = doc(recordId);
        author(d);
        if (merged != true && String.isBlank(note)) { throw new AuraHandledException('Say why this comment is not accepted.'); }
        CqDocComment__c c;
        try { c = [SELECT Id, Document__c FROM CqDocComment__c WHERE Id = :commentId LIMIT 1]; }
        catch (QueryException e) { throw new AuraHandledException('That comment was not found.'); }
        if (c.Document__c != recordId) { throw new AuraHandledException('That comment is not on this document.'); }
        c.Decision__c = (merged == true ? 'Merged' : 'Not accepted') + (String.isBlank(note) ? '' : ': ' + note.trim().left(2000));
        c.Status__c = 'Resolved'; c.DecidedBy__c = UserInfo.getUserId();
        try { update c; } catch (DmlException e) { throw new AuraHandledException(e.getDmlMessage(0)); }
        return getState(recordId);
    }

    @AuraEnabled
    public static State finishMine(Id recordId, String note) {
        State s = getState(recordId);
        if (s.myReviewerId == null || s.myStatus != 'Open') { throw new AuraHandledException('You have no open review on this document.'); }
        callApi('reviewer', new Map<String, Object>{ 'reviewerId' => String.valueOf(s.myReviewerId), 'note' => note });
        CqDocAudit.note(recordId, doc(recordId).Name, CqDocAudit.REVIEWER_FINISHED, 'Finished their review' + (String.isBlank(note) ? '' : ': ' + note.trim()));
        return getState(recordId);
    }

    @AuraEnabled
    public static State complete(Id recordId, String note) {
        compliancequest__SQX_Controlled_Document__c d = doc(recordId);
        author(d);
        State s = getState(recordId);
        if (!s.canComplete) { throw new AuraHandledException('There is no review in progress to complete.'); }
        callApi('complete', new Map<String, Object>{ 'reviewId' => String.valueOf(s.reviewId), 'note' => String.isBlank(note) ? 'Review complete.' : note });
        CqDocAudit.note(d.Id, d.Name, CqDocAudit.REVIEW_COMPLETED, String.isBlank(note) ? 'Review complete.' : note.trim());
        return getState(recordId);
    }

    /** CQ's review API lives in CqReviewApi, reached by name so no class an LWC imports depends on CQ's managed class. */
    static void callApi(String action, Map<String, Object> args) {
        try { ((Callable) Type.forName('CqReviewApi').newInstance()).call(action, args); }
        catch (Exception e) { throw new AuraHandledException(e.getMessage()); }
    }

    static void author(compliancequest__SQX_Controlled_Document__c d) {
        if (d.OwnerId != UserInfo.getUserId() && !CqAccess.isAdmin()) { throw new AuraHandledException('Only ' + d.Owner.Name + ', the author, can do this.'); }
    }

    static compliancequest__SQX_Controlled_Document__c doc(Id recordId) {
        return [SELECT Id, Name, OwnerId, Owner.Name, compliancequest__Document_Status__c, compliancequest__Approval_Status__c, compliancequest__Content_Reference__c
                FROM compliancequest__SQX_Controlled_Document__c WHERE Id = :recordId];
    }
}
