/**
 * CqComplaintSteps (Lou, 8 Dec 2026): the complaint's CQ steps after triage, one table on two pages of the complaint
 * workspace. Overview: every step with who has it, its status and due date; the owner opens any step, or reassigns one
 * that is not complete. Verification: the same table, every row Complete; the owner verifies each one, or sends it back.
 *
 * Verify is our own action (Lou chose it over CQ's Step Review, which only runs on steps whose template has Review
 * Required on): signed when CQ's policy asks for the complaint action 'verifystep' (CqEsign, the signature kept in the
 * complaint's CQ activity by CqComplaintSignable). Whether or not it is signed, a 'verifystep' row goes into the complaint's
 * Record Activity naming the step in its short Comment ('Step ' + the step's Id): that row is the verification. CQ locks a
 * step once it is Complete, so nothing is written on the step itself.
 *
 * Send Back runs CQ's own Redo (its invocable action SQX_Complaint_Task_Redo, as CQ's Redo screen does), which reopens the
 * step for its assignee; the reason goes into the step's Reviewer Comment and a 'sendbackstep' row in the Record Activity.
 * A later 'verifystep' row counts only when it is newer than the last 'sendbackstep' row for the step.
 */
public with sharing class CqComplaintSteps {
    public static final String VERIFY = 'verifystep';
    public static final String SEND_BACK = 'sendbackstep';
    static final Set<String> NO_REDO = new Set<String>{ 'Closure Review', 'Closed' };

    public class Option {
        @AuraEnabled public String value; @AuraEnabled public String label;
        Option(String v, String l) { value = v; label = l; }
    }
    public class Row {
        @AuraEnabled public Id id; @AuraEnabled public Integer stepNo; @AuraEnabled public String name; @AuraEnabled public String kind;
        @AuraEnabled public String detail; @AuraEnabled public Id recordId; @AuraEnabled public String recordName;
        @AuraEnabled public Id assigneeId; @AuraEnabled public String assignee; @AuraEnabled public Boolean isGroup = false;
        @AuraEnabled public String status; @AuraEnabled public Date due; @AuraEnabled public Date completedOn;
        @AuraEnabled public Boolean complete = false; @AuraEnabled public Boolean late = false;
        @AuraEnabled public Boolean verified = false; @AuraEnabled public String verifiedBy; @AuraEnabled public Datetime verifiedOn;
        @AuraEnabled public Boolean sentBack = false; @AuraEnabled public String sentBackBy; @AuraEnabled public String sentBackWhy;
    }
    public class View {
        @AuraEnabled public String stage; @AuraEnabled public String status; @AuraEnabled public String name;
        @AuraEnabled public Boolean canWork = false; @AuraEnabled public Boolean inVerification = false; @AuraEnabled public Boolean closed = false;
        @AuraEnabled public List<Row> rows = new List<Row>();
        @AuraEnabled public Integer completeCount = 0; @AuraEnabled public Integer verifiedCount = 0;
        @AuraEnabled public Boolean allComplete = false; @AuraEnabled public Boolean allVerified = false;
        @AuraEnabled public List<Option> people = new List<Option>();
    }

    @AuraEnabled
    public static View load(Id recordId) {
        compliancequest__SQX_Complaint__c c = [SELECT Id, Name, OwnerId, compliancequest__Record_Stage__c, compliancequest__Status__c
            FROM compliancequest__SQX_Complaint__c WHERE Id = :recordId];
        View v = build(c);
        if (v.canWork && !v.closed) {
            // dynamic: this org's Apex compiler does not see User.IsActive in static SOQL (as in CqComplaintTriage)
            for (SObject u : Database.query('SELECT Id, Name FROM User WHERE IsActive = true AND UserType = \'Standard\' ORDER BY Name LIMIT 300')) {
                v.people.add(new Option((String) u.get('Id'), (String) u.get('Name')));
            }
        }
        return v;
    }

    /** Every step complete and verified (an empty list counts as done): CqComplaintClose holds the close until then. */
    public static View stepsOf(Id recordId) {
        compliancequest__SQX_Complaint__c c = [SELECT Id, Name, OwnerId, compliancequest__Record_Stage__c, compliancequest__Status__c
            FROM compliancequest__SQX_Complaint__c WHERE Id = :recordId];
        return build(c);
    }

    static View build(compliancequest__SQX_Complaint__c c) {
        View v = new View();
        v.name = c.Name; v.stage = c.compliancequest__Record_Stage__c; v.status = c.compliancequest__Status__c;
        v.canWork = c.OwnerId == UserInfo.getUserId() || CqAccess.isAdmin();
        v.inVerification = v.stage == 'Verification';
        v.closed = v.status == 'Closed' || v.status == 'Void';

        // the newest verify or send-back row for each step
        Map<String, compliancequest__SQX_Complaint_Record_Activity__c> last = new Map<String, compliancequest__SQX_Complaint_Record_Activity__c>();
        for (compliancequest__SQX_Complaint_Record_Activity__c a : [SELECT Id, CreatedDate, CreatedBy.Name, compliancequest__Activity_Code__c,
                    compliancequest__Comment__c, compliancequest__Comment_Long__c
                FROM compliancequest__SQX_Complaint_Record_Activity__c
                WHERE compliancequest__SQX_Complaint__c = :c.Id AND compliancequest__Activity_Code__c IN (:VERIFY, :SEND_BACK)
                    AND compliancequest__Comment__c LIKE 'Step %'
                WITH SYSTEM_MODE ORDER BY CreatedDate ASC, Id ASC]) {
            last.put(a.compliancequest__Comment__c.trim(), a);
        }

        for (compliancequest__SQX_Complaint_Task__c s : [SELECT Id, Name, compliancequest__Task_Type__c, compliancequest__Step__c,
                    compliancequest__Status__c, compliancequest__User_Queue__c, compliancequest__User_Queue_Name__c,
                    compliancequest__SQX_User__c, compliancequest__SQX_User__r.Name, compliancequest__Due_Date__c, compliancequest__Completion_Date__c,
                    compliancequest__Task_Description__c, compliancequest__Reviewer_Comment__c,
                    compliancequest__SQX_Product_History_Review__c, compliancequest__SQX_Product_History_Review__r.Name,
                    compliancequest__SQX_Investigation__c, compliancequest__SQX_Investigation__r.Name,
                    compliancequest__SQX_Regulatory_Report__c, compliancequest__SQX_Regulatory_Report__r.Name
                FROM compliancequest__SQX_Complaint_Task__c WHERE compliancequest__SQX_Complaint__c = :c.Id
                ORDER BY compliancequest__Step__c, Name]) {
            Row r = new Row();
            r.id = s.Id; r.name = s.Name;
            r.stepNo = s.compliancequest__Step__c == null ? null : s.compliancequest__Step__c.intValue();
            r.kind = s.compliancequest__Task_Type__c == null ? null : s.compliancequest__Task_Type__c.replace('_', ' ');
            r.status = s.compliancequest__Status__c;
            r.complete = r.status == 'Complete';
            r.due = s.compliancequest__Due_Date__c; r.completedOn = s.compliancequest__Completion_Date__c;
            r.late = !r.complete && r.due != null && r.due < Date.today();
            r.assigneeId = s.compliancequest__User_Queue__c != null ? s.compliancequest__User_Queue__c : s.compliancequest__SQX_User__c;
            r.assignee = String.isNotBlank(s.compliancequest__User_Queue_Name__c) ? s.compliancequest__User_Queue_Name__c : s.compliancequest__SQX_User__r?.Name;
            r.isGroup = r.assigneeId != null && String.valueOf(r.assigneeId).startsWith('00G');
            if (s.compliancequest__SQX_Product_History_Review__c != null) {
                r.recordId = s.compliancequest__SQX_Product_History_Review__c; r.recordName = s.compliancequest__SQX_Product_History_Review__r.Name;
            } else if (s.compliancequest__SQX_Investigation__c != null) {
                r.recordId = s.compliancequest__SQX_Investigation__c; r.recordName = s.compliancequest__SQX_Investigation__r.Name;
            } else if (s.compliancequest__SQX_Regulatory_Report__c != null) {
                r.recordId = s.compliancequest__SQX_Regulatory_Report__c; r.recordName = s.compliancequest__SQX_Regulatory_Report__r.Name;
            }
            List<String> d = new List<String>();
            if (r.recordName != null) { d.add(r.recordName); }
            if (r.kind != null && r.kind != r.name) { d.add(r.kind); }
            if (String.isNotBlank(s.compliancequest__Task_Description__c)) { d.add(s.compliancequest__Task_Description__c.stripHtmlTags().abbreviate(140)); }
            r.detail = String.join(d, ' · ');

            compliancequest__SQX_Complaint_Record_Activity__c a = last.get('Step ' + s.Id);
            if (a != null && a.compliancequest__Activity_Code__c == VERIFY && r.complete) {
                r.verified = true; r.verifiedBy = a.CreatedBy.Name; r.verifiedOn = a.CreatedDate;
            } else if (a != null && a.compliancequest__Activity_Code__c == SEND_BACK) {
                r.sentBack = true; r.sentBackBy = a.CreatedBy.Name; r.sentBackWhy = s.compliancequest__Reviewer_Comment__c;
            }
            if (r.complete) { v.completeCount++; }
            if (r.verified) { v.verifiedCount++; }
            v.rows.add(r);
        }
        v.allComplete = v.completeCount == v.rows.size();
        v.allVerified = v.verifiedCount == v.rows.size();
        return v;
    }

    /** The owner (or an administrator) verifies a complete step, signing when CQ's policy asks. */
    @AuraEnabled
    public static View verify(Id stepId, String comment, String password) {
        compliancequest__SQX_Complaint_Task__c s = step(stepId);
        Id complaintId = s.compliancequest__SQX_Complaint__c;
        View v = stepsOf(complaintId);
        mustWork(v);
        if (!v.inVerification) { throw fail('Steps are verified once ' + v.name + ' is in Verification: every step complete.'); }
        if (s.compliancequest__Status__c != 'Complete') { throw fail(s.Name + ' is not complete yet.'); }
        for (Row r : v.rows) { if (r.id == stepId && r.verified) { throw fail(s.Name + ' is already verified.'); } }
        Savepoint sp = Database.setSavepoint();
        try {
            CqComplaintSignable.signing = 'verifying the step ' + s.Name + ' of ' + v.name;
            CqEsign.sign(complaintId, VERIFY, comment, password, true);
        } catch (AuraHandledException e) {
            Database.rollback(sp); throw e;
        }
        try {
            log(complaintId, VERIFY, stepId, 'Verified the step ' + s.Name + '.' + (String.isBlank(comment) ? '' : ' Comment: ' + comment.trim()));
        } catch (Exception e) {
            Database.rollback(sp); throw fail(s.Name + ' was not verified: ' + CqSave.why(e));
        }
        return load(complaintId);
    }

    /** The owner sends a step back with a reason: CQ's own Redo reopens it for its assignee. */
    @AuraEnabled
    public static View sendBack(Id stepId, String reason) {
        if (String.isBlank(reason)) { throw fail('Say what needs more work.'); }
        compliancequest__SQX_Complaint_Task__c s = step(stepId);
        Id complaintId = s.compliancequest__SQX_Complaint__c;
        View v = stepsOf(complaintId);
        mustWork(v);
        if (NO_REDO.contains(v.stage) || v.closed) { throw fail(v.name + ' is ' + v.stage + '; its steps can no longer be sent back.'); }
        if (s.compliancequest__Status__c != 'Complete') { throw fail(s.Name + ' is not complete, so there is nothing to send back.'); }
        // CQ's Redo refuses when another complaint sharing this investigation is closed or in closure review
        if (s.compliancequest__SQX_Investigation__c != null) {
            for (compliancequest__SQX_Complaint__c o : [SELECT Name, compliancequest__Record_Stage__c FROM compliancequest__SQX_Complaint__c
                    WHERE compliancequest__SQX_Primary_Investigation__c = :s.compliancequest__SQX_Investigation__c AND Id != :complaintId]) {
                if (NO_REDO.contains(o.compliancequest__Record_Stage__c)) {
                    throw fail(s.Name + ' cannot be sent back: its investigation is shared with ' + o.Name + ', which is ' + o.compliancequest__Record_Stage__c + '.');
                }
            }
        }
        Savepoint sp = Database.setSavepoint();
        try {
            Invocable.Action a = Invocable.Action.createCustomAction('apex', 'compliancequest', 'SQX_Complaint_Task_Redo');
            a.setInvocationParameter('complaintTaskId', s.Id);
            a.setInvocationParameter('existingInv', s.compliancequest__SQX_Investigation__c != null);
            a.setInvocationParameter('newInv', false);
            List<Invocable.Action.Result> res = a.invoke();
            if (res.isEmpty() || !res[0].isSuccess()) {
                String why = res.isEmpty() || res[0].getErrors().isEmpty() ? 'CQ gave no reason.' : res[0].getErrors()[0].getMessage();
                throw fail('CQ did not reopen ' + s.Name + ': ' + why);
            }
            update as user new compliancequest__SQX_Complaint_Task__c(Id = s.Id, compliancequest__Reviewer_Comment__c = reason.trim());
            log(complaintId, SEND_BACK, stepId, 'Sent the step ' + s.Name + ' back: ' + reason.trim());
        } catch (AuraHandledException e) {
            Database.rollback(sp); throw e;
        } catch (Exception e) {
            Database.rollback(sp); throw fail(s.Name + ' was not sent back: ' + CqSave.why(e));
        }
        notify(s, v.name + ': ' + s.Name + ' was sent back', UserInfo.getName() + ' sent ' + s.Name + ' back: ' + reason.trim());
        return load(complaintId);
    }

    /** The owner gives a step that is not complete to someone else. */
    @AuraEnabled
    public static View reassign(Id stepId, Id userId) {
        if (userId == null) { throw fail('Choose who should do it.'); }
        compliancequest__SQX_Complaint_Task__c s = step(stepId);
        View v = stepsOf(s.compliancequest__SQX_Complaint__c);
        mustWork(v);
        if (v.closed) { throw fail(v.name + ' is closed.'); }
        if (s.compliancequest__Status__c == 'Complete') { throw fail(s.Name + ' is complete. Send it back first if it needs more work.'); }
        compliancequest__SQX_Complaint_Task__c r = new compliancequest__SQX_Complaint_Task__c(Id = s.Id, compliancequest__User_Queue__c = userId);
        if (String.valueOf(userId).startsWith('005')) { r.compliancequest__SQX_User__c = userId; }
        try { update as user r; } catch (Exception e) { throw fail(s.Name + ' was not reassigned: ' + CqSave.why(e)); }
        return load(s.compliancequest__SQX_Complaint__c);
    }

    // ------------------------------------------------------------ helpers

    static compliancequest__SQX_Complaint_Task__c step(Id stepId) {
        List<compliancequest__SQX_Complaint_Task__c> l = [SELECT Id, Name, compliancequest__SQX_Complaint__c, compliancequest__Status__c,
                compliancequest__SQX_Investigation__c, compliancequest__User_Queue__c, compliancequest__SQX_User__c
            FROM compliancequest__SQX_Complaint_Task__c WHERE Id = :stepId];
        if (l.isEmpty()) { throw fail('That step was not found.'); }
        return l[0];
    }

    static void mustWork(View v) {
        if (!v.canWork) { throw fail('Only the complaint\'s owner, or an administrator, can do this.'); }
    }

    /** The verification (or send-back) row: system mode, as the signature row is, written only by this code. */
    static void log(Id complaintId, String code, Id stepId, String text) {
        Database.insert(new compliancequest__SQX_Complaint_Record_Activity__c(
            compliancequest__SQX_Complaint__c = complaintId,
            compliancequest__Activity_Code__c = code,
            compliancequest__Type_of_Activity__c = 'edit',
            compliancequest__Comment__c = 'Step ' + stepId,
            compliancequest__Comment_Long__c = text.left(32768),
            compliancequest__Modified_By__c = (UserInfo.getName() + ' (' + UserInfo.getUserName() + ')').left(255)), true, AccessLevel.SYSTEM_MODE);
    }

    static void notify(compliancequest__SQX_Complaint_Task__c s, String title, String body) {
        Id to = s.compliancequest__SQX_User__c != null ? s.compliancequest__SQX_User__c : s.compliancequest__User_Queue__c;
        if (to == null || to == UserInfo.getUserId()) { return; }
        try {
            List<CustomNotificationType> t = [SELECT Id FROM CustomNotificationType WHERE DeveloperName = 'CQ_Task_Custom_Notification' LIMIT 1];
            if (t.isEmpty()) { return; }
            Messaging.CustomNotification n = new Messaging.CustomNotification();
            n.setNotificationTypeId(t[0].Id); n.setTitle(title.left(250)); n.setBody(body.left(750)); n.setTargetId(s.Id);
            n.send(new Set<String>{ String.valueOf(to) });
        } catch (Exception e) { /* the send-back stands without the notice */ }
    }

    static AuraHandledException fail(String m) { AuraHandledException e = new AuraHandledException(m); e.setMessage(m); return e; }
}
