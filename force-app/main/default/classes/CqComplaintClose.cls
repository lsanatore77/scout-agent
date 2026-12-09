/**
 * CQ.AI Complaint workspace, steps 4 and 5 (boards ComplaintRespond and ComplaintClose, Lou 3 Dec).
 * Step 4: a reply to the customer, drafted by rule from the complaint and its investigation, edited by the person,
 * emailed to the complaint's contact and kept on the complaint (or marked No Reply Needed with a reason).
 * Step 5: CQ's own Close. The checklist, a closing summary and a Conclusion Code (CQ will not close without one),
 * then close now, or send to an approver who closes it or sends it back. A signature is asked when CQ's policy asks.
 */
public with sharing class CqComplaintClose {
    public class Code {
        @AuraEnabled public Id id; @AuraEnabled public String name; @AuraEnabled public String category;
    }
    public class Person {
        @AuraEnabled public Id id; @AuraEnabled public String name;
    }
    public class Check {
        @AuraEnabled public String label; @AuraEnabled public String detail; @AuraEnabled public Boolean done = false;
        @AuraEnabled public Integer step;   // the workspace step to go to when it is not done
    }
    public class State {
        // step 4
        @AuraEnabled public String replyStatus;         // 'Draft', 'Sent', 'No Reply'
        @AuraEnabled public Id contactId; @AuraEnabled public String contactName; @AuraEnabled public String contactTitle;
        @AuraEnabled public String contactEmail; @AuraEnabled public String subject; @AuraEnabled public String body;
        @AuraEnabled public Boolean saved = false;      // the letter on screen is the one kept on the complaint (else a fresh draft)
        @AuraEnabled public String draftedFrom; @AuraEnabled public Datetime sentOn; @AuraEnabled public String sentBy;
        @AuraEnabled public String noReplyReason; @AuraEnabled public String myName;
        // step 5
        @AuraEnabled public List<Check> checks = new List<Check>();
        @AuraEnabled public Boolean allDone = false;
        @AuraEnabled public String summary; @AuraEnabled public Id codeId; @AuraEnabled public String codeName;
        @AuraEnabled public Boolean codeSuggested = false; @AuraEnabled public String codeWhy;
        @AuraEnabled public List<Code> codes = new List<Code>();
        @AuraEnabled public List<Person> approvers = new List<Person>();
        @AuraEnabled public Boolean canWork = false; @AuraEnabled public Boolean canClose = false; @AuraEnabled public Boolean iAmApprover = false;
        @AuraEnabled public Boolean asked = false; @AuraEnabled public String askedBy; @AuraEnabled public String approverName;
        @AuraEnabled public Id approverId;
        @AuraEnabled public Boolean closed = false; @AuraEnabled public String closedBy; @AuraEnabled public Date closedOn;
        @AuraEnabled public String stage; @AuraEnabled public String status;
        @AuraEnabled public Boolean signRequired = false; @AuraEnabled public Boolean signComment = false; @AuraEnabled public String signPurpose;
        @AuraEnabled public String complaintName;
    }
    public class Result {
        @AuraEnabled public String message; @AuraEnabled public State state; @AuraEnabled public Boolean signed = false;
    }

    @AuraEnabled
    public static State getState(Id recordId) {
        compliancequest__SQX_Complaint__c c = complaint(recordId);
        CqComplaintWorkspace.View v = CqComplaintWorkspace.getView(recordId);
        State s = new State();
        s.complaintName = c.Name; s.stage = c.compliancequest__Record_Stage__c; s.status = c.compliancequest__Status__c;
        s.myName = UserInfo.getName();
        s.canWork = v.canWork;
        s.contactId = c.compliancequest__SQX_External_Contact__c; s.contactName = c.compliancequest__SQX_External_Contact__r?.Name;
        s.contactTitle = c.compliancequest__SQX_External_Contact__r?.Title; s.contactEmail = c.compliancequest__SQX_External_Contact__r?.Email;
        s.replyStatus = c.Reply_Status__c == 'Sent' ? 'Sent' : c.Reply_Status__c == 'No Reply' ? 'No Reply' : 'Draft';
        s.sentOn = c.Reply_Sent_On__c; s.sentBy = c.Reply_Sent_By__r?.Name; s.noReplyReason = c.Reply_Note__c;
        s.draftedFrom = v.invName;
        if (String.isNotBlank(c.Reply_Body__c)) {
            s.saved = true; s.subject = c.Reply_Subject__c; s.body = c.Reply_Body__c;
        } else {
            s.subject = subjectFor(c); s.body = letter(c, v);
        }
        // step 5
        s.checks = checks(c, v, s);
        s.allDone = true;
        for (Check k : s.checks) { if (!k.done) { s.allDone = false; } }
        s.summary = String.isNotBlank(c.compliancequest__Closure_Comment__c) ? c.compliancequest__Closure_Comment__c : summaryFor(c, v, s);
        s.codes = codes();
        s.codeId = c.compliancequest__SQX_Conclusion_Code__c;
        if (s.codeId != null) { for (Code k : s.codes) { if (k.id == s.codeId) { s.codeName = k.name; } } }
        else { suggestCode(s, c, v); }
        s.closed = c.compliancequest__Status__c == 'Closed';
        s.closedBy = c.compliancequest__Closed_By__c; s.closedOn = c.compliancequest__Close_Date__c;
        s.asked = c.Close_Asked__c == true && !s.closed;
        s.approverId = c.compliancequest__Closure_Review_By__c; s.approverName = c.compliancequest__Closure_Review_By__r?.Name;
        s.askedBy = c.Close_Asked_By__r?.Name;
        s.iAmApprover = s.asked && s.approverId == UserInfo.getUserId();
        Boolean mine = c.OwnerId == UserInfo.getUserId() || CqAccess.isAdmin();
        s.canClose = !s.closed && ((mine && !s.asked) || s.iAmApprover || (s.asked && CqAccess.isAdmin()));
        if (!s.closed && mine) { s.approvers = approvers(c.OwnerId); }
        if (!s.closed) {
            CqEsign.Policy p = CqEsign.policyFor(recordId, 'close');
            s.signRequired = p.required; s.signComment = p.comment; s.signPurpose = p.purpose;
        }
        return s;
    }

    // ------------------------------------------------------------ step 4

    /** Keeps the letter as written; the status stays Draft until it is sent. */
    @AuraEnabled
    public static State saveReply(Id recordId, String subject, String body) {
        requireWork(recordId);
        if (replyDone(recordId)) { throw fail('The reply is already settled; it cannot be changed.'); }
        save(new compliancequest__SQX_Complaint__c(Id = recordId, Reply_Subject__c = (subject == null ? '' : subject).left(255), Reply_Body__c = body, Reply_Status__c = 'Draft'));
        return getState(recordId);
    }

    /** Throws away the kept letter and writes it again from the complaint as it is now. */
    @AuraEnabled
    public static State writeAgain(Id recordId) {
        requireWork(recordId);
        if (replyDone(recordId)) { throw fail('The reply is already settled; it cannot be changed.'); }
        save(new compliancequest__SQX_Complaint__c(Id = recordId, Reply_Subject__c = null, Reply_Body__c = null, Reply_Status__c = 'Draft'));
        return getState(recordId);
    }

    /** Emails the letter to the complaint's contact and keeps it, with who sent it and when, on the complaint. */
    @AuraEnabled
    public static Result sendReply(Id recordId, String subject, String body) {
        requireWork(recordId);
        if (replyDone(recordId)) { throw fail('The reply is already settled.'); }
        if (String.isBlank(subject)) { throw fail('Add a subject.'); }
        if (String.isBlank(body)) { throw fail('Write the letter.'); }
        compliancequest__SQX_Complaint__c c = complaint(recordId);
        String to = c.compliancequest__SQX_External_Contact__r?.Email;
        if (c.compliancequest__SQX_External_Contact__c == null) { throw fail('This complaint has no contact to reply to. Add one on the complaint, or choose No Reply Needed.'); }
        if (String.isBlank(to)) { throw fail(c.compliancequest__SQX_External_Contact__r.Name + ' has no email address on the contact.'); }
        Messaging.SingleEmailMessage m = new Messaging.SingleEmailMessage();
        m.setToAddresses(new List<String>{ to }); m.setSubject(subject.left(255)); m.setPlainTextBody(body);
        m.setSaveAsActivity(false); m.setReplyTo(UserInfo.getUserEmail()); m.setSenderDisplayName(UserInfo.getName());
        Savepoint sp = Database.setSavepoint();
        try {
            save(new compliancequest__SQX_Complaint__c(Id = recordId, Reply_Subject__c = subject.left(255), Reply_Body__c = body, Reply_Status__c = 'Sent',
                Reply_Sent_On__c = Datetime.now(), Reply_Sent_By__c = UserInfo.getUserId(), Reply_Note__c = null));
            List<Messaging.SendEmailResult> r = Messaging.sendEmail(new List<Messaging.SingleEmailMessage>{ m }, false);
            if (!r[0].isSuccess()) { throw fail('The email was not sent: ' + r[0].getErrors()[0].getMessage()); }
        } catch (AuraHandledException e) {
            Database.rollback(sp); throw e;
        } catch (Exception e) {
            Database.rollback(sp); throw fail('The email was not sent: ' + e.getMessage());
        }
        Result res = new Result(); res.message = 'Reply sent to ' + c.compliancequest__SQX_External_Contact__r.Name + '.'; res.state = getState(recordId);
        return res;
    }

    /** No reply is owed: the customer asked not to be contacted, or was answered another way. A reason is kept. */
    @AuraEnabled
    public static State noReply(Id recordId, String reason) {
        requireWork(recordId);
        if (replyDone(recordId)) { throw fail('The reply is already settled.'); }
        if (String.isBlank(reason)) { throw fail('Say why no reply is needed.'); }
        save(new compliancequest__SQX_Complaint__c(Id = recordId, Reply_Status__c = 'No Reply', Reply_Note__c = reason.trim().left(255),
            Reply_Sent_On__c = Datetime.now(), Reply_Sent_By__c = UserInfo.getUserId()));
        return getState(recordId);
    }

    /** Takes a settled reply back to a draft (a reply that was sent stays in the email; this is for No Reply Needed). */
    @AuraEnabled
    public static State reopenReply(Id recordId) {
        requireWork(recordId);
        compliancequest__SQX_Complaint__c c = complaint(recordId);
        if (c.Reply_Status__c != 'No Reply') { throw fail('Only No Reply Needed can be taken back.'); }
        save(new compliancequest__SQX_Complaint__c(Id = recordId, Reply_Status__c = 'Draft', Reply_Note__c = null, Reply_Sent_On__c = null, Reply_Sent_By__c = null));
        return getState(recordId);
    }

    // ------------------------------------------------------------ step 5

    /** Close now with CQ's own Close. The caller is the owner, the approver it was sent to, or an administrator. */
    @AuraEnabled
    public static Result closeComplaint(Id recordId, String summary, Id codeId, String password, String comment) {
        compliancequest__SQX_Complaint__c c = complaint(recordId);
        if (c.compliancequest__Status__c == 'Closed') { throw fail(c.Name + ' is already closed.'); }
        State s = getState(recordId);
        if (!s.canClose) { throw fail(s.asked ? 'This was sent to ' + s.approverName + ' to close.' : 'Only the complaint\'s owner, or an administrator, can close it.'); }
        for (Check k : s.checks) { if (!k.done) { throw fail(k.label + ' is not done yet: ' + k.detail); } }
        if (String.isBlank(summary)) { throw fail('Write the closing summary.'); }
        if (codeId == null) { throw fail('Choose a Conclusion Code. CQ will not close a complaint without one.'); }
        Result res = new Result();
        Savepoint sp = Database.setSavepoint();
        try {
            res.signed = CqEsign.sign(recordId, 'close', comment, password, true);
        } catch (AuraHandledException e) {
            Database.rollback(sp); throw e;
        }
        try {
            if (c.compliancequest__Status__c == 'Open') {
                update as user new compliancequest__SQX_Complaint__c(Id = recordId, compliancequest__Activity_Code__c = 'complete', compliancequest__Activity_Comment__c = 'Work complete, ready to close.');
            }
            update as user new compliancequest__SQX_Complaint__c(Id = recordId, compliancequest__SQX_Conclusion_Code__c = codeId,
                compliancequest__Closure_Comment__c = summary.trim().left(32768), compliancequest__Activity_Code__c = 'close',
                compliancequest__Activity_Comment__c = summary.trim().left(32768), Close_Asked__c = false);
        } catch (DmlException e) {
            Database.rollback(sp);
            throw fail(c.Name + ' was not closed: ' + e.getDmlMessage(0));
        } catch (SecurityException e) {
            Database.rollback(sp);
            throw fail(c.Name + ' was not closed: you do not have access to change it.');
        }
        compliancequest__SQX_Complaint__c after = complaint(recordId);
        if (after.compliancequest__Status__c != 'Closed') {
            Database.rollback(sp);
            throw fail(c.Name + ' was not closed: CQ kept it ' + after.compliancequest__Status__c + ', so nothing was saved. Close it with CQ\'s Close for now.');
        }
        if (String.isBlank(after.compliancequest__Closure_Comment__c)) {
            try {
                Database.update(new compliancequest__SQX_Complaint__c(Id = recordId, compliancequest__Closure_Comment__c = summary.trim().left(32768)), true, AccessLevel.SYSTEM_MODE);
            } catch (Exception e) { /* the close stands */ }
        }
        res.message = c.Name + ' closed.'; res.state = getState(recordId);
        return res;
    }

    /** Send to an approver: they get edit access and a notice, and close it (or send it back) with the same screen. */
    @AuraEnabled
    public static State sendToApprover(Id recordId, Id approverId, String summary, Id codeId, String note) {
        requireWork(recordId);
        compliancequest__SQX_Complaint__c c = complaint(recordId);
        if (c.compliancequest__Status__c == 'Closed') { throw fail(c.Name + ' is already closed.'); }
        if (approverId == null) { throw fail('Choose who should close it.'); }
        if (approverId == c.OwnerId) { throw fail('CQ does not let the complaint owner review their own closure. Choose someone else.'); }
        Boolean ok = false;
        for (Person p : approvers(c.OwnerId)) { if (p.id == approverId) { ok = true; } }
        if (!ok) { throw fail('That person is not on the approver list.'); }
        State s = getState(recordId);
        for (Check k : s.checks) { if (!k.done) { throw fail(k.label + ' is not done yet: ' + k.detail); } }
        save(new compliancequest__SQX_Complaint__c(Id = recordId, compliancequest__Closure_Review_By__c = approverId, Close_Asked__c = true,
            Close_Asked_By__c = UserInfo.getUserId(), compliancequest__Closure_Comment__c = String.isBlank(summary) ? null : summary.trim().left(32768),
            compliancequest__SQX_Conclusion_Code__c = codeId));
        try {
            insert as system new compliancequest__SQX_Complaint__Share(ParentId = recordId, UserOrGroupId = approverId, AccessLevel = 'Edit', RowCause = 'Manual');
        } catch (Exception e) { /* already shared, or the owner's own sharing covers it */ }
        notify(c, approverId, c.Name + ' is ready for you to close', UserInfo.getName() + ' sent you ' + c.Name + ' to close.' + (String.isBlank(note) ? '' : ' ' + note));
        return getState(recordId);
    }

    /** The approver sends it back to the owner, with a reason. */
    @AuraEnabled
    public static State sendBack(Id recordId, String reason) {
        compliancequest__SQX_Complaint__c c = complaint(recordId);
        State s = getState(recordId);
        if (!s.asked) { throw fail('This was not sent to anyone to close.'); }
        if (!s.iAmApprover && !CqAccess.isAdmin()) { throw fail('Only ' + s.approverName + ' can send it back.'); }
        if (String.isBlank(reason)) { throw fail('Say what needs more work.'); }
        save(new compliancequest__SQX_Complaint__c(Id = recordId, Close_Asked__c = false, compliancequest__Closure_Review_By__c = null));
        notify(c, c.OwnerId, c.Name + ' was sent back', UserInfo.getName() + ' sent ' + c.Name + ' back: ' + reason.trim());
        return getState(recordId);
    }

    /** The owner takes it back from the approver before it is closed. */
    @AuraEnabled
    public static State takeBack(Id recordId) {
        requireWork(recordId);
        save(new compliancequest__SQX_Complaint__c(Id = recordId, Close_Asked__c = false, compliancequest__Closure_Review_By__c = null));
        return getState(recordId);
    }

    // ------------------------------------------------------------ drafting (by rule, not generated: the screen says so)

    @TestVisible
    static String subjectFor(compliancequest__SQX_Complaint__c c) {
        String t = String.isBlank(c.compliancequest__Complaint_Title__c) ? '' : ': ' + c.compliancequest__Complaint_Title__c;
        String lot = String.isBlank(c.compliancequest__Lot_Number__c) ? '' : ', lot ' + c.compliancequest__Lot_Number__c;
        return ('Your report ' + c.Name + t + lot).left(255);
    }

    @TestVisible
    static String letter(compliancequest__SQX_Complaint__c c, CqComplaintWorkspace.View v) {
        String first = firstName(c.compliancequest__SQX_External_Contact__r?.Name);
        List<String> out = new List<String>();
        out.add('Dear ' + (String.isBlank(first) ? 'Customer' : first) + ',');
        out.add('Thank you for reporting ' + (String.isBlank(c.compliancequest__Complaint_Title__c) ? 'this problem' : c.compliancequest__Complaint_Title__c.toLowerCase())
            + (String.isBlank(v.lot) ? '' : ' on lot ' + v.lot) + '. We take every report seriously and have looked into it.');
        out.add('What we found.');
        out.add(found(v));
        out.add('What we are doing.');
        out.add(v.invPlans > 0 ? 'We have put ' + v.invPlans + (v.invPlans == 1 ? ' corrective action' : ' corrective actions') + ' in place so this does not happen again.'
            : 'We are using what we learned to prevent this from happening again.');
        out.add('Please set aside any remaining units from' + (String.isBlank(v.lot) ? ' this order' : ' lot ' + v.lot) + ' and contact us so we can arrange a return.');
        out.add('Sincerely,\n' + UserInfo.getName() + '\nQuality');
        return String.join(out, '\n\n');
    }

    /**
     * What we found, in plain words (Lou, 8 Dec 2026): the investigation's conclusion as a sentence, not its code word
     * ("Confirmed"), then the cause by its root cause code. The causes' own descriptions are internal notes, so they stay out.
     */
    @TestVisible
    static String found(CqComplaintWorkspace.View v) {
        List<String> out = new List<String>();
        String c = v.invConclusion == null ? '' : v.invConclusion.trim();
        if (c == 'Confirmed') { out.add('We confirmed the problem you reported.'); }
        else if (c == 'Not Confirmed') { out.add('We could not confirm the problem you reported.'); }
        else if (c == 'Unverifiable') { out.add('We were not able to verify the problem you reported.'); }
        else if (c == 'Resolved') { out.add('The problem you reported has been resolved.'); }
        List<String> causes = new List<String>();
        if (v.invId != null) {
            for (compliancequest__SQX_Root_Cause__c rc : [SELECT compliancequest__SQX_Root_Cause_Code__r.Name FROM compliancequest__SQX_Root_Cause__c
                    WHERE compliancequest__SQX_Investigation__c = :v.invId AND compliancequest__SQX_Root_Cause_Code__c != null ORDER BY CreatedDate LIMIT 5]) {
                String n = rc.compliancequest__SQX_Root_Cause_Code__r.Name.trim().toLowerCase();
                if (!causes.contains(n)) { causes.add(n); }
            }
        }
        if (!causes.isEmpty()) { out.add('The cause was ' + String.join(causes, ' and ') + '.'); }
        else if (v.invCauses > 0) { out.add('Our investigation identified ' + v.invCauses + (v.invCauses == 1 ? ' cause.' : ' causes.')); }
        return out.isEmpty() ? 'Our investigation is complete.' : String.join(out, ' ');
    }

    @TestVisible
    static String summaryFor(compliancequest__SQX_Complaint__c c, CqComplaintWorkspace.View v, State s) {
        List<String> out = new List<String>();
        out.add(c.Name + (String.isBlank(c.compliancequest__Complaint_Title__c) ? '' : ': ' + c.compliancequest__Complaint_Title__c) + '.');
        if (String.isNotBlank(v.resolution)) { out.add('Classed as ' + v.resolution + (String.isBlank(v.complaintType) ? '' : ', ' + v.complaintType) + '.'); }
        if (v.phrComplete) { out.add('Product history review ' + v.phrName + ' complete.'); }
        if (v.invId != null && v.invComplete) { out.add('Investigation ' + v.invName + ' complete' + (String.isBlank(v.invConclusion) ? '.' : ': ' + v.invConclusion.trim())); }
        if (s.replyStatus == 'Sent') { out.add('Customer reply sent' + (s.sentOn == null ? '.' : ' ' + s.sentOn.date().format() + '.')); }
        else if (s.replyStatus == 'No Reply') { out.add('No customer reply needed: ' + s.noReplyReason); }
        return String.join(out, ' ');
    }

    static List<Check> checks(compliancequest__SQX_Complaint__c c, CqComplaintWorkspace.View v, State s) {
        List<Check> out = new List<Check>();
        // after triage (Lou, 8 Dec 2026): the CQ steps, every one complete and verified on the Verification page (step 2)
        CqComplaintSteps.View sv = CqComplaintSteps.stepsOf(c.Id);
        Check k = new Check(); k.label = 'Every Step Verified'; k.step = 2;
        k.done = sv.allComplete && sv.allVerified;
        k.detail = sv.rows.isEmpty() ? 'No CQ steps on this complaint.'
            : !sv.allComplete ? sv.completeCount + ' of ' + sv.rows.size() + ' steps complete. Each step has to be complete, then verified.'
            : sv.verifiedCount + ' of ' + sv.rows.size() + ' steps verified.';
        out.add(k);
        Check r = new Check(); r.label = 'Customer Reply'; r.step = 1;
        r.done = s.replyStatus == 'Sent' || s.replyStatus == 'No Reply';
        r.detail = s.replyStatus == 'Sent' ? 'Sent' + (s.contactName == null ? '' : ' to ' + s.contactName) + (s.sentOn == null ? '' : ' on ' + s.sentOn.date().format())
            : s.replyStatus == 'No Reply' ? 'No reply needed: ' + s.noReplyReason : 'Send the reply, or mark no reply needed.';
        out.add(r);
        return out;
    }

    static void suggestCode(State s, compliancequest__SQX_Complaint__c c, CqComplaintWorkspace.View v) {
        String story = (' ' + (c.compliancequest__Complaint_Title__c == null ? '' : c.compliancequest__Complaint_Title__c) + ' ' + (c.compliancequest__Description__c == null ? '' : c.compliancequest__Description__c)
            + ' ' + (v.invConclusion == null ? '' : v.invConclusion)).toLowerCase();
        Integer best = 0;
        for (Code k : s.codes) {
            Integer hit = 0;
            for (String w : ((k.name + ' ' + (k.category == null ? '' : k.category)).toLowerCase()).split('[^a-z0-9]+')) { if (w.length() > 3 && story.contains(w)) { hit++; } }
            if (hit > best) { best = hit; s.codeId = k.id; s.codeName = k.name; }
        }
        if (s.codeId != null) { s.codeSuggested = true; s.codeWhy = 'The report and the investigation mention ' + s.codeName.toLowerCase() + '.'; }
    }

    static List<Code> codes() {
        List<Code> out = new List<Code>();
        for (compliancequest__SQX_Defect_Code__c d : [SELECT Id, Name, compliancequest__Defect_Category__c FROM compliancequest__SQX_Defect_Code__c
                                                      WHERE compliancequest__Active__c = true AND RecordType.Name = 'Complaint Related' ORDER BY Name LIMIT 200]) {
            Code k = new Code(); k.id = d.Id; k.name = d.Name; k.category = d.compliancequest__Defect_Category__c; out.add(k);
        }
        return out;
    }

    static List<Person> approvers(Id ownerId) {
        List<Person> out = new List<Person>();
        Set<Id> ids = CqCloser.approverIds(); ids.remove(ownerId);
        for (User u : [SELECT Id, Name FROM User WHERE Id IN :ids ORDER BY Name LIMIT 100]) {
            Person p = new Person(); p.id = u.Id; p.name = u.Name; out.add(p);
        }
        return out;
    }

    // ------------------------------------------------------------ helpers

    static String firstName(String full) { return String.isBlank(full) ? null : full.trim().split(' ')[0]; }

    static Boolean replyDone(Id recordId) {
        String st = complaint(recordId).Reply_Status__c;
        return st == 'Sent' || st == 'No Reply';
    }

    static compliancequest__SQX_Complaint__c complaint(Id recordId) {
        List<compliancequest__SQX_Complaint__c> rows = [
            SELECT Id, Name, OwnerId, compliancequest__Complaint_Title__c, compliancequest__Description__c, compliancequest__Lot_Number__c,
                compliancequest__Record_Stage__c, compliancequest__Status__c, compliancequest__SQX_External_Contact__c,
                compliancequest__SQX_External_Contact__r.Name, compliancequest__SQX_External_Contact__r.Title, compliancequest__SQX_External_Contact__r.Email,
                compliancequest__SQX_Conclusion_Code__c, compliancequest__Closure_Comment__c, compliancequest__Closure_Review_By__c,
                compliancequest__Closure_Review_By__r.Name, compliancequest__Closed_By__c, compliancequest__Close_Date__c,
                Reply_Subject__c, Reply_Body__c, Reply_Status__c, Reply_Sent_On__c, Reply_Sent_By__r.Name, Reply_Note__c,
                Close_Asked__c, Close_Asked_By__r.Name
            FROM compliancequest__SQX_Complaint__c WHERE Id = :recordId LIMIT 1];
        if (rows.isEmpty()) { throw fail('This complaint was not found, or you cannot see it.'); }
        return rows[0];
    }

    static void requireWork(Id recordId) {
        compliancequest__SQX_Complaint__c c = complaint(recordId);
        if (c.compliancequest__Status__c == 'Closed' || c.compliancequest__Status__c == 'Void') { throw fail(c.Name + ' is ' + c.compliancequest__Status__c.toLowerCase() + '.'); }
        if (c.OwnerId != UserInfo.getUserId() && !CqAccess.isAdmin()) { throw fail('Only the complaint\'s owner, or an administrator, can do this.'); }
    }

    static void save(compliancequest__SQX_Complaint__c change) {
        try { update change; } catch (DmlException e) { throw fail('CQ did not save it: ' + e.getDmlMessage(0)); }
    }

    static void notify(compliancequest__SQX_Complaint__c c, Id userId, String title, String body) {
        try {
            List<CustomNotificationType> t = [SELECT Id FROM CustomNotificationType WHERE DeveloperName = 'CQ_Task_Custom_Notification' LIMIT 1];
            if (t.isEmpty()) { return; }
            Messaging.CustomNotification n = new Messaging.CustomNotification();
            n.setTitle(title.left(250)); n.setBody(body.left(750)); n.setNotificationTypeId(t[0].Id); n.setTargetId(c.Id);
            n.send(new Set<String>{ userId });
        } catch (Exception e) { /* a missed notice does not undo the hand-over */ }
    }

    static AuraHandledException fail(String m) { AuraHandledException e = new AuraHandledException(m); e.setMessage(m); return e; }
}
