/**
 * CqDocReviewers: asking for a review of a draft Controlled Document, and the comments reviewers leave on its pages
 * (Lou, 3 Dec 2026). Reviewers comment; they never change the file. The author resolves each comment (Merged or Not
 * Accepted, with a note), completes the review, and only then sends the draft for approval.
 * It runs on CQ's own review records through CQ's global API (CQ_Record_Review_API), so CQ's audit trail and rules apply:
 * Record Review (one per review), Record Reviewer (one per reviewer), Review Comment (one per comment, with the author's
 * answer saved as a reply). A comment's page and spot are kept in its Annotation Id as p{page}@{x},{y} (page from 1, x and y
 * as 0 to 1 across and down the page image).
 */
public with sharing class CqDocReviewers {
    public class Rv { @AuraEnabled public Id id; @AuraEnabled public String who; @AuraEnabled public String status; @AuraEnabled public Boolean mine = false; }
    public class Cmt {
        @AuraEnabled public Id id; @AuraEnabled public Integer num; @AuraEnabled public String text; @AuraEnabled public String who;
        @AuraEnabled public Datetime at; @AuraEnabled public Integer page; @AuraEnabled public Decimal x; @AuraEnabled public Decimal y;
        @AuraEnabled public Boolean resolved = false; @AuraEnabled public String decision; @AuraEnabled public String decidedBy;
    }
    public class State {
        @AuraEnabled public Id reviewId; @AuraEnabled public String status;          // none, In Progress, Completed, Recalled
        @AuraEnabled public List<Rv> reviewers = new List<Rv>();
        @AuraEnabled public List<Cmt> comments = new List<Cmt>();
        @AuraEnabled public Integer openCount = 0;
        @AuraEnabled public Id myReviewerId; @AuraEnabled public String myStatus;   // set when the user is a reviewer
        @AuraEnabled public Boolean canAsk = false;        // the author of a draft with a file and no review under way
        @AuraEnabled public Boolean canComment = false;    // a reviewer whose review is open
        @AuraEnabled public Boolean canDecide = false;     // the author
        @AuraEnabled public Boolean canComplete = false;   // the author, review in progress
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
        Map<Id, Cmt> byId = new Map<Id, Cmt>(); List<compliancequest__SQX_Review_Comment__c> replies = new List<compliancequest__SQX_Review_Comment__c>();
        Integer n = 0;
        for (compliancequest__SQX_Review_Comment__c c : [
                SELECT Id, CreatedDate, CreatedBy.Name, compliancequest__Review_Comment__c, compliancequest__Annotation_Id__c, compliancequest__Status__c,
                       compliancequest__SQX_Reply_To__c FROM compliancequest__SQX_Review_Comment__c
                WHERE compliancequest__SQX_Record_Review__c = :r.Id ORDER BY CreatedDate, Id LIMIT 500]) {
            if (c.compliancequest__SQX_Reply_To__c != null) { replies.add(c); continue; }
            Cmt m = new Cmt(); n++; m.num = n; m.id = c.Id; m.text = c.compliancequest__Review_Comment__c; m.who = c.CreatedBy.Name; m.at = c.CreatedDate;
            m.resolved = c.compliancequest__Status__c == 'Resolved';
            place(m, c.compliancequest__Annotation_Id__c);
            if (!m.resolved) { s.openCount++; }
            byId.put(c.Id, m); s.comments.add(m);
        }
        for (compliancequest__SQX_Review_Comment__c c : replies) {
            Cmt m = byId.get(c.compliancequest__SQX_Reply_To__c);
            if (m != null) { m.decision = c.compliancequest__Review_Comment__c; m.decidedBy = c.CreatedBy.Name; }
        }
        s.canComment = live && s.myStatus == 'Open';
        s.canDecide = author && d.compliancequest__Document_Status__c == 'Draft';
        s.canComplete = author && live;
        return s;
    }

    /** "p3@0.25,0.4" becomes page 3, x 0.25, y 0.4. A comment without a spot has no page. */
    static void place(Cmt m, String ann) {
        if (String.isBlank(ann) || !ann.startsWith('p') || !ann.contains('@')) { return; }
        try {
            String pg = ann.substring(1, ann.indexOf('@')); List<String> xy = ann.substring(ann.indexOf('@') + 1).split(',');
            m.page = Integer.valueOf(pg); m.x = Decimal.valueOf(xy[0]); m.y = Decimal.valueOf(xy[1]);
        } catch (Exception e) { m.page = null; }
    }

    /** The author asks for a review. An empty reviewer list is refused: "No reviewers" is the author going straight to approval. */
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
        return getState(recordId);
    }

    /** A reviewer leaves a comment on a spot on a page (page from 1; x and y from 0 to 1). */
    @AuraEnabled
    public static State addComment(Id recordId, Integer page, Decimal x, Decimal y, String text) {
        State s = getState(recordId);
        if (!s.canComment) { throw new AuraHandledException('Only a reviewer whose review is open can comment.'); }
        if (String.isBlank(text)) { throw new AuraHandledException('Write the comment first.'); }
        String ann = null;
        if (page != null && page > 0 && x != null && y != null) {
            ann = 'p' + page + '@' + String.valueOf(x.setScale(3)) + ',' + String.valueOf(y.setScale(3));
        }
        try {
            insert as user new compliancequest__SQX_Review_Comment__c(compliancequest__SQX_Record_Review__c = s.reviewId,
                compliancequest__Review_Comment__c = text.trim().left(32768), compliancequest__Annotation_Id__c = ann);
        } catch (DmlException e) { throw new AuraHandledException(e.getDmlMessage(0)); }
        return getState(recordId);
    }

    /** The author answers a comment: merged into the file, or not accepted. The answer is saved as a reply and the comment is Resolved. */
    @AuraEnabled
    public static State decide(Id recordId, Id commentId, Boolean merged, String note) {
        compliancequest__SQX_Controlled_Document__c d = doc(recordId);
        author(d);
        if (merged != true && String.isBlank(note)) { throw new AuraHandledException('Say why this comment is not accepted.'); }
        compliancequest__SQX_Review_Comment__c c;
        try {
            c = [SELECT Id, compliancequest__SQX_Record_Review__c, compliancequest__SQX_Record_Review__r.compliancequest__SQX_Controlled_Document__c
                 FROM compliancequest__SQX_Review_Comment__c WHERE Id = :commentId AND compliancequest__SQX_Reply_To__c = null LIMIT 1];
        } catch (QueryException e) { throw new AuraHandledException('That comment was not found.'); }
        if (c.compliancequest__SQX_Record_Review__r.compliancequest__SQX_Controlled_Document__c != recordId) { throw new AuraHandledException('That comment is not on this document.'); }
        String answer = (merged == true ? 'Merged' : 'Not accepted') + (String.isBlank(note) ? '' : ': ' + note.trim().left(2000));
        try {
            insert as user new compliancequest__SQX_Review_Comment__c(compliancequest__SQX_Record_Review__c = c.compliancequest__SQX_Record_Review__c,
                compliancequest__SQX_Reply_To__c = c.Id, compliancequest__Review_Comment__c = answer);
            update as user new compliancequest__SQX_Review_Comment__c(Id = c.Id, compliancequest__Status__c = 'Resolved',
                compliancequest__SQX_Resolved_By__c = UserInfo.getUserId(), compliancequest__Resolved_Date__c = System.now());
        } catch (DmlException e) { throw new AuraHandledException(e.getDmlMessage(0)); }
        return getState(recordId);
    }

    /** A reviewer says they have finished reviewing. */
    @AuraEnabled
    public static State finishMine(Id recordId, String note) {
        State s = getState(recordId);
        if (s.myReviewerId == null || s.myStatus != 'Open') { throw new AuraHandledException('You have no open review on this document.'); }
        callApi('reviewer', new Map<String, Object>{ 'reviewerId' => String.valueOf(s.myReviewerId), 'note' => note });
        return getState(recordId);
    }

    /** The author closes the review so the draft goes back to Draft, ready to be merged and sent for approval. */
    @AuraEnabled
    public static State complete(Id recordId, String note) {
        compliancequest__SQX_Controlled_Document__c d = doc(recordId);
        author(d);
        State s = getState(recordId);
        if (!s.canComplete) { throw new AuraHandledException('There is no review in progress to complete.'); }
        callApi('complete', new Map<String, Object>{ 'reviewId' => String.valueOf(s.reviewId), 'note' => String.isBlank(note) ? 'Review complete.' : note });
        return getState(recordId);
    }

    /** CQ's review API is reached by name (see CqReviewApi) so no class a component imports depends on CQ's managed class. */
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
