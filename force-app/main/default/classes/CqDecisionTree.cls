/**
 * CqDecisionTree (Lou, 8 Dec 2026): a complaint's decision tree step (the FDA reportability questions) run inside the
 * complaint workspace, on CQ's own setup and CQ's own way of saving it, so each org's trees work unchanged.
 *
 * The questions are CQ's: the step template's Questions (SQX_Task_Question__c), each option's Next Question for the
 * branching, and each option's attributes (Reportable, Report Name) for the outcome. Nothing about FDA is coded here.
 *
 * Saving follows CQ's screen flow "Run Decision Tree" (CQUI_Complaint_Run_Decision_Tree), checked in dev on 8 Dec with a
 * rollback-only test: the answers go in as CQ's Question Responses (External Id = the step, Question Id, Answer Value = the
 * option, Next and Parent Question Id); CQ's own helper (cqext CQUI_Run_DecisionTree_Helper) turns them into Decision Tree
 * answers; the Decision Tree is inserted with them and marked Answers Saved, which makes CQ copy the outcomes and, when
 * reportable, create the regulatory report itself (US:30-Day MDR in dev); and the step's activity 'rundecisiontree'
 * completes it. CQ's own save action (CQUI_Decision_Tree_Action_Processor) cannot be called from outside CQ's package, so
 * these are the same records it writes. Signed when CQ's policy asks for the complaint action 'rundecisiontree', as CQ's
 * own screen does.
 */
