/**
 * Complaint triage (Lou, 7 Dec 2026; mockup "Create a Complaint Mockup", boards Triage 1-3): the complaint workspace shows
 * three steps while CQ has the complaint in Triage.
 *
 * 1 Review: what was reported, the up-front answers, anything CQ still needs, and possible duplicates.
 * 2 Decide: what the record is and its type (CqComplaintDecide, as the workspace already does), a first reportability
 *   call (Triage_Reportability__c), and Field Action Review.
 * 3 Assign and Finish: one row per CQ Complaint Step on the complaint (a dynamic list), each given to a person or a queue,
 *   the complaint owner, then CQ's own move out of triage (activity code 'takeownershipandinitiate'), which moves the
 *   complaint to In Progress, makes the person finishing it the owner, and opens its steps (tried on COM-0000000037).
 *
 * CQ's Submit hands a complaint to its complaint queue, so the coordinator first takes it (claim): a person in that queue,
 * or an administrator, becomes the owner and can then decide.
 */
public with sharing class CqComplaintTriage {
    public static final List<String> CALLS = new List<String>{ 'May Be Reportable', 'Not Reportable' };
    static final String FINISH = 'takeownershipandinitiate';

    public class Option {
        @AuraEnabled public String value; @AuraEnabled public String label;
        Option(String value, String label) { this.value = value; this.label = label; }
    }
    public class Answer { @AuraEnabled public String question; @AuraEnabled public String answer; }
    public class Step {
        @AuraEnabled public Id id; @AuraEnabled public String name; @AuraEnabled public String kind; @AuraEnabled public Integer stepNo;
        @AuraEnabled public String status; @AuraEnabled public String assigneeId; @AuraEnabled public String assigneeName;
        @AuraEnabled public Date due;
    }
    public class Triage {
        @AuraEnabled public CqComplaintWorkspace.View v;
        @AuraEnabled public String asReported; @AuraEnabled public Decimal quantity; @AuraEnabled public String contactName;
        @AuraEnabled public Date occurrence; @AuraEnabled public Date aware; @AuraEnabled public Date reported;
        @AuraEnabled public String action; @AuraEnabled public String country; @AuraEnabled public String reportability;
        @AuraEnabled public Boolean inTriage = false; @AuraEnabled public Boolean ownerIsQueue = false; @AuraEnabled public Boolean canClaim = false;
        @AuraEnabled public List<String> gaps = new List<String>();
        @AuraEnabled public List<String> gapFields = new List<String>();
        @AuraEnabled public List<Answer> answers = new List<Answer>();
        @AuraEnabled public List<Step> steps = new List<Step>();
        @AuraEnabled public List<Option> people = new List<Option>();
        @AuraEnabled public List<Option> queues = new List<Option>();
        @AuraEnabled public Id me;
    }

    @AuraEnabled
    public static Triage load(Id recordId) {
        Triage t = new Triage();
        t.me = UserInfo.getUserId();
        t.v = CqComplaintWorkspace.getView(recordId);
        compliancequest__SQX_Complaint__c c = [SELECT Id, OwnerId, compliancequest__Record_Stage__c, compliancequest__Status__c,
                compliancequest__Complaint_Title__c, compliancequest__Description__c, compliancequest__Description_As_Reported__c,
                compliancequest__SQX_Part__c, compliancequest__Complaint_Quantity__c, compliancequest__SQX_External_Contact__r.Name,
                compliancequest__Occurrence_Date__c, compliancequest__Aware_Date__c, compliancequest__Reported_Date__c,
                compliancequest__Requested_Action__c, compliancequest__Country_of_Origin__c, Triage_Reportability__c
            FROM compliancequest__SQX_Complaint__c WHERE Id = :recordId];
        t.inTriage = c.compliancequest__Record_Stage__c == 'Triage';
        t.asReported = c.compliancequest__Description_As_Reported__c;
        t.quantity = c.compliancequest__Complaint_Quantity__c;
        t.contactName = c.compliancequest__SQX_External_Contact__r?.Name;
        t.occurrence = c.compliancequest__Occurrence_Date__c; t.aware = c.compliancequest__Aware_Date__c; t.reported = c.compliancequest__Reported_Date__c;
        t.action = label(compliancequest__SQX_Complaint__c.compliancequest__Requested_Action__c, c.compliancequest__Requested_Action__c);
        t.country = label(compliancequest__SQX_Complaint__c.compliancequest__Country_of_Origin__c, c.compliancequest__Country_of_Origin__c);
        t.reportability = c.Triage_Reportability__c;
        t.ownerIsQueue = String.valueOf(c.OwnerId).startsWith('00G');
        t.canClaim = t.ownerIsQueue && t.inTriage && (CqAccess.isAdmin() || inQueue(c.OwnerId));
        gaps(c, t);
        for (Complaint_Question_Answer__c a : [SELECT Question__c, Answer__c FROM Complaint_Question_Answer__c WHERE Complaint__c = :recordId ORDER BY Order__c]) {
            Answer x = new Answer(); x.question = a.Question__c; x.answer = a.Answer__c; t.answers.add(x);
        }
        for (compliancequest__SQX_Complaint_Task__c s : [SELECT Id, Name, compliancequest__Task_Type__c, compliancequest__Step__c, compliancequest__Status__c,
                    compliancequest__User_Queue__c, compliancequest__User_Queue_Name__c, compliancequest__Due_Date__c
                FROM compliancequest__SQX_Complaint_Task__c WHERE compliancequest__SQX_Complaint__c = :recordId
                ORDER BY compliancequest__Step__c, Name]) {
            Step x = new Step();
            x.id = s.Id; x.name = s.Name; x.kind = s.compliancequest__Task_Type__c == null ? null : s.compliancequest__Task_Type__c.replace('_', ' ');
            x.stepNo = s.compliancequest__Step__c == null ? null : s.compliancequest__Step__c.intValue();
            x.status = s.compliancequest__Status__c; x.assigneeId = s.compliancequest__User_Queue__c; x.assigneeName = s.compliancequest__User_Queue_Name__c;
            x.due = s.compliancequest__Due_Date__c;
            t.steps.add(x);
        }
        // dynamic: this org's Apex compiler does not see User.IsActive in static SOQL (as in CqAuditCreate)
        for (SObject u : Database.query('SELECT Id, Name FROM User WHERE IsActive = true AND UserType = \'Standard\' ORDER BY Name LIMIT 300')) {
            t.people.add(new Option((String) u.get('Id'), (String) u.get('Name')));
        }
        for (Group g : [SELECT Id, Name FROM Group WHERE Type = 'Queue' ORDER BY Name LIMIT 200]) { t.queues.add(new Option(g.Id, g.Name)); }
        return t;
    }

    /** Take the complaint from the queue CQ gave it to: a person in that queue, or an administrator, becomes its owner. */
    @AuraEnabled
    public static Triage claim(Id recordId) {
        compliancequest__SQX_Complaint__c c = [SELECT Id, OwnerId, compliancequest__Record_Stage__c FROM compliancequest__SQX_Complaint__c WHERE Id = :recordId];
        if (!String.valueOf(c.OwnerId).startsWith('00G')) { return load(recordId); }
        if (!(CqAccess.isAdmin() || inQueue(c.OwnerId))) { throw new AuraHandledException('Only someone in the complaint\'s queue, or an administrator, can take it.'); }
        try {
            update as user new compliancequest__SQX_Complaint__c(Id = recordId, OwnerId = UserInfo.getUserId());
        } catch (Exception e) {
            throw new AuraHandledException('CQ did not let you take it: ' + CqSave.why(e));
        }
        return load(recordId);
    }

    /** The first reportability call: May Be Reportable or Not Reportable. The decision trees come after triage. */
    @AuraEnabled
    public static Triage saveReportability(Id recordId, String value) {
        if (!CALLS.contains(value)) { throw new AuraHandledException('Choose May Be Reportable or Not Reportable.'); }
        mustOwn(recordId);
        try {
            update as user new compliancequest__SQX_Complaint__c(Id = recordId, Triage_Reportability__c = value);
        } catch (Exception e) {
            throw new AuraHandledException('CQ did not save it: ' + CqSave.why(e));
        }
        return load(recordId);
    }

    /** assignments: [{ stepId, assigneeId }] (a user or a queue). ownerId: who owns the complaint after triage (blank: you). */
    @AuraEnabled
    public static Triage finish(Id recordId, String ownerId, String assignments) {
        mustOwn(recordId);
        Triage t = load(recordId);
        if (!t.inTriage) { throw new AuraHandledException('This complaint is not in Triage.'); }
        if (t.v.resolution != 'Complaint') { throw new AuraHandledException('Finish triage is for a Complaint. Decide in step 2 first; an Inquiry, Feedback or Duplicate is closed instead.'); }
        if (String.isBlank(t.v.complaintType)) { throw new AuraHandledException('Choose the complaint type in step 2.'); }
        if (String.isBlank(t.reportability)) { throw new AuraHandledException('Make the first reportability call in step 2.'); }
        if (t.v.fa != null && t.v.fa.enabled == true && String.isBlank(t.v.fa.status)) { throw new AuraHandledException('Decide Field Action Review in step 2.'); }
        if (!t.gaps.isEmpty()) { throw new AuraHandledException('Fill in ' + String.join(t.gaps, ', ') + ' first (step 1).'); }

        Set<Id> mine = new Set<Id>();
        for (Step s : t.steps) { mine.add(s.id); }
        List<compliancequest__SQX_Complaint_Task__c> rows = new List<compliancequest__SQX_Complaint_Task__c>();
        List<Object> given = String.isBlank(assignments) ? new List<Object>() : (List<Object>) JSON.deserializeUntyped(assignments);
        for (Object o : given) {
            Map<String, Object> m = (Map<String, Object>) o;
            Id stepId = idOf(m.get('stepId'));
            Id who = idOf(m.get('assigneeId'));
            if (stepId == null || who == null || !mine.contains(stepId)) { continue; }
            compliancequest__SQX_Complaint_Task__c r = new compliancequest__SQX_Complaint_Task__c(Id = stepId, compliancequest__User_Queue__c = who);
            if (String.valueOf(who).startsWith('005')) { r.compliancequest__SQX_User__c = who; }
            rows.add(r);
        }
        Id newOwner = idOf(ownerId);
        Savepoint sp = Database.setSavepoint();
        try {
            if (!rows.isEmpty()) { update as user rows; }
            update as user new compliancequest__SQX_Complaint__c(Id = recordId, compliancequest__Activity_Code__c = FINISH);
            if (newOwner != null && newOwner != UserInfo.getUserId()) {
                update as user new compliancequest__SQX_Complaint__c(Id = recordId, OwnerId = newOwner);
            }
        } catch (Exception e) {
            Database.rollback(sp);
            throw new AuraHandledException('Triage was not finished: ' + CqSave.why(e));
        }
        return load(recordId);
    }

    // ---------------------------------------------------------------- helpers

    static void mustOwn(Id recordId) {
        compliancequest__SQX_Complaint__c c = [SELECT OwnerId, compliancequest__Status__c FROM compliancequest__SQX_Complaint__c WHERE Id = :recordId];
        if (c.OwnerId != UserInfo.getUserId() && !CqAccess.isAdmin()) {
            throw new AuraHandledException('Take the complaint first: only its owner, or an administrator, can triage it.');
        }
    }

    static Boolean inQueue(Id queueId) {
        return [SELECT COUNT() FROM GroupMember WHERE GroupId = :queueId AND UserOrGroupId = :UserInfo.getUserId()] > 0;
    }

    /** What CQ requires before a complaint can leave Draft (its validation rules), so triage can finish. */
    @TestVisible
    static void gaps(compliancequest__SQX_Complaint__c c, Triage t) {
        Map<String, Object> need = new Map<String, Object>{
            'Title' => c.compliancequest__Complaint_Title__c, 'Description' => c.compliancequest__Description__c,
            'Part' => c.compliancequest__SQX_Part__c, 'Occurrence Date' => c.compliancequest__Occurrence_Date__c,
            'Aware Date' => c.compliancequest__Aware_Date__c, 'Report Date' => c.compliancequest__Reported_Date__c,
            'Complaint Quantity' => c.compliancequest__Complaint_Quantity__c, 'Requested Action' => c.compliancequest__Requested_Action__c,
            'Country of Origin' => c.compliancequest__Country_of_Origin__c };
        Map<String, String> api = new Map<String, String>{
            'Title' => 'compliancequest__Complaint_Title__c', 'Description' => 'compliancequest__Description__c', 'Part' => 'compliancequest__SQX_Part__c',
            'Occurrence Date' => 'compliancequest__Occurrence_Date__c', 'Aware Date' => 'compliancequest__Aware_Date__c',
            'Report Date' => 'compliancequest__Reported_Date__c', 'Complaint Quantity' => 'compliancequest__Complaint_Quantity__c',
            'Requested Action' => 'compliancequest__Requested_Action__c', 'Country of Origin' => 'compliancequest__Country_of_Origin__c' };
        for (String k : new List<String>{ 'Title', 'Description', 'Part', 'Occurrence Date', 'Aware Date', 'Report Date', 'Complaint Quantity', 'Requested Action', 'Country of Origin' }) {
            Object v = need.get(k);
            if (v == null || (v instanceof String && String.isBlank((String) v))) { t.gaps.add(k); t.gapFields.add(api.get(k)); }
        }
    }

    static String label(Schema.SObjectField f, String value) {
        if (String.isBlank(value)) { return null; }
        for (Schema.PicklistEntry e : f.getDescribe().getPicklistValues()) { if (e.getValue() == value) { return e.getLabel(); } }
        return value;
    }

    static Id idOf(Object o) {
        if (o == null) { return null; }
        String s = String.valueOf(o).trim();
        if (String.isBlank(s)) { return null; }
        try { return Id.valueOf(s); } catch (Exception e) { return null; }
    }
}
