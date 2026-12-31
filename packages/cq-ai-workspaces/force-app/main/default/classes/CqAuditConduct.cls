/**
 * Conduct an internal audit (Lou, 27 Dec 2026: "the whole process is managed by us"; first step Conduct, for the lead
 * auditor and team). The audit's own record page in the Quality app opens our Audit Workspace (cqAuditWorkspace): the
 * checklist by section, one answer per question, the Audit Score as it builds, and a finding raised straight from a
 * failed question. Everything is CQ's own records: the audit, its Audit Checklist questions (Result) and Findings (linked
 * to the question by SQX_Audit_Checklist__c). Each answer saves one question, so CQ's rules check every change.
 *
 * The score here follows the Site Scorecard's Audit Score (Audit Points on each question): a passing answer is 1 point,
 * a failing one 0, a partial one half; Not Applicable, Skipped, Not Assessed and unanswered do not count. The scorecard
 * package keeps its own formula fields; this package cannot depend on them, so the same rule is kept here (POINTS).
 */
public with sharing class CqAuditConduct {

    /** Answer -> points. Anything not listed (Not Applicable, Skipped, Not Assessed, numbers) does not count. */
    @TestVisible
    public static final Map<String, Decimal> POINTS = new Map<String, Decimal>{
        'Pass' => 1, 'Conforming' => 1, 'Met' => 1, 'Acceptable' => 1, 'Green' => 1, 'Go' => 1,
        'Fail' => 0, 'Non-Conforming' => 0, 'Unmet' => 0, 'Unacceptable' => 0, 'Red' => 0, 'No Go' => 0,
        'Yellow' => 0.5, 'Partially Acceptable' => 0.5 };
    static final Set<String> CLOSED = new Set<String>{ 'Complete', 'Closed', 'Void' };

    public class Question {
        @AuraEnabled public Id id;
        @AuraEnabled public String section;
        @AuraEnabled public String topic;
        @AuraEnabled public String question;
        @AuraEnabled public String guidance;      // CQ's Rationale, shown to help the auditor
        @AuraEnabled public String resultType;    // controls which answers fit (Acceptance: Pass / Fail ...)
        @AuraEnabled public String result;
        @AuraEnabled public String outcome;       // pass, fail, partial, na (answered, not counted), open
        @AuraEnabled public Boolean locked;
        @AuraEnabled public Id findingId;
        @AuraEnabled public String findingName;
        @AuraEnabled public String findingType;
        @AuraEnabled public Id assigneeId;        // who answers it; null: anyone on the audit
        @AuraEnabled public String assigneeName;
        @AuraEnabled public Boolean mine = true;  // the person looking may answer it (the workspace shows only these)
        @AuraEnabled public Boolean submitted = false;   // its section or checklist was submitted: the answer is final
        @AuraEnabled public Datetime submittedOn;
        @AuraEnabled public Boolean submittable = false; // assigned, not yet submitted: answered, then submitted together
        @AuraEnabled public List<FileRef> files = new List<FileRef>();   // evidence attached to the question
    }
    /** A Salesforce File (its ContentDocument) attached to a question or a finding. */
    public class FileRef {
        @AuraEnabled public Id id;
        @AuraEnabled public String title;
        @AuraEnabled public String ext;
    }
    /**
     * Who answers a question and whether their answers are submitted: an LPA section (Status Submitted) or our own Audit
     * Checklist Assignment (Submitted On). holderId is that section or assignment.
     */
    public class Assignment {
        public Id holderId;
        public Boolean lpa = false;
        public Person who;
        public Boolean submitted = false;
        public Datetime submittedOn;
    }
    /** An opening or closing meeting: a Salesforce Event on the audit (Audit_Meeting__c says which), with its invitees. */
    public class Meeting {
        @AuraEnabled public Id id;
        @AuraEnabled public String kind;          // Opening, Closing
        @AuraEnabled public Datetime startAt;
        @AuraEnabled public Datetime endAt;
        @AuraEnabled public String location;
        @AuraEnabled public String notes;
        @AuraEnabled public Boolean held;         // the auditor marked it held (attendance and agenda recorded)
        @AuraEnabled public List<Id> attendeeIds = new List<Id>();   // invited (the calendar invite)
        @AuraEnabled public List<String> covered = new List<String>();  // agenda points covered
        @AuraEnabled public List<Person> attended = new List<Person>(); // who actually came
    }
    /** A standard point of the opening meeting's agenda (Audit Agenda Covered's values, ISO 19011). */
    public class AgendaItem {
        @AuraEnabled public String value;
        @AuraEnabled public String label;
    }
    /** Someone who can be invited: the lead auditor, the audit team, the auditee contact. */
    public class Person {
        @AuraEnabled public Id id;
        @AuraEnabled public String name;
        @AuraEnabled public String role;
    }
    /** A finding on the audit, with the question it came from (its number in the checklist), if any. */
    public class FindingRow {
        @AuraEnabled public Id id;
        @AuraEnabled public String name;
        @AuraEnabled public String title;
        @AuraEnabled public String findingType;
        @AuraEnabled public String severity;      // CQ's Severity/Consequence, optional (Lou, 27 Dec 2026)
        @AuraEnabled public String outcome;       // settled at the closing meeting: Accepted, Resolved in Meeting, Disputed
        @AuraEnabled public String note;          // how it was resolved, or the auditee's position
        @AuraEnabled public String status;
        @AuraEnabled public Integer questionNo;
        @AuraEnabled public String question;
    }
    public class Conduct {
        @AuraEnabled public Id id;
        @AuraEnabled public String name;
        @AuraEnabled public String title;
        @AuraEnabled public String auditType;
        @AuraEnabled public String status;
        @AuraEnabled public String stage;
        @AuraEnabled public String location;
        @AuraEnabled public String lead;
        @AuraEnabled public Date startDate;
        @AuraEnabled public Date endDate;
        @AuraEnabled public Boolean editable;     // the person can answer and the audit is not finished
        @AuraEnabled public String readOnlyReason;
        @AuraEnabled public Decimal score;        // percent of answered questions passed, one decimal; null until one counts
        @AuraEnabled public Integer total = 0;
        @AuraEnabled public Integer answered = 0; // with an answer of any kind
        @AuraEnabled public Integer passed = 0;
        @AuraEnabled public Integer failed = 0;
        @AuraEnabled public Integer partial = 0;
        @AuraEnabled public Integer notCounted = 0;
        @AuraEnabled public Integer findings = 0;
        @AuraEnabled public List<Question> questions = new List<Question>();
        @AuraEnabled public List<FindingRow> findingRows = new List<FindingRow>();
        @AuraEnabled public Meeting opening;
        @AuraEnabled public Meeting closing;
        @AuraEnabled public List<Person> people = new List<Person>();
        @AuraEnabled public List<AgendaItem> agenda = new List<AgendaItem>();
        // the scope, read out at the opening meeting
        @AuraEnabled public String category;
        @AuraEnabled public String standards;
        @AuraEnabled public String department;
        @AuraEnabled public String scope;
        @AuraEnabled public String auditeeScope;
    }

    @AuraEnabled
    public static Conduct load(Id auditId) {
        List<compliancequest__SQX_Audit__c> found = [
            SELECT Id, Name, compliancequest__Title__c, compliancequest__Audit_Type__c, compliancequest__Status__c, compliancequest__Stage__c,
                   compliancequest__SQX_Location__r.Name, compliancequest__SQX_Lead_Auditor__r.Name,
                   compliancequest__Start_Date__c, compliancequest__End_Date__c,
                   compliancequest__SQX_Lead_Auditor__c, compliancequest__SQX_Auditee_Contact__c, compliancequest__SQX_Auditee_Contact__r.Name,
                   compliancequest__Audit_Category__c, compliancequest__Standards__c, compliancequest__SQX_Department__r.Name,
                   compliancequest__Scope_Description__c, compliancequest__Auditee_Scope__c
            FROM compliancequest__SQX_Audit__c WHERE Id = :auditId LIMIT 1];
        if (found.isEmpty()) { throw fail('This audit could not be found, or you do not have access to it.'); }
        List<compliancequest__SQX_Finding__c> findings = [SELECT Id, Name, compliancequest__Finding_Type__c, compliancequest__SQX_Audit_Checklist__c,
                                                                 compliancequest__Title__c, compliancequest__Status__c, compliancequest__Severity__c,
                                                                 Closing_Outcome__c, Closing_Note__c
                                                          FROM compliancequest__SQX_Finding__c WHERE compliancequest__SQX_Audit__c = :auditId ORDER BY CreatedDate];
        List<compliancequest__SQX_Audit_Checklist__c> rows = [
                SELECT Id, compliancequest__Section__c, compliancequest__Topic__c, compliancequest__Objective__c, compliancequest__Rationale__c,
                       compliancequest__Result_Type__c, compliancequest__Result__c, compliancequest__Is_Locked__c,
                       compliancequest__SQX_Controlled_Document__c
                FROM compliancequest__SQX_Audit_Checklist__c WHERE compliancequest__SQX_Audit__c = :auditId
                ORDER BY compliancequest__Section__c NULLS LAST, Name];
        Conduct c = build(found[0], rows, findings, Schema.sObjectType.compliancequest__SQX_Audit_Checklist__c.isUpdateable());
        applyAssignees(c, assigneesOf(auditId, rows), UserInfo.getUserId());
        compliancequest__SQX_Audit__c a = found[0];
        c.category = a.compliancequest__Audit_Category__c;
        c.standards = a.compliancequest__Standards__c == null ? null : a.compliancequest__Standards__c.replace(';', ', ');
        c.department = a.compliancequest__SQX_Department__r?.Name;
        c.scope = a.compliancequest__Scope_Description__c;
        c.auditeeScope = a.compliancequest__Auditee_Scope__c;
        addMeetings(c, auditId);
        c.people = peopleOf(a);
        addFiles(c);
        c.agenda = agenda();
        return c;
    }

    @TestVisible
    static List<AgendaItem> agenda() {
        List<AgendaItem> out = new List<AgendaItem>();
        for (Schema.PicklistEntry e : Event.Audit_Agenda_Covered__c.getDescribe().getPicklistValues()) {
            if (!e.isActive()) { continue; }
            AgendaItem i = new AgendaItem(); i.value = e.getValue(); i.label = e.getLabel(); out.add(i);
        }
        return out;
    }

    static void addMeetings(Conduct c, Id auditId) {
        Map<Id, Event> byId = new Map<Id, Event>([
            SELECT Id, Audit_Meeting__c, StartDateTime, EndDateTime, Location, Description, Audit_Meeting_Held__c, Audit_Agenda_Covered__c
            FROM Event WHERE WhatId = :auditId AND IsChild = false AND Audit_Meeting__c != null ORDER BY CreatedDate DESC]);
        Map<Id, List<Id>> invitees = new Map<Id, List<Id>>();
        for (EventRelation r : [SELECT EventId, RelationId FROM EventRelation WHERE EventId IN :byId.keySet()]) {
            if (!invitees.containsKey(r.EventId)) { invitees.put(r.EventId, new List<Id>()); }
            invitees.get(r.EventId).add(r.RelationId);
        }
        Map<String, List<Person>> came = new Map<String, List<Person>>{ 'Opening' => new List<Person>(), 'Closing' => new List<Person>() };
        for (Audit_Meeting_Attendee__c r : [SELECT Meeting__c, Attendee__c, Attendee__r.Name FROM Audit_Meeting_Attendee__c
                                            WHERE Audit__c = :auditId AND Attendee__c != null ORDER BY CreatedDate]) {
            if (came.containsKey(r.Meeting__c)) { came.get(r.Meeting__c).add(person(r.Attendee__c, r.Attendee__r.Name, null)); }
        }
        for (Event e : byId.values()) {
            Meeting m = toMeeting(e, invitees.get(e.Id));
            if (came.containsKey(m.kind)) { m.attended = came.get(m.kind); }
            if (m.kind == 'Opening' && c.opening == null) { c.opening = m; }
            if (m.kind == 'Closing' && c.closing == null) { c.closing = m; }
        }
    }

    @TestVisible
    static Meeting toMeeting(Event e, List<Id> invitees) {
        Meeting m = new Meeting();
        m.id = e.Id; m.kind = e.Audit_Meeting__c; m.startAt = e.StartDateTime; m.endAt = e.EndDateTime;
        m.location = e.Location; m.notes = e.Description;
        m.held = e.Audit_Meeting_Held__c == true;
        if (invitees != null) { m.attendeeIds.addAll(invitees); }
        if (String.isNotBlank(e.Audit_Agenda_Covered__c)) { m.covered = e.Audit_Agenda_Covered__c.split(';'); }
        return m;
    }

    /** Who can be invited: the lead auditor, then the audit team, then the auditee contact; each person once. */
    static List<Person> peopleOf(compliancequest__SQX_Audit__c a) {
        List<Person> out = new List<Person>();
        Set<Id> seen = new Set<Id>();
        if (a.compliancequest__SQX_Lead_Auditor__c != null) {
            out.add(person(a.compliancequest__SQX_Lead_Auditor__c, a.compliancequest__SQX_Lead_Auditor__r.Name, 'Lead auditor'));
            seen.add(a.compliancequest__SQX_Lead_Auditor__c);
        }
        for (compliancequest__SQX_Audit_Team__c t : [SELECT compliancequest__SQX_User__c, compliancequest__SQX_User__r.Name, compliancequest__Role__c
                                                     FROM compliancequest__SQX_Audit_Team__c WHERE compliancequest__SQX_Audit__c = :a.Id
                                                     AND compliancequest__SQX_User__c != null ORDER BY CreatedDate]) {
            if (seen.add(t.compliancequest__SQX_User__c)) {
                out.add(person(t.compliancequest__SQX_User__c, t.compliancequest__SQX_User__r.Name, 'Audit team'));
            }
        }
        if (a.compliancequest__SQX_Auditee_Contact__c != null && seen.add(a.compliancequest__SQX_Auditee_Contact__c)) {
            out.add(person(a.compliancequest__SQX_Auditee_Contact__c, a.compliancequest__SQX_Auditee_Contact__r.Name, 'Auditee'));
        }
        return out;
    }
    static Person person(Id id, String name, String role) {
        Person p = new Person(); p.id = id; p.name = name; p.role = role; return p;
    }

    /** The workspace from the audit, its questions and findings: counts, the score, each question's finding. */
    @TestVisible
    static Conduct build(compliancequest__SQX_Audit__c a, List<compliancequest__SQX_Audit_Checklist__c> rows,
                         List<compliancequest__SQX_Finding__c> findings, Boolean canEdit) {
        Conduct c = new Conduct();
        c.id = a.Id; c.name = a.Name; c.title = a.compliancequest__Title__c; c.auditType = a.compliancequest__Audit_Type__c;
        c.status = a.compliancequest__Status__c; c.stage = a.compliancequest__Stage__c;
        c.location = a.compliancequest__SQX_Location__r?.Name; c.lead = a.compliancequest__SQX_Lead_Auditor__r?.Name;
        c.startDate = a.compliancequest__Start_Date__c; c.endDate = a.compliancequest__End_Date__c;
        Boolean closed = c.status != null && CLOSED.contains(c.status);
        c.editable = canEdit && !closed;
        c.readOnlyReason = !canEdit ? 'You can see this checklist but not answer it.'
            : (closed ? 'This audit is ' + c.status.toLowerCase() + ': the answers can no longer change.' : null);

        Map<Id, compliancequest__SQX_Finding__c> findingOf = new Map<Id, compliancequest__SQX_Finding__c>();
        for (compliancequest__SQX_Finding__c f : findings) {
            c.findings++;
            if (f.compliancequest__SQX_Audit_Checklist__c != null && !findingOf.containsKey(f.compliancequest__SQX_Audit_Checklist__c)) {
                findingOf.put(f.compliancequest__SQX_Audit_Checklist__c, f);
            }
        }
        Decimal earned = 0; Integer counted = 0;
        Map<Id, Integer> numberOf = new Map<Id, Integer>();
        Map<Id, String> textOf = new Map<Id, String>();
        for (compliancequest__SQX_Audit_Checklist__c r : rows) {
            numberOf.put(r.Id, numberOf.size() + 1);
            textOf.put(r.Id, r.compliancequest__Objective__c);
            Question q = toQuestion(r, findingOf.get(r.Id));
            c.questions.add(q);
            c.total++;
            if (q.outcome != 'open') { c.answered++; }
            if (q.outcome == 'pass') { c.passed++; } else if (q.outcome == 'fail') { c.failed++; }
            else if (q.outcome == 'partial') { c.partial++; } else if (q.outcome == 'na') { c.notCounted++; }
            Decimal p = POINTS.get(q.result);
            if (p != null) { earned += p; counted++; }
        }
        for (compliancequest__SQX_Finding__c f : findings) {
            FindingRow fr = new FindingRow();
            fr.id = f.Id; fr.name = f.Name; fr.title = f.compliancequest__Title__c; fr.findingType = f.compliancequest__Finding_Type__c;
            fr.severity = f.compliancequest__Severity__c;
            fr.outcome = f.Closing_Outcome__c;
            fr.note = f.Closing_Note__c;
            fr.status = f.compliancequest__Status__c;
            fr.questionNo = numberOf.get(f.compliancequest__SQX_Audit_Checklist__c);
            fr.question = textOf.get(f.compliancequest__SQX_Audit_Checklist__c);
            c.findingRows.add(fr);
        }
        c.score = counted == 0 ? null : (earned / counted * 100).setScale(1, System.RoundingMode.HALF_UP);
        return c;
    }

    /** Saves one answer (blank clears it) and returns the audit as it now stands, score included. */
    @AuraEnabled
    public static Conduct answer(Id questionId, String result) {
        compliancequest__SQX_Audit_Checklist__c r = questionOf(questionId);
        requireOpeningHeld(r.compliancequest__SQX_Audit__c);
        r.compliancequest__Result__c = String.isBlank(result) ? null : result;
        try {
            update r;
        } catch (DmlException e) {
            throw fail('CQ did not save this answer: ' + e.getDmlMessage(0));
        }
        return load(r.compliancequest__SQX_Audit__c);
    }

    /** A finding from a question (usually a failed one): CQ's Finding on the audit, linked to the question. */
    @AuraEnabled
    public static Conduct raiseFinding(Id questionId, String findingType, String title, String description, List<Id> documentIds,
                                       String severity, String riskJustification) {
        checkFinding(findingType, title);
        compliancequest__SQX_Audit_Checklist__c r = questionOf(questionId, false);
        return insertFinding(r.compliancequest__SQX_Audit__c, r.Id, findingType, title, description, documentIds, severity, riskJustification);
    }

    /** A finding the auditor saw that no question asks about. */
    @AuraEnabled
    public static Conduct addFinding(Id auditId, String findingType, String title, String description, List<Id> documentIds,
                                     String severity, String riskJustification) {
        checkFinding(findingType, title);
        return insertFinding(auditId, null, findingType, title, description, documentIds, severity, riskJustification);
    }

    /** Grades a finding again: Critical, Major, Minor or OFI. */
    @AuraEnabled
    public static Conduct gradeFinding(Id findingId, String findingType) {
        if (String.isBlank(findingType)) { throw fail('Choose a finding type.'); }
        List<compliancequest__SQX_Finding__c> fs = [SELECT Id, compliancequest__SQX_Audit__c FROM compliancequest__SQX_Finding__c WHERE Id = :findingId LIMIT 1];
        if (fs.isEmpty()) { throw fail('This finding could not be found.'); }
        fs[0].compliancequest__Finding_Type__c = findingType;
        try {
            update fs[0];
        } catch (DmlException e) {
            throw fail('CQ did not change the finding: ' + e.getDmlMessage(0));
        }
        return load(fs[0].compliancequest__SQX_Audit__c);
    }

    static void checkFinding(String findingType, String title) {
        if (String.isBlank(title)) { throw fail('Give the finding a title.'); }
        if (String.isBlank(findingType)) { throw fail('Choose whether the finding is Critical, Major, Minor or an OFI.'); }
    }

    static Conduct insertFinding(Id auditId, Id questionId, String findingType, String title, String description, List<Id> documentIds,
                                 String severity, String riskJustification) {
        List<compliancequest__SQX_Audit__c> audits = [SELECT Id, compliancequest__SQX_Location__c FROM compliancequest__SQX_Audit__c WHERE Id = :auditId LIMIT 1];
        if (audits.isEmpty()) { throw fail('This audit could not be found, or you do not have access to it.'); }
        requireOpeningHeld(auditId);
        compliancequest__SQX_Finding__c f = new compliancequest__SQX_Finding__c(
            compliancequest__SQX_Audit__c = auditId,
            compliancequest__SQX_Audit_Checklist__c = questionId,
            compliancequest__Finding_Source__c = 'Audit',
            compliancequest__Finding_Type__c = findingType,
            compliancequest__Title__c = title.trim().left(255),
            compliancequest__Description__c = String.isBlank(description) ? null : description.trim(),
            compliancequest__SQX_Location__c = audits[0].compliancequest__SQX_Location__c,
            compliancequest__Severity__c = String.isBlank(severity) ? null : severity,
            compliancequest__Risk_Justification__c = String.isBlank(riskJustification) ? null : riskJustification.trim());
        try {
            insert f;
            linkFiles(f.Id, documentIds);
        } catch (DmlException e) {
            throw fail('CQ did not save the finding: ' + e.getDmlMessage(0));
        }
        return load(auditId);
    }

    /**
     * Schedules or updates the opening or closing meeting (Lou, 27 Dec 2026: "Salesforce's own events"): one Event on the
     * audit per kind, so it shows on everyone's calendar and in the audit's activity. startIso is an ISO date-time; the
     * invitees are users, kept in step with the list given (the event's owner is never an invitee).
     */
    @AuraEnabled
    public static Conduct saveMeeting(Id auditId, String kind, String startIso, Integer minutes, String location, String notes, List<Id> attendeeIds) {
        if (kind != 'Opening' && kind != 'Closing') { throw fail('A meeting is either the opening or the closing meeting.'); }
        if (String.isBlank(startIso)) { throw fail('Choose when the meeting is.'); }
        Datetime startAt;
        try { startAt = (Datetime) JSON.deserialize('"' + startIso + '"', Datetime.class); }
        catch (Exception e) { throw fail('That meeting time could not be read.'); }
        Integer mins = minutes == null || minutes <= 0 ? 30 : minutes;
        List<compliancequest__SQX_Audit__c> audits = [SELECT Id, Name FROM compliancequest__SQX_Audit__c WHERE Id = :auditId LIMIT 1];
        if (audits.isEmpty()) { throw fail('This audit could not be found, or you do not have access to it.'); }

        List<Event> existing = [SELECT Id, OwnerId FROM Event WHERE WhatId = :auditId AND IsChild = false AND Audit_Meeting__c = :kind ORDER BY CreatedDate DESC LIMIT 1];
        Event e = existing.isEmpty() ? new Event(WhatId = auditId, Audit_Meeting__c = kind) : existing[0];
        e.Subject = (kind + ' meeting · ' + audits[0].Name).left(255);
        e.StartDateTime = startAt;
        e.EndDateTime = startAt.addMinutes(mins);
        e.Location = String.isBlank(location) ? null : location.trim().left(255);
        e.Description = String.isBlank(notes) ? null : notes.trim();
        try {
            upsert e;
            Id owner = existing.isEmpty() ? UserInfo.getUserId() : existing[0].OwnerId;
            Set<Id> wanted = new Set<Id>();
            for (Id i : attendeeIds == null ? new List<Id>() : attendeeIds) { if (i != null && i != owner) { wanted.add(i); } }
            List<EventRelation> toDrop = new List<EventRelation>();
            for (EventRelation r : [SELECT Id, RelationId FROM EventRelation WHERE EventId = :e.Id]) {
                if (!wanted.remove(r.RelationId)) { toDrop.add(r); }
            }
            List<EventRelation> toAdd = new List<EventRelation>();
            for (Id i : wanted) { toAdd.add(new EventRelation(EventId = e.Id, RelationId = i)); }
            if (!toDrop.isEmpty()) { delete toDrop; }
            if (!toAdd.isEmpty()) { insert toAdd; }
        } catch (DmlException ex) {
            throw fail('The meeting was not saved: ' + ex.getDmlMessage(0));
        }
        return load(auditId);
    }

    /**
     * What happened at the meeting (Lou, 27 Dec 2026): the agenda points covered, who actually came (Audit Meeting Attendee
     * rows: the audit, the person, the meeting) and whether it was held. held = true checks that someone came and, for the
     * opening meeting, that every agenda point was covered; held = false reopens it. The meeting must be scheduled first.
     */
    @AuraEnabled
    public static Conduct recordMeeting(Id auditId, String kind, List<String> covered, List<Id> attendedIds, Boolean held) {
        if (kind != 'Opening' && kind != 'Closing') { throw fail('A meeting is either the opening or the closing meeting.'); }
        List<Event> es = [SELECT Id FROM Event WHERE WhatId = :auditId AND IsChild = false AND Audit_Meeting__c = :kind ORDER BY CreatedDate DESC LIMIT 1];
        if (es.isEmpty()) { throw fail('Schedule the ' + kind.toLowerCase() + ' meeting first.'); }
        List<String> points = covered == null ? new List<String>() : covered;
        Set<Id> came = new Set<Id>();
        for (Id i : attendedIds == null ? new List<Id>() : attendedIds) { if (i != null) { came.add(i); } }
        if (held == true) {
            if (came.isEmpty()) { throw fail('Record who came before marking the meeting held.'); }
            if (kind == 'Closing') {
                Integer unsettled = [SELECT COUNT() FROM compliancequest__SQX_Finding__c WHERE compliancequest__SQX_Audit__c = :auditId AND Closing_Outcome__c = null];
                if (unsettled > 0) {
                    throw fail('Settle every finding with the auditee before marking the meeting held: '
                        + unsettled + (unsettled == 1 ? ' is' : ' are') + ' still to settle.');
                }
                // CQ will not make the report while a section is open (Lou, 29 Dec 2026), so it is caught here, before the meeting
                List<compliancequest__SQX_Audit_Checklist__c> rows = [
                    SELECT Id, compliancequest__SQX_Controlled_Document__c FROM compliancequest__SQX_Audit_Checklist__c WHERE compliancequest__SQX_Audit__c = :auditId];
                String waiting = notSubmitted(assigneesOf(auditId, rows));
                if (waiting != null) { throw fail('Every auditor submits their answers before the closing meeting. Still to submit: ' + waiting + '.'); }
            }
            if (kind == 'Opening') {
                Set<String> done = new Set<String>(points);
                List<String> missing = new List<String>();
                for (AgendaItem i : agenda()) { if (!done.contains(i.value)) { missing.add(i.label); } }
                if (!missing.isEmpty()) { throw fail('Cover every agenda point before marking the meeting held. Still to cover: ' + String.join(missing, ', ') + '.'); }
            }
        }
        Event e = es[0];
        e.Audit_Agenda_Covered__c = points.isEmpty() ? null : String.join(points, ';');
        if (held != null) { e.Audit_Meeting_Held__c = held; }
        try {
            update e;
            List<Audit_Meeting_Attendee__c> toDrop = new List<Audit_Meeting_Attendee__c>();
            for (Audit_Meeting_Attendee__c r : [SELECT Id, Attendee__c FROM Audit_Meeting_Attendee__c WHERE Audit__c = :auditId AND Meeting__c = :kind]) {
                if (!came.remove(r.Attendee__c)) { toDrop.add(r); }
            }
            List<Audit_Meeting_Attendee__c> toAdd = new List<Audit_Meeting_Attendee__c>();
            for (Id i : came) { toAdd.add(new Audit_Meeting_Attendee__c(Audit__c = auditId, Meeting__c = kind, Attendee__c = i)); }
            if (!toDrop.isEmpty()) { delete toDrop; }
            if (!toAdd.isEmpty()) { insert toAdd; }
        } catch (DmlException ex) {
            throw fail('The meeting was not saved: ' + ex.getDmlMessage(0));
        }
        return load(auditId);
    }

    /**
     * Reopens the person's submitted answers on this audit (Lou, 27 Dec 2026: a Reopen Checklist button), so they can
     * change an answer and submit again: their LPA sections back to In Progress, their checklists' Submitted On cleared.
     * The org's own rules still apply (its LPA setup may leave reopening to the LPA coordinator); its message is shown.
     */
    @AuraEnabled
    public static Conduct reopenAnswers(Id auditId) {
        List<compliancequest__SQX_Audit__c> audits = [SELECT compliancequest__Status__c FROM compliancequest__SQX_Audit__c WHERE Id = :auditId LIMIT 1];
        if (audits.isEmpty()) { throw fail('This audit could not be found, or you do not have access to it.'); }
        if (audits[0].compliancequest__Status__c != null && CLOSED.contains(audits[0].compliancequest__Status__c)) {
            throw fail('This audit is ' + audits[0].compliancequest__Status__c.toLowerCase() + ': its answers can no longer change.');
        }
        List<compliancequest__SQX_Audit_Checklist__c> rows = [
            SELECT Id, compliancequest__SQX_Controlled_Document__c FROM compliancequest__SQX_Audit_Checklist__c WHERE compliancequest__SQX_Audit__c = :auditId];
        Map<Id, Assignment> who = assigneesOf(auditId, rows);
        Map<Id, Assignment> holders = new Map<Id, Assignment>();
        for (Assignment x : who.values()) {
            if (x.who.id == UserInfo.getUserId() && x.submitted) { holders.put(x.holderId, x); }
        }
        if (holders.isEmpty()) { throw fail('You have no submitted answers on this audit.'); }
        List<SObject> toUpdate = new List<SObject>();
        for (Assignment x : holders.values()) {
            if (x.lpa) {
                SObject section = x.holderId.getSObjectType().newSObject(x.holderId);
                section.put('Status__c', 'In Progress');
                section.put('Submitted_On__c', null);
                toUpdate.add(section);
            } else {
                toUpdate.add(new Audit_Checklist_Assignment__c(Id = x.holderId, Submitted_On__c = null));
            }
        }
        try {
            update toUpdate;
        } catch (DmlException e) {
            throw fail('Your checklist was not reopened: ' + e.getDmlMessage(0));
        }
        return load(auditId);
    }

    // ------------------------------------------------------------------ files (Lou, 27 Dec 2026: evidence on a question and a finding)
    /** Each question's Salesforce Files, newest first. */
    static void addFiles(Conduct c) {
        Map<Id, Question> byId = new Map<Id, Question>();
        for (Question q : c.questions) { byId.put(q.id, q); }
        if (byId.isEmpty()) { return; }
        for (ContentDocumentLink l : [SELECT LinkedEntityId, ContentDocumentId, ContentDocument.Title, ContentDocument.FileExtension
                                      FROM ContentDocumentLink WHERE LinkedEntityId IN :byId.keySet()
                                      ORDER BY ContentDocument.CreatedDate DESC]) {
            FileRef f = new FileRef();
            f.id = l.ContentDocumentId; f.title = l.ContentDocument.Title; f.ext = l.ContentDocument.FileExtension;
            byId.get(l.LinkedEntityId).files.add(f);
        }
    }

    /** Links files to a record (a finding, from the audit or its question), skipping any already linked. */
    @TestVisible
    static void linkFiles(Id recordId, List<Id> documentIds) {
        if (recordId == null || documentIds == null || documentIds.isEmpty()) { return; }
        Set<Id> wanted = new Set<Id>(documentIds);
        wanted.remove(null);
        for (ContentDocumentLink l : [SELECT ContentDocumentId FROM ContentDocumentLink WHERE LinkedEntityId = :recordId AND ContentDocumentId IN :wanted]) {
            wanted.remove(l.ContentDocumentId);
        }
        List<ContentDocumentLink> links = new List<ContentDocumentLink>();
        for (Id d : wanted) { links.add(new ContentDocumentLink(LinkedEntityId = recordId, ContentDocumentId = d, ShareType = 'V', Visibility = 'AllUsers')); }
        if (!links.isEmpty()) { insert links; }
    }

    /**
     * Files added in the finding pop-up go on the audit until the finding is saved. When the pop-up is cancelled they are
     * removed again, only those the person uploaded themselves in it.
     */
    @AuraEnabled
    public static void discardFiles(List<Id> documentIds) {
        if (documentIds == null || documentIds.isEmpty()) { return; }
        List<ContentDocument> mine = [SELECT Id FROM ContentDocument WHERE Id IN :documentIds AND OwnerId = :UserInfo.getUserId()];
        try {
            if (!mine.isEmpty()) { delete mine; }
        } catch (DmlException e) {
            throw fail('The files were not removed: ' + e.getDmlMessage(0));
        }
    }

    /** The audit as it now stands, after files were attached to a question (the upload itself is Salesforce's own). */
    @AuraEnabled
    public static Conduct reload(Id auditId) { return load(auditId); }

    /**
     * Settles a finding with the auditee at the closing meeting (Lou, 29 Dec 2026), in CQ's own fields:
     *   Accepted             - Response Required: it goes into the report for the auditee to answer.
     *   Resolved in Meeting  - closed there: Status Closed, Resolution Effective, Closed Date today, the note as the
     *                          Closure Comment; no response needed.
     *   Disputed             - Response Required, with the auditee's position as the note.
     * A note is needed for Resolved and Disputed. Changing a Resolved finding to another outcome reopens it (Draft).
     * Nothing changes once the closing meeting is held.
     */
    @AuraEnabled
    public static Conduct settleFinding(Id findingId, String outcome, String note) {
        Set<String> outcomes = new Set<String>{ 'Accepted', 'Resolved in Meeting', 'Disputed' };
        if (!outcomes.contains(outcome)) { throw fail('A finding is Accepted, Resolved in Meeting or Disputed.'); }
        if (outcome != 'Accepted' && String.isBlank(note)) {
            throw fail(outcome == 'Disputed' ? 'Record the auditee\'s position.' : 'Say how it was resolved in the meeting.');
        }
        List<compliancequest__SQX_Finding__c> fs = [SELECT Id, compliancequest__SQX_Audit__c, Closing_Outcome__c FROM compliancequest__SQX_Finding__c WHERE Id = :findingId LIMIT 1];
        if (fs.isEmpty()) { throw fail('This finding could not be found.'); }
        compliancequest__SQX_Finding__c f = fs[0];
        if ([SELECT COUNT() FROM Event WHERE WhatId = :f.compliancequest__SQX_Audit__c AND IsChild = false AND Audit_Meeting__c = 'Closing' AND Audit_Meeting_Held__c = true] > 0) {
            throw fail('The closing meeting is held: reopen it to change how a finding was settled.');
        }
        f.Closing_Outcome__c = outcome;
        f.Closing_Note__c = String.isBlank(note) ? null : note.trim();
        if (outcome == 'Resolved in Meeting') {
            f.compliancequest__Status__c = 'Closed';
            f.compliancequest__Resolution__c = 'Effective';
            f.compliancequest__Closed_Date__c = Date.today();
            f.compliancequest__Closure_Comment__c = note.trim();
            f.compliancequest__Response_Required__c = false;
        } else {
            if (fs[0].Closing_Outcome__c == 'Resolved in Meeting') {
                f.compliancequest__Status__c = 'Draft';
                f.compliancequest__Resolution__c = null;
                f.compliancequest__Closed_Date__c = null;
                f.compliancequest__Closure_Comment__c = null;
            }
            f.compliancequest__Response_Required__c = true;
        }
        try {
            update f;
        } catch (DmlException e) {
            throw fail('CQ did not settle the finding: ' + e.getDmlMessage(0));
        }
        return load(f.compliancequest__SQX_Audit__c);
    }

    /**
     * The checklist and the findings start once the opening meeting is held (Lou, 27 Dec 2026). LPA audits, which have no
     * meetings, will be handled later.
     */
    @TestVisible
    static void requireOpeningHeld(Id auditId) {
        if ([SELECT COUNT() FROM Event WHERE WhatId = :auditId AND IsChild = false AND Audit_Meeting__c = 'Opening' AND Audit_Meeting_Held__c = true] == 0) {
            throw fail('Hold the opening meeting first: the checklist starts once it is marked held.');
        }
    }

    /** An error the person reads: AuraHandledException shows "Script-thrown exception" unless the message is set. */
    @TestVisible
    static AuraHandledException fail(String message) {
        AuraHandledException e = new AuraHandledException(message);
        e.setMessage(message);
        return e;
    }

    static compliancequest__SQX_Audit_Checklist__c questionOf(Id questionId) { return questionOf(questionId, true); }
    /** The question, if the person may act on it; toAnswer also refuses one whose answers were submitted (a finding may still be raised). */
    static compliancequest__SQX_Audit_Checklist__c questionOf(Id questionId, Boolean toAnswer) {
        List<compliancequest__SQX_Audit_Checklist__c> rs = [SELECT Id, compliancequest__SQX_Audit__c, compliancequest__Is_Locked__c,
                                                                   compliancequest__SQX_Controlled_Document__c
                                                            FROM compliancequest__SQX_Audit_Checklist__c WHERE Id = :questionId LIMIT 1];
        if (rs.isEmpty()) { throw fail('This question could not be found.'); }
        if (rs[0].compliancequest__Is_Locked__c == true) { throw fail('This question is locked in CQ and cannot change.'); }
        Assignment who = assigneesOf(rs[0].compliancequest__SQX_Audit__c, rs).get(rs[0].Id);
        if (who != null && who.who.id != UserInfo.getUserId()) {
            throw fail('This question is assigned to ' + who.who.name + '. Only they can answer it.');
        }
        if (toAnswer && who != null && who.submitted) {
            throw fail('These answers were submitted, so they can no longer change.');
        }
        return rs[0];
    }

    /**
     * Who answers each question (Lou, 27 Dec 2026: an auditor sees only the questions assigned to them) and whether those
     * answers are submitted (then final). Our own Audit Checklist Assignment comes first: one auditor per checklist (the
     * question's audit criteria document). Then, in an org that has it, the LPA section (LPA_Section__r: its Assigned
     * Auditor and Status), read by name so this package does not depend on it. A question with neither is anyone's.
     */
    @TestVisible
    static Map<Id, Assignment> assigneesOf(Id auditId, List<compliancequest__SQX_Audit_Checklist__c> rows) {
        Map<Id, Assignment> out = new Map<Id, Assignment>();
        if (rows.isEmpty()) { return out; }
        Map<Id, Assignment> byChecklist = new Map<Id, Assignment>();
        for (Audit_Checklist_Assignment__c r : [SELECT Id, Checklist__c, Auditor__c, Auditor__r.Name, Submitted_On__c FROM Audit_Checklist_Assignment__c
                                                WHERE Audit__c = :auditId AND Checklist__c != null AND Auditor__c != null]) {
            Assignment x = new Assignment();
            x.holderId = r.Id; x.who = person(r.Auditor__c, r.Auditor__r.Name, null);
            x.submitted = r.Submitted_On__c != null; x.submittedOn = r.Submitted_On__c;
            byChecklist.put(r.Checklist__c, x);
        }
        for (compliancequest__SQX_Audit_Checklist__c r : rows) {
            Assignment x = byChecklist.get(r.compliancequest__SQX_Controlled_Document__c);
            if (x != null) { out.put(r.Id, x); }
        }
        if (out.size() < rows.size() && hasLpa()) {
            Set<Id> ids = new Map<Id, compliancequest__SQX_Audit_Checklist__c>(rows).keySet();
            Map<Id, Assignment> bySection = new Map<Id, Assignment>();
            try {
                for (SObject r : Database.query('SELECT Id, LPA_Section__c, LPA_Section__r.Assigned_Auditor__c, LPA_Section__r.Assigned_Auditor__r.Name, '
                        + 'LPA_Section__r.Status__c, LPA_Section__r.Submitted_On__c FROM compliancequest__SQX_Audit_Checklist__c WHERE Id IN :ids')) {
                    if (out.containsKey(r.Id)) { continue; }
                    SObject section = r.getSObject('LPA_Section__r');
                    SObject auditor = section == null ? null : section.getSObject('Assigned_Auditor__r');
                    if (auditor == null) { continue; }
                    Id sectionId = (Id) r.get('LPA_Section__c');
                    Assignment x = bySection.get(sectionId);
                    if (x == null) {
                        x = new Assignment();
                        x.holderId = sectionId; x.lpa = true;
                        x.who = person((Id) section.get('Assigned_Auditor__c'), (String) auditor.get('Name'), null);
                        x.submitted = section.get('Status__c') == 'Submitted';
                        x.submittedOn = (Datetime) section.get('Submitted_On__c');
                        bySection.put(sectionId, x);
                    }
                    out.put(r.Id, x);
                }
            } catch (Exception e) {
                // an org whose LPA sections look different: the questions stay open to everyone on the audit
            }
        }
        return out;
    }
    /** The auditors with answers not yet submitted, by name, or null when all are in. */
    @TestVisible
    static String notSubmitted(Map<Id, Assignment> who) {
        Set<String> names = new Set<String>();
        for (Assignment x : who.values()) { if (!x.submitted) { names.add(x.who.name); } }
        return names.isEmpty() ? null : String.join(new List<String>(names), ', ');
    }
    static Boolean hasLpa() {
        return compliancequest__SQX_Audit_Checklist__c.SObjectType.getDescribe().fields.getMap().containsKey('lpa_section__c');
    }

    /** Marks each question with its assignee and whether the person looking may answer it. */
    @TestVisible
    static void applyAssignees(Conduct c, Map<Id, Assignment> who, Id me) {
        for (Question q : c.questions) {
            Assignment x = who.get(q.id);
            if (x == null) { continue; }
            q.assigneeId = x.who.id; q.assigneeName = x.who.name; q.mine = x.who.id == me;
            q.submitted = x.submitted; q.submittedOn = x.submittedOn;
            q.submittable = !x.submitted;
        }
    }

    /**
     * Submits the person's answers on this audit (Lou, 27 Dec 2026): every section or checklist assigned to them that is
     * not yet submitted, once each of its questions is answered. The answers are then final; an LPA section marked
     * Submitted can only be reopened by the LPA coordinator, as before.
     */
    @AuraEnabled
    public static Conduct submitAnswers(Id auditId) {
        List<compliancequest__SQX_Audit_Checklist__c> rows = [
            SELECT Id, compliancequest__Result__c, compliancequest__SQX_Controlled_Document__c
            FROM compliancequest__SQX_Audit_Checklist__c WHERE compliancequest__SQX_Audit__c = :auditId];
        Map<Id, Assignment> who = assigneesOf(auditId, rows);
        Id me = UserInfo.getUserId();
        Map<Id, Assignment> holders = new Map<Id, Assignment>();
        Integer openCount = 0;
        for (compliancequest__SQX_Audit_Checklist__c r : rows) {
            Assignment x = who.get(r.Id);
            if (x == null || x.who.id != me || x.submitted) { continue; }
            holders.put(x.holderId, x);
            if (String.isBlank(r.compliancequest__Result__c)) { openCount++; }
        }
        if (holders.isEmpty()) { throw fail('You have no answers waiting to be submitted on this audit.'); }
        requireOpeningHeld(auditId);
        if (openCount > 0) { throw fail('Answer all your questions first: ' + openCount + (openCount == 1 ? ' is' : ' are') + ' still open.'); }
        Datetime submittedAt = System.now();
        List<SObject> toUpdate = new List<SObject>();
        for (Assignment x : holders.values()) {
            if (x.lpa) {
                SObject section = x.holderId.getSObjectType().newSObject(x.holderId);
                section.put('Status__c', 'Submitted');
                section.put('Submitted_On__c', submittedAt);
                toUpdate.add(section);
            } else {
                toUpdate.add(new Audit_Checklist_Assignment__c(Id = x.holderId, Submitted_On__c = submittedAt));
            }
        }
        try {
            update toUpdate;
        } catch (DmlException e) {
            throw fail('Your answers were not submitted: ' + e.getDmlMessage(0));
        }
        return load(auditId);
    }

    @TestVisible
    static Question toQuestion(compliancequest__SQX_Audit_Checklist__c r, compliancequest__SQX_Finding__c f) {
        Question q = new Question();
        q.id = r.Id; q.section = r.compliancequest__Section__c; q.topic = r.compliancequest__Topic__c;
        q.question = r.compliancequest__Objective__c; q.guidance = r.compliancequest__Rationale__c;
        q.resultType = r.compliancequest__Result_Type__c; q.result = r.compliancequest__Result__c;
        q.locked = r.compliancequest__Is_Locked__c == true;
        q.outcome = outcomeOf(q.result);
        if (f != null) { q.findingId = f.Id; q.findingName = f.Name; q.findingType = f.compliancequest__Finding_Type__c; }
        return q;
    }

    @TestVisible
    static String outcomeOf(String result) {
        if (String.isBlank(result)) { return 'open'; }
        Decimal p = POINTS.get(result);
        return p == null ? 'na' : (p == 1 ? 'pass' : (p == 0 ? 'fail' : 'partial'));
    }
}