public with sharing class CqDecisionTree {
    public static final String ACTION = 'rundecisiontree';

    public class Option {
        @AuraEnabled public Id id; @AuraEnabled public String value; @AuraEnabled public Id nextId;
        @AuraEnabled public Boolean reportable = false; @AuraEnabled public String reportName;
    }
    public class Question {
        @AuraEnabled public Id id; @AuraEnabled public String num; @AuraEnabled public String text; @AuraEnabled public String guide;
        @AuraEnabled public String answerType; @AuraEnabled public Boolean allowComment = false; @AuraEnabled public Id nextId;
        @AuraEnabled public Boolean isOptions = false;
        @AuraEnabled public List<Option> options = new List<Option>();
        @AuraEnabled public String suggest; @AuraEnabled public String suggestWhy;   // CQ.AI, by rule from the complaint
        @AuraEnabled public Id answerId; @AuraEnabled public String answerText; @AuraEnabled public String comment;   // saved earlier
    }
    public class Tree {
        @AuraEnabled public Id stepId; @AuraEnabled public String stepName; @AuraEnabled public String status; @AuraEnabled public Integer stepNo;
        @AuraEnabled public String assignee; @AuraEnabled public Date due;
        @AuraEnabled public Id complaintId; @AuraEnabled public String complaintName; @AuraEnabled public String triageCall;
        @AuraEnabled public Boolean canRun = false; @AuraEnabled public String cannotWhy;
        @AuraEnabled public Id firstId;
        @AuraEnabled public List<Question> questions = new List<Question>();
        // once run
        @AuraEnabled public Boolean done = false; @AuraEnabled public Boolean reportable = false; @AuraEnabled public Date runOn;
        @AuraEnabled public String runBy; @AuraEnabled public List<String> reports = new List<String>();
        @AuraEnabled public List<String> answered = new List<String>();
    }

    @AuraEnabled
    public static Tree load(Id stepId) {
        compliancequest__SQX_Complaint_Task__c s = step(stepId);
        Tree t = new Tree();
        t.stepId = s.Id; t.stepName = s.Name; t.status = s.compliancequest__Status__c; t.due = s.compliancequest__Due_Date__c;
        t.stepNo = s.compliancequest__Step__c == null ? null : s.compliancequest__Step__c.intValue();
        t.assignee = String.isNotBlank(s.compliancequest__User_Queue_Name__c) ? s.compliancequest__User_Queue_Name__c : s.compliancequest__SQX_User__r?.Name;
        t.complaintId = s.compliancequest__SQX_Complaint__c; t.complaintName = s.compliancequest__SQX_Complaint__r.Name;
        t.triageCall = s.compliancequest__SQX_Complaint__r.Triage_Reportability__c;

        List<compliancequest__SQX_Decision_Tree__c> runs = [SELECT Id, compliancequest__Reportable__c, compliancequest__Run_Date__c, compliancequest__SQX_User__r.Name
            FROM compliancequest__SQX_Decision_Tree__c WHERE compliancequest__SQX_Complaint_Task__c = :stepId ORDER BY CreatedDate DESC LIMIT 1];
        if (!runs.isEmpty() && s.compliancequest__Status__c == 'Complete') {
            compliancequest__SQX_Decision_Tree__c d = runs[0];
            t.done = true; t.reportable = d.compliancequest__Reportable__c == true; t.runOn = d.compliancequest__Run_Date__c; t.runBy = d.compliancequest__SQX_User__r?.Name;
            for (compliancequest__SQX_DT_Answer__c a : [SELECT compliancequest__Question_Text__c, compliancequest__Answer_Value__c FROM compliancequest__SQX_DT_Answer__c
                    WHERE compliancequest__SQX_Decision_Tree__c = :d.Id ORDER BY compliancequest__Answer_Sequence__c]) {
                t.answered.add(a.compliancequest__Question_Text__c + ': ' + a.compliancequest__Answer_Value__c);
            }
            for (SObject r : [SELECT Name FROM compliancequest__SQX_Regulatory_Report__c WHERE compliancequest__SQX_Decision_Tree__c = :d.Id]) { t.reports.add((String) r.get('Name')); }
        }

        questions(s.compliancequest__SQX_Task__c, t);
        // answers kept from an earlier, unfinished run (CQ's screen keeps them the same way)
        Map<Id, compliancequest__SQX_Question_Response__c> kept = new Map<Id, compliancequest__SQX_Question_Response__c>();
        for (compliancequest__SQX_Question_Response__c r : [SELECT compliancequest__Question_Id__c, compliancequest__Answer_Value__c, compliancequest__Answer_Text__c, compliancequest__Comment__c
                FROM compliancequest__SQX_Question_Response__c WHERE compliancequest__External_Id__c = :String.valueOf(stepId) AND compliancequest__Archive__c = false]) {
            if (r.compliancequest__Question_Id__c != null) { kept.put(r.compliancequest__Question_Id__c, r); }
        }
        for (Question q : t.questions) {
            compliancequest__SQX_Question_Response__c r = kept.get(q.id);
            if (r != null) { q.answerId = idOf(r.compliancequest__Answer_Value__c); q.answerText = r.compliancequest__Answer_Text__c; q.comment = r.compliancequest__Comment__c; }
        }
        suggest(t);

        Boolean mine = s.compliancequest__SQX_User__c == UserInfo.getUserId() || s.compliancequest__SQX_Complaint__r.OwnerId == UserInfo.getUserId() || CqAccess.isAdmin();
        if (t.done) { t.cannotWhy = null; }
        else if (s.compliancequest__Status__c != 'Open') { t.cannotWhy = s.compliancequest__Status__c == 'Draft' ? 'This step opens when the steps before it are complete.' : 'This step is ' + s.compliancequest__Status__c + '.'; }
        else if (!mine) { t.cannotWhy = 'Only ' + (t.assignee == null ? 'its assignee' : t.assignee) + ', the complaint\'s owner, or an administrator can run it.'; }
        else if (t.questions.isEmpty()) { t.cannotWhy = 'The step template ' + s.compliancequest__SQX_Task__r?.Name + ' has no questions. An administrator adds them in CQ.'; }
        t.canRun = !t.done && t.cannotWhy == null;
        return t;
    }

    static void questions(Id taskId, Tree t) {
        Set<Id> pointedAt = new Set<Id>();
        List<compliancequest__SQX_Task_Question__c> qs = [SELECT Id, Name, compliancequest__QuestionText__c, compliancequest__Guide__c, compliancequest__Answer_Type__c,
                compliancequest__Allow_Comment__c, compliancequest__SQX_Next_Question__c FROM compliancequest__SQX_Task_Question__c WHERE compliancequest__SQX_Task__c = :taskId ORDER BY Name];
        Map<Id, List<compliancequest__SQX_Answer_Option__c>> opts = new Map<Id, List<compliancequest__SQX_Answer_Option__c>>();
        Set<Id> optionIds = new Set<Id>();
        for (compliancequest__SQX_Answer_Option__c o : [SELECT Id, Name, compliancequest__Option_Value__c, compliancequest__Next_Question__c, compliancequest__Question__c
                FROM compliancequest__SQX_Answer_Option__c WHERE compliancequest__Question__c IN :qs ORDER BY Name]) {
            if (!opts.containsKey(o.compliancequest__Question__c)) { opts.put(o.compliancequest__Question__c, new List<compliancequest__SQX_Answer_Option__c>()); }
            opts.get(o.compliancequest__Question__c).add(o); optionIds.add(o.Id);
        }
        Map<Id, List<compliancequest__SQX_Answer_Option_Attribute__c>> attrs = new Map<Id, List<compliancequest__SQX_Answer_Option_Attribute__c>>();
        for (compliancequest__SQX_Answer_Option_Attribute__c a : [SELECT compliancequest__SQX_Answer_Option__c, compliancequest__Reportable__c, compliancequest__Report_Name__c
                FROM compliancequest__SQX_Answer_Option_Attribute__c WHERE compliancequest__SQX_Answer_Option__c IN :optionIds]) {
            if (!attrs.containsKey(a.compliancequest__SQX_Answer_Option__c)) { attrs.put(a.compliancequest__SQX_Answer_Option__c, new List<compliancequest__SQX_Answer_Option_Attribute__c>()); }
            attrs.get(a.compliancequest__SQX_Answer_Option__c).add(a);
        }
        for (compliancequest__SQX_Task_Question__c q : qs) {
            Question x = new Question();
            x.id = q.Id; x.num = q.Name; x.text = q.compliancequest__QuestionText__c; x.guide = q.compliancequest__Guide__c;
            x.answerType = q.compliancequest__Answer_Type__c; x.allowComment = q.compliancequest__Allow_Comment__c == true;
            x.nextId = q.compliancequest__SQX_Next_Question__c;
            if (x.nextId != null) { pointedAt.add(x.nextId); }
            for (compliancequest__SQX_Answer_Option__c o : opts.containsKey(q.Id) ? opts.get(q.Id) : new List<compliancequest__SQX_Answer_Option__c>()) {
                Option y = new Option();
                y.id = o.Id; y.value = String.isNotBlank(o.compliancequest__Option_Value__c) ? o.compliancequest__Option_Value__c : o.Name; y.nextId = o.compliancequest__Next_Question__c;
                if (y.nextId != null) { pointedAt.add(y.nextId); }
                for (compliancequest__SQX_Answer_Option_Attribute__c a : attrs.containsKey(o.Id) ? attrs.get(o.Id) : new List<compliancequest__SQX_Answer_Option_Attribute__c>()) {
                    if (a.compliancequest__Reportable__c == true) { y.reportable = true; y.reportName = a.compliancequest__Report_Name__c; }
                }
                x.options.add(y);
            }
            x.isOptions = !x.options.isEmpty();
            t.questions.add(x);
        }
        // the first question is the one no other question or option leads to
        for (Question q : t.questions) { if (!pointedAt.contains(q.id)) { t.firstId = q.id; break; } }
        if (t.firstId == null && !t.questions.isEmpty()) { t.firstId = t.questions[0].id; }
    }

    /** CQ.AI Suggests, by rule from what the complaint says (as the rest of the workspace does for now). */
    @TestVisible
    static void suggest(Tree t) {
        CqComplaintWorkspace.View v;
        try { v = CqComplaintWorkspace.getView(t.complaintId); } catch (Exception e) { return; }
        Boolean hurt = v.injury == true || v.complaintType == 'Adverse Event';
        Boolean failed = v.complaintType == 'Product Quality' || v.suggestType == 'Product Quality';
        String what = String.isBlank(v.title) ? 'the report' : 'the report (' + v.title.toLowerCase() + ')';
        for (Question q : t.questions) {
            if (!q.isOptions || q.text == null) { continue; }
            String s = q.text.toLowerCase();
            String yes = null; String why = null;
            if (s.contains('recur')) {
                yes = hurt ? 'Yes' : 'No';
                why = hurt ? 'Someone was hurt this time, so a repeat could hurt someone too.' : 'Nobody was hurt and ' + what + ' describes a failure found before harm; ' + (String.isBlank(v.invConclusion) ? 'check the investigation before you confirm.' : 'the investigation found: ' + v.invConclusion.abbreviate(160));
            } else if (s.contains('death') || s.contains('serious injury') || s.contains('injur')) {
                yes = hurt ? 'Yes' : 'No';
                why = hurt ? what.capitalize() + ' says someone was hurt.' : 'No injury or death is reported in ' + what + '.';
            } else if (s.contains('malfunction') || s.contains('fail')) {
                yes = failed ? 'Yes' : 'No';
                why = failed ? 'It is a product quality complaint: the device did not work as intended.' : 'The complaint is not about the device failing.';
            }
            if (yes == null) { continue; }
            for (Option o : q.options) { if (o.value != null && o.value.equalsIgnoreCase(yes)) { q.suggest = o.value; q.suggestWhy = why; } }
        }
    }

    /**
     * answers: [{ questionId, optionId, text, comment }] in the order asked. Saved the CQ way (see the class note), signed
     * when CQ's policy asks, and the step completed. Returns the finished tree.
     */
    @AuraEnabled
    public static Tree finish(Id stepId, String answers, String comment, String password) {
        Tree t = load(stepId);
        if (!t.canRun) { throw fail(t.done ? t.stepName + ' was already run.' : t.cannotWhy); }
        Map<Id, Question> byId = new Map<Id, Question>();
        for (Question q : t.questions) { byId.put(q.id, q); }

        // walk CQ's branching from the first question, taking the answers given; every question on the path needs one
        Map<Id, Map<String, Object>> given = new Map<Id, Map<String, Object>>();
        for (Object o : (List<Object>) JSON.deserializeUntyped(String.isBlank(answers) ? '[]' : answers)) {
            Map<String, Object> m = (Map<String, Object>) o;
            Id qid = idOf(String.valueOf(m.get('questionId'))); if (qid != null) { given.put(qid, m); }
        }
        List<compliancequest__SQX_Question_Response__c> rows = new List<compliancequest__SQX_Question_Response__c>();
        Id at = t.firstId; Id parent = null; Integer guard = 0;
        while (at != null && guard++ < 200) {
            Question q = byId.get(at);
            if (q == null) { break; }
            Map<String, Object> a = given.get(at);
            if (a == null) { throw fail('Answer question ' + q.num + ': ' + q.text); }
            compliancequest__SQX_Question_Response__c r = new compliancequest__SQX_Question_Response__c(compliancequest__External_Id__c = String.valueOf(stepId),
                compliancequest__Question_Id__c = q.id, compliancequest__Parent_Question_Id__c = parent,
                compliancequest__Comment__c = a.get('comment') == null ? null : String.valueOf(a.get('comment')).left(32768));
            Id next = q.nextId;
            if (q.isOptions) {
                Option pick;
                for (Option o : q.options) { if (String.valueOf(o.id) == String.valueOf(a.get('optionId'))) { pick = o; } }
                if (pick == null) { throw fail('Choose an answer to question ' + q.num + '.'); }
                r.compliancequest__Answer_Value__c = pick.id; r.compliancequest__Answer_Text__c = pick.value;
                if (pick.nextId != null) { next = pick.nextId; }
                else if (pick.reportable) { next = null; }
            } else {
                String text = a.get('text') == null ? '' : String.valueOf(a.get('text')).trim();
                if (String.isBlank(text)) { throw fail('Answer question ' + q.num + '.'); }
                r.compliancequest__Answer_Text__c = text.left(255); r.compliancequest__Answer_Value__c = text.left(255);
            }
            r.compliancequest__Next_Question_Id__c = next;
            rows.add(r);
            parent = q.id; at = next;
        }
        Boolean reportable = false;
        for (compliancequest__SQX_Question_Response__c r : rows) {
            Question q = byId.get(r.compliancequest__Question_Id__c);
            for (Option o : q.options) { if (o.id == r.compliancequest__Answer_Value__c && o.reportable) { reportable = true; } }
        }

        compliancequest__SQX_Complaint_Task__c s = step(stepId);
        Savepoint sp = Database.setSavepoint();
        try {
            CqComplaintSignable.signing = 'running the decision tree ' + t.stepName + ' of ' + t.complaintName;
            CqEsign.sign(t.complaintId, ACTION, comment, password, true);
        } catch (AuraHandledException e) {
            Database.rollback(sp); throw e;
        }
        try {
            // earlier, unfinished answers are archived, as CQ's screen does when it saves again
            List<compliancequest__SQX_Question_Response__c> old = [SELECT Id FROM compliancequest__SQX_Question_Response__c
                WHERE compliancequest__External_Id__c = :String.valueOf(stepId) AND compliancequest__Archive__c = false];
            for (compliancequest__SQX_Question_Response__c o : old) { o.compliancequest__Archive__c = true; }
            if (!old.isEmpty()) { update as user old; }
            insert as user rows;

            Invocable.Action h = Invocable.Action.createCustomAction('apex', 'cqext', 'CQUI_Run_DecisionTree_Helper');
            h.setInvocationParameter('complaintStepId', String.valueOf(stepId));
            List<Invocable.Action.Result> res = h.invoke();
            if (res.isEmpty() || !res[0].isSuccess()) { throw fail('CQ could not read the answers: ' + (res.isEmpty() ? '' : String.valueOf(res[0].getErrors()))); }
            Object err = res[0].getOutputParameters().get('errorMessage');
            if (err != null && String.isNotBlank(String.valueOf(err))) { throw fail('CQ could not read the answers: ' + err); }
            List<compliancequest__SQX_DT_Answer__c> dtAnswers = new List<compliancequest__SQX_DT_Answer__c>();
            Object list1 = res[0].getOutputParameters().get('decisionTreeAnswers');
            if (list1 != null) { for (Object o : (List<Object>) list1) { dtAnswers.add((compliancequest__SQX_DT_Answer__c) o); } }

            compliancequest__SQX_Decision_Tree__c dt = new compliancequest__SQX_Decision_Tree__c(compliancequest__SQX_Complaint__c = t.complaintId,
                compliancequest__SQX_Complaint_Task__c = stepId, compliancequest__SQX_Task__c = s.compliancequest__SQX_Task__c,
                compliancequest__Reportable__c = reportable, compliancequest__Run_Date__c = Date.today(), compliancequest__SQX_User__c = UserInfo.getUserId(),
                compliancequest__Comment__c = String.isBlank(comment) ? null : comment.trim());
            insert as user dt;
            for (compliancequest__SQX_DT_Answer__c a : dtAnswers) { a.compliancequest__SQX_Decision_Tree__c = dt.Id; }
            if (!dtAnswers.isEmpty()) { insert as user dtAnswers; }
            update as user new compliancequest__SQX_Decision_Tree__c(Id = dt.Id, compliancequest__DT_Answers_Saved__c = true);
            update as user new compliancequest__SQX_Complaint_Task__c(Id = stepId, compliancequest__Activity_Code__c = ACTION,
                compliancequest__Activity_Comment__c = String.isBlank(comment) ? 'Decision tree run from the complaint workspace.' : comment.trim().left(32768));
        } catch (AuraHandledException e) {
            Database.rollback(sp); throw e;
        } catch (Exception e) {
            Database.rollback(sp); throw fail('The decision tree was not saved: ' + CqSave.why(e));
        }
        return load(stepId);
    }

    static compliancequest__SQX_Complaint_Task__c step(Id stepId) {
        List<compliancequest__SQX_Complaint_Task__c> l = [SELECT Id, Name, compliancequest__Status__c, compliancequest__Step__c, compliancequest__Due_Date__c,
                compliancequest__SQX_Task__c, compliancequest__SQX_Task__r.Name, compliancequest__SQX_User__c, compliancequest__SQX_User__r.Name,
                compliancequest__User_Queue_Name__c, compliancequest__Task_Type__c, compliancequest__SQX_Complaint__c, compliancequest__SQX_Complaint__r.Name,
                compliancequest__SQX_Complaint__r.OwnerId, compliancequest__SQX_Complaint__r.Triage_Reportability__c
            FROM compliancequest__SQX_Complaint_Task__c WHERE Id = :stepId];
        if (l.isEmpty()) { throw fail('That step was not found.'); }
        if (l[0].compliancequest__Task_Type__c != 'Decision_Tree') { throw fail(l[0].Name + ' is not a decision tree.'); }
        return l[0];
    }

    static Id idOf(String v) { try { return String.isBlank(v) ? null : Id.valueOf(v); } catch (Exception e) { return null; } }

    static AuraHandledException fail(String m) { AuraHandledException e = new AuraHandledException(m); e.setMessage(m); return e; }
}
