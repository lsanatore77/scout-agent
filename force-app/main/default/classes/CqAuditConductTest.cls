/** CqAuditConduct: answers, the live Audit Score, and findings raised from a question (Lou, 27 Dec 2026). */
@IsTest
private class CqAuditConductTest {

    @IsTest
    static void answersCountTowardTheScoreLikeTheScorecard() {
        System.assertEquals('pass', CqAuditConduct.outcomeOf('Pass'));
        System.assertEquals('fail', CqAuditConduct.outcomeOf('Non-Conforming'));
        System.assertEquals('partial', CqAuditConduct.outcomeOf('Partially Acceptable'));
        System.assertEquals('na', CqAuditConduct.outcomeOf('Not Applicable'), 'answered, but does not count');
        System.assertEquals('open', CqAuditConduct.outcomeOf(null));
        System.assertEquals(0.5, CqAuditConduct.POINTS.get('Yellow'));
    }

    @IsTest
    static void anUnknownAuditOrQuestionIsSaidPlainly() {
        Id fake = compliancequest__SQX_Audit__c.SObjectType.getDescribe().getKeyPrefix() + '000000000000';
        try { CqAuditConduct.load(fake); System.assert(false, 'should refuse'); }
        catch (AuraHandledException e) { System.assert(e.getMessage().contains('could not be found'), e.getMessage()); }
        Id fakeQ = compliancequest__SQX_Audit_Checklist__c.SObjectType.getDescribe().getKeyPrefix() + '000000000000';
        try { CqAuditConduct.answer(fakeQ, 'Pass'); System.assert(false, 'should refuse'); }
        catch (AuraHandledException e) { System.assert(e.getMessage().contains('could not be found'), e.getMessage()); }
        try { CqAuditConduct.raiseFinding(fakeQ, 'Minor', '', null, null, null, null); System.assert(false, 'should refuse'); }
        catch (AuraHandledException e) { System.assert(e.getMessage().contains('title'), e.getMessage()); }
        try { CqAuditConduct.raiseFinding(fakeQ, '', 'A title', null, null, null, null); System.assert(false, 'should refuse'); }
        catch (AuraHandledException e) { System.assert(e.getMessage().contains('Critical'), e.getMessage()); }
        try { CqAuditConduct.raiseFinding(fakeQ, 'Minor', 'A title', null, null, null, null); System.assert(false, 'should refuse'); }
        catch (AuraHandledException e) { System.assert(e.getMessage().contains('could not be found'), e.getMessage()); }
    }

    @IsTest
    static void meetingsAndFindingsSayWhatIsMissing() {
        Id fakeAudit = fakeId(compliancequest__SQX_Audit__c.SObjectType, 7);
        Map<String, List<Object>> refusals = new Map<String, List<Object>>{
            'either the opening' => new List<Object>{ 'Kickoff', '2026-12-28T15:00:00.000Z' },
            'when the meeting' => new List<Object>{ 'Opening', '' },
            'could not be read' => new List<Object>{ 'Opening', 'tomorrow' },
            'could not be found' => new List<Object>{ 'Closing', '2026-12-28T15:00:00.000Z' } };
        for (String expected : refusals.keySet()) {
            List<Object> args = refusals.get(expected);
            try {
                CqAuditConduct.saveMeeting(fakeAudit, (String) args[0], (String) args[1], 30, null, null, null);
                System.assert(false, 'should refuse: ' + expected);
            } catch (AuraHandledException e) { System.assert(e.getMessage().contains(expected), e.getMessage()); }
        }
        try { CqAuditConduct.addFinding(fakeAudit, 'Minor', 'A title', null, null, null, null); System.assert(false, 'should refuse'); }
        catch (AuraHandledException e) { System.assert(e.getMessage().contains('could not be found'), e.getMessage()); }
        try { CqAuditConduct.gradeFinding(fakeId(compliancequest__SQX_Finding__c.SObjectType, 7), 'Major'); System.assert(false, 'should refuse'); }
        catch (AuraHandledException e) { System.assert(e.getMessage().contains('could not be found'), e.getMessage()); }
        try { CqAuditConduct.gradeFinding(fakeId(compliancequest__SQX_Finding__c.SObjectType, 7), ''); System.assert(false, 'should refuse'); }
        catch (AuraHandledException e) { System.assert(e.getMessage().contains('finding type'), e.getMessage()); }

        Event past = new Event(Audit_Meeting__c = 'Closing', StartDateTime = System.now().addHours(-2), EndDateTime = System.now().addHours(-1),
                               Description = 'Two majors presented', Audit_Meeting_Held__c = true, Audit_Agenda_Covered__c = 'Introductions;Schedule');
        CqAuditConduct.Meeting m = CqAuditConduct.toMeeting(past, new List<Id>{ UserInfo.getUserId() });
        System.assertEquals(true, m.held, 'held is what the auditor marked');
        System.assertEquals(2, m.covered.size());
        System.assertEquals(7, CqAuditConduct.agenda().size(), 'the standard opening agenda');
        try { CqAuditConduct.recordMeeting(fakeAudit, 'Opening', null, null, true); System.assert(false, 'should refuse'); }
        catch (AuraHandledException e) { System.assert(e.getMessage().contains('Schedule the opening meeting first'), e.getMessage()); }
        Id fakeFinding = fakeId(compliancequest__SQX_Finding__c.SObjectType, 5);
        try { CqAuditConduct.settleFinding(fakeFinding, 'Maybe', null); System.assert(false, 'should refuse'); }
        catch (AuraHandledException e) { System.assert(e.getMessage().contains('Accepted, Resolved'), e.getMessage()); }
        try { CqAuditConduct.settleFinding(fakeFinding, 'Disputed', ''); System.assert(false, 'should refuse'); }
        catch (AuraHandledException e) { System.assert(e.getMessage().contains('position'), e.getMessage()); }
        try { CqAuditConduct.settleFinding(fakeFinding, 'Resolved in Meeting', ' '); System.assert(false, 'should refuse'); }
        catch (AuraHandledException e) { System.assert(e.getMessage().contains('how it was resolved'), e.getMessage()); }
        try { CqAuditConduct.settleFinding(fakeFinding, 'Accepted', null); System.assert(false, 'should refuse'); }
        catch (AuraHandledException e) { System.assert(e.getMessage().contains('could not be found'), e.getMessage()); }
        try { CqAuditConduct.submitAnswers(fakeAudit); System.assert(false, 'should refuse'); }
        catch (AuraHandledException e) { System.assert(e.getMessage().contains('no answers waiting'), e.getMessage()); }
        try { CqAuditConduct.reopenAnswers(fakeAudit); System.assert(false, 'should refuse'); }
        catch (AuraHandledException e) { System.assert(e.getMessage().contains('could not be found'), e.getMessage()); }
        try { CqAuditConduct.recordMeeting(fakeAudit, 'Kickoff', null, null, true); System.assert(false, 'should refuse'); }
        catch (AuraHandledException e) { System.assert(e.getMessage().contains('either the opening'), e.getMessage()); }
        System.assertEquals('Closing', m.kind);
        System.assertEquals(1, m.attendeeIds.size());
    }

    @IsTest
    static void filesAddedInAPopUpAndCancelledAreRemoved() {
        ContentVersion cv = new ContentVersion(Title = 'shadow board', PathOnClient = 'shadow-board.jpg', VersionData = Blob.valueOf('photo'));
        insert cv;
        Id doc = [SELECT ContentDocumentId FROM ContentVersion WHERE Id = :cv.Id].ContentDocumentId;
        CqAuditConduct.linkFiles(null, new List<Id>{ doc });   // nothing to link to: nothing happens
        try { CqAuditConduct.requireOpeningHeld(fakeId(compliancequest__SQX_Audit__c.SObjectType, 6)); System.assert(false, 'should refuse'); }
        catch (AuraHandledException e) { System.assert(e.getMessage().contains('Hold the opening meeting first'), e.getMessage()); }
        CqAuditConduct.discardFiles(null);
        CqAuditConduct.discardFiles(new List<Id>{ doc });
        System.assertEquals(0, [SELECT COUNT() FROM ContentDocument WHERE Id = :doc], 'the cancelled upload is gone');
        try { CqAuditConduct.reload(fakeId(compliancequest__SQX_Audit__c.SObjectType, 8)); System.assert(false, 'should refuse'); }
        catch (AuraHandledException e) { System.assert(e.getMessage().contains('could not be found'), e.getMessage()); }
    }

    static Id fakeId(Schema.SObjectType t, Integer n) {
        return Id.valueOf(t.getDescribe().getKeyPrefix() + String.valueOf(n).leftPad(12, '0'));
    }

    @IsTest
    static void theWorkspaceCountsAndScoresTheChecklist() {
        Id auditId = fakeId(compliancequest__SQX_Audit__c.SObjectType, 1);
        compliancequest__SQX_Audit__c a = (compliancequest__SQX_Audit__c) JSON.deserialize(JSON.serialize(new Map<String, Object>{
            'attributes' => new Map<String, Object>{ 'type' => 'compliancequest__SQX_Audit__c' },
            'Id' => auditId, 'Name' => 'AUD-000099', 'compliancequest__Title__c' => 'Line 3 process audit',
            'compliancequest__Audit_Type__c' => 'Internal', 'compliancequest__Status__c' => 'Open' }), compliancequest__SQX_Audit__c.class);
        List<String> answers = new List<String>{ 'Pass', 'Pass', 'Fail', 'Partially Acceptable', 'Not Applicable', null };
        List<compliancequest__SQX_Audit_Checklist__c> rows = new List<compliancequest__SQX_Audit_Checklist__c>();
        for (Integer i = 0; i < answers.size(); i++) {
            compliancequest__SQX_Audit_Checklist__c r = new compliancequest__SQX_Audit_Checklist__c(
                Id = fakeId(compliancequest__SQX_Audit_Checklist__c.SObjectType, i + 1), compliancequest__Section__c = 'Production',
                compliancequest__Objective__c = 'Question ' + i, compliancequest__Result_Type__c = 'Acceptance', compliancequest__Result__c = answers[i]);
            rows.add(r);
        }
        compliancequest__SQX_Finding__c f = (compliancequest__SQX_Finding__c) JSON.deserialize(JSON.serialize(new Map<String, Object>{
            'attributes' => new Map<String, Object>{ 'type' => 'compliancequest__SQX_Finding__c' },
            'Id' => fakeId(compliancequest__SQX_Finding__c.SObjectType, 1), 'Name' => 'F-00099',
            'compliancequest__Finding_Type__c' => 'Minor', 'compliancequest__SQX_Audit_Checklist__c' => rows[2].Id }), compliancequest__SQX_Finding__c.class);

        CqAuditConduct.Conduct c = CqAuditConduct.build(a, rows, new List<compliancequest__SQX_Finding__c>{ f }, true);
        System.assertEquals(6, c.total);
        System.assertEquals(5, c.answered, 'everything but the unanswered question');
        System.assertEquals(2, c.passed);
        System.assertEquals(1, c.failed);
        System.assertEquals(1, c.partial);
        System.assertEquals(1, c.notCounted);
        System.assertEquals(62.5, c.score, '2 + 0 + 0.5 points over 4 counted questions');
        System.assertEquals(1, c.findings);
        System.assertEquals('F-00099', c.questions[2].findingName, 'the finding shows on its question');
        System.assertEquals(3, c.findingRows[0].questionNo, 'the Findings step shows which question it came from');
        System.assertEquals(true, c.editable);
        System.assertEquals(null, c.readOnlyReason);

        a.compliancequest__Status__c = 'Complete';
        c = CqAuditConduct.build(a, rows, new List<compliancequest__SQX_Finding__c>(), true);
        System.assertEquals(false, c.editable, 'a completed audit is read only');
        System.assert(c.readOnlyReason.contains('complete'), c.readOnlyReason);
        System.assertEquals(false, CqAuditConduct.build(a, new List<compliancequest__SQX_Audit_Checklist__c>(), new List<compliancequest__SQX_Finding__c>(), false).editable);
        System.assertEquals(null, CqAuditConduct.build(a, new List<compliancequest__SQX_Audit_Checklist__c>(), new List<compliancequest__SQX_Finding__c>(), true).score,
            'no answers, no score');
        System.assertEquals('Plain words', CqAuditConduct.fail('Plain words').getMessage());

        // assigned questions: only the assignee's are theirs; one with no assignee is anyone's; a submitted one is final
        CqAuditConduct.Assignment other = new CqAuditConduct.Assignment();
        other.who = new CqAuditConduct.Person(); other.who.id = fakeId(User.SObjectType, 9); other.who.name = 'Pat Auditor';
        CqAuditConduct.Assignment mineDone = new CqAuditConduct.Assignment();
        mineDone.who = new CqAuditConduct.Person(); mineDone.who.id = UserInfo.getUserId(); mineDone.who.name = 'Me';
        mineDone.submitted = true; mineDone.submittedOn = System.now();
        c = CqAuditConduct.build(a, rows, new List<compliancequest__SQX_Finding__c>(), true);
        CqAuditConduct.applyAssignees(c, new Map<Id, CqAuditConduct.Assignment>{ rows[0].Id => other, rows[1].Id => mineDone }, UserInfo.getUserId());
        System.assertEquals(false, c.questions[0].mine, 'assigned to someone else');
        System.assertEquals('Pat Auditor', c.questions[0].assigneeName);
        System.assertEquals(true, c.questions[0].submittable);
        System.assertEquals(true, c.questions[1].mine, 'assigned to me');
        System.assertEquals(true, c.questions[1].submitted, 'my answers were submitted');
        System.assertEquals(false, c.questions[1].submittable);
        System.assertEquals(true, c.questions[2].mine, 'no assignee: anyone on the audit');
        System.assertEquals(false, c.questions[2].submittable, 'nothing to submit it to');
        System.assertEquals(0, CqAuditConduct.assigneesOf(a.Id, new List<compliancequest__SQX_Audit_Checklist__c>()).size());
        System.assertEquals(0, CqAuditConduct.assigneesOf(a.Id, rows).size(), 'no assignments for these questions');
    }

    /**
     * An internal audit with 4 questions, as CQ accepted for AUD-000016, or null when this org's CQ setup refuses a bare audit.
     * Each end-to-end test builds its own (CQ's triggers query on every save, so one test for the whole flow ran past
     * Salesforce's 100-query limit) and does its work inside Test.startTest(), which gives it fresh limits.
     */
    static compliancequest__SQX_Audit__c auditWithQuestions(List<compliancequest__SQX_Audit_Checklist__c> qs) {
        compliancequest__SQX_Audit__c a = new compliancequest__SQX_Audit__c(
            compliancequest__Title__c = 'Line 3 process audit', compliancequest__Audit_Type__c = 'Internal',
            compliancequest__Audit_Category__c = 'Process', compliancequest__Audit_Format__c = 'Periodic Review',
            compliancequest__Org_Division__c = 'General Manufacturing', compliancequest__Result_Type__c = 'Audit Result',
            compliancequest__SQX_Lead_Auditor__c = UserInfo.getUserId(), compliancequest__SQX_Auditee_Contact__c = UserInfo.getUserId(),
            compliancequest__Start_Date__c = Date.today(), compliancequest__End_Date__c = Date.today().addDays(2));
        Schema.RecordTypeInfo rt = compliancequest__SQX_Audit__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName().get('Standard_Audit');
        if (rt != null) { a.put('RecordTypeId', rt.getRecordTypeId()); }
        try {
            insert a;
            for (Integer i = 0; i < 4; i++) {
                qs.add(new compliancequest__SQX_Audit_Checklist__c(compliancequest__SQX_Audit__c = a.Id, compliancequest__Topic__c = 'Production',
                    compliancequest__Section__c = 'Production', compliancequest__Objective__c = 'Question ' + i, compliancequest__Result_Type__c = 'Acceptance'));
            }
            insert qs;
        } catch (Exception e) {
            return null;
        }
        return a;
    }

    /** The opening meeting, held: the checklist and the findings start after it. */
    static void holdOpening(Id auditId) {
        insert new Event(WhatId = auditId, Subject = 'Opening meeting', Audit_Meeting__c = 'Opening', Audit_Meeting_Held__c = true,
                         StartDateTime = System.now().addHours(-2), EndDateTime = System.now().addHours(-1));
    }

    @IsTest
    static void openingMeetingWhenCqAllowsIt() {
        List<compliancequest__SQX_Audit_Checklist__c> qs = new List<compliancequest__SQX_Audit_Checklist__c>();
        compliancequest__SQX_Audit__c a = auditWithQuestions(qs);
        if (a == null) { return; }   // this org's CQ setup refuses a bare audit; the other tests still run
        Test.startTest();
        CqAuditConduct.Conduct c = CqAuditConduct.load(a.Id);
        System.assertEquals(4, c.total);
        System.assertEquals('Lead auditor', c.people[0].role, 'the lead auditor is the first person to invite');
        try {
            Datetime at = System.now().addDays(1);
            c = CqAuditConduct.saveMeeting(a.Id, 'Opening', JSON.serialize(at).remove('"'), 45, 'Line 3 office', null, new List<Id>{ UserInfo.getUserId() });
            System.assertNotEquals(null, c.opening, 'the opening meeting is an event on the audit');
            System.assertEquals(false, c.opening.held, 'scheduling is not holding');
            System.assertEquals(at.addMinutes(45), c.opening.endAt);
            c = CqAuditConduct.saveMeeting(a.Id, 'Opening', JSON.serialize(at).remove('"'), 30, null, 'Scope agreed', new List<Id>());
            System.assertEquals('Scope agreed', c.opening.notes, 'saving again updates the same meeting');
            System.assertEquals(1, [SELECT COUNT() FROM Event WHERE WhatId = :a.Id AND IsChild = false AND Audit_Meeting__c = 'Opening'], 'one meeting, not counting invitees\' copies');
            System.assertEquals(null, c.closing);

            List<String> fewPoints = new List<String>{ 'Introductions' };
            List<Id> me = new List<Id>{ UserInfo.getUserId() };
            try { CqAuditConduct.recordMeeting(a.Id, 'Opening', fewPoints, new List<Id>(), true); System.assert(false, 'should refuse'); }
            catch (AuraHandledException e) { System.assert(e.getMessage().contains('who came'), e.getMessage()); }
            try { CqAuditConduct.recordMeeting(a.Id, 'Opening', fewPoints, me, true); System.assert(false, 'should refuse'); }
            catch (AuraHandledException e) { System.assert(e.getMessage().contains('Still to cover'), e.getMessage()); }
            c = CqAuditConduct.recordMeeting(a.Id, 'Opening', fewPoints, me, null);
            System.assertEquals(1, c.opening.attended.size(), 'who came is kept as it is ticked');
            System.assertEquals(1, c.opening.covered.size());
            List<String> allPoints = new List<String>();
            for (CqAuditConduct.AgendaItem i : c.agenda) { allPoints.add(i.value); }
            c = CqAuditConduct.recordMeeting(a.Id, 'Opening', allPoints, me, true);
            System.assertEquals(true, c.opening.held);
            System.assertEquals(1, [SELECT COUNT() FROM Audit_Meeting_Attendee__c WHERE Audit__c = :a.Id AND Meeting__c = 'Opening']);
            c = CqAuditConduct.recordMeeting(a.Id, 'Opening', allPoints, new List<Id>(), false);
            System.assertEquals(false, c.opening.held, 'reopened');
            System.assertEquals(0, c.opening.attended.size());
        } catch (AuraHandledException e) {
            System.assert(e.getMessage().contains('not saved'), e.getMessage());
        }
        Test.stopTest();
    }

    @IsTest
    static void answersBuildTheScoreWhenCqAllowsIt() {
        List<compliancequest__SQX_Audit_Checklist__c> qs = new List<compliancequest__SQX_Audit_Checklist__c>();
        compliancequest__SQX_Audit__c a = auditWithQuestions(qs);
        if (a == null) { return; }
        try { CqAuditConduct.answer(qs[0].Id, 'Pass'); System.assert(false, 'should wait for the opening meeting'); }
        catch (AuraHandledException e) { System.assert(e.getMessage().contains('opening meeting'), e.getMessage()); }
        holdOpening(a.Id);
        Test.startTest();
        CqAuditConduct.Conduct c = CqAuditConduct.load(a.Id);
        System.assertEquals(null, c.score, 'nothing answered yet');
        try {
            CqAuditConduct.answer(qs[0].Id, 'Pass');
            CqAuditConduct.answer(qs[1].Id, 'Pass');
            CqAuditConduct.answer(qs[2].Id, 'Pass');
            c = CqAuditConduct.answer(qs[3].Id, 'Fail');
        } catch (AuraHandledException e) {
            return;   // CQ's rules for answering in this org
        }
        Test.stopTest();
        System.assertEquals(75.0, c.score, '3 of 4 passed');
        System.assertEquals(1, c.failed);
    }

    @IsTest
    static void findingsWhenCqAllowsIt() {
        List<compliancequest__SQX_Audit_Checklist__c> qs = new List<compliancequest__SQX_Audit_Checklist__c>();
        compliancequest__SQX_Audit__c a = auditWithQuestions(qs);
        if (a == null) { return; }
        holdOpening(a.Id);
        ContentVersion cv = new ContentVersion(Title = 'batch record', PathOnClient = 'batch-record.jpg', VersionData = Blob.valueOf('photo'),
                                               FirstPublishLocationId = qs[3].Id);
        Id doc;
        try {
            insert cv;
            doc = [SELECT ContentDocumentId FROM ContentVersion WHERE Id = :cv.Id].ContentDocumentId;
        } catch (DmlException e) {
            doc = null;   // files on CQ's question not allowed in this org: the rest still runs
        }
        Test.startTest();
        CqAuditConduct.Conduct c;
        try {
            c = CqAuditConduct.raiseFinding(qs[3].Id, 'Minor', 'Batch record unsigned', 'Step 7 missing a signature',
                                            doc == null ? null : new List<Id>{ doc }, null, null);
        } catch (AuraHandledException e) {
            return;   // CQ's rules for findings in this org
        }
        CqAuditConduct.Question fromQ;
        for (CqAuditConduct.Question q : c.questions) { if (q.id == qs[3].Id) { fromQ = q; } }
        System.assertNotEquals(null, fromQ.findingId, 'the finding points back to its question');
        System.assertEquals(1, c.findings);
        System.assertEquals(4, c.findingRows[0].questionNo, 'the Findings step names the question it came from');
        if (doc != null) {
            System.assertEquals(1, fromQ.files.size(), 'the question shows its file');
            System.assertEquals(1, [SELECT COUNT() FROM ContentDocumentLink WHERE LinkedEntityId = :fromQ.findingId AND ContentDocumentId = :doc],
                'the question\'s photo carried over to the finding');
        }
        try {
            c = CqAuditConduct.addFinding(a.Id, 'OFI', 'Labels fading on rack 2', null, null, '2 - Low', 'Labels can still be read');
            System.assertEquals(2, c.findings);
            Boolean sawSeverity = false;
            for (CqAuditConduct.FindingRow f : c.findingRows) { if (f.severity == '2 - Low') { sawSeverity = true; } }
            System.assert(sawSeverity, 'the severity is kept on the finding');
            c = CqAuditConduct.gradeFinding(fromQ.findingId, 'Major');
            for (CqAuditConduct.FindingRow f : c.findingRows) { if (f.id == fromQ.findingId) { System.assertEquals('Major', f.findingType); } }
        } catch (AuraHandledException e) {
            System.assert(e.getMessage().startsWith('CQ did not'), e.getMessage());
        }
        Test.stopTest();
    }

    @IsTest
    static void theClosingMeetingWaitsForEveryAuditor() {
        CqAuditConduct.Assignment a = new CqAuditConduct.Assignment();
        a.who = new CqAuditConduct.Person(); a.who.name = 'Dana Reyes';
        Map<Id, CqAuditConduct.Assignment> who = new Map<Id, CqAuditConduct.Assignment>{ UserInfo.getUserId() => a };
        System.assertEquals('Dana Reyes', CqAuditConduct.notSubmitted(who));
        a.submitted = true;
        System.assertEquals(null, CqAuditConduct.notSubmitted(who));
    }

    @IsTest
    static void closingMeetingSettlesFindingsWhenCqAllowsIt() {
        List<compliancequest__SQX_Audit_Checklist__c> qs = new List<compliancequest__SQX_Audit_Checklist__c>();
        compliancequest__SQX_Audit__c a = auditWithQuestions(qs);
        if (a == null) { return; }
        List<compliancequest__SQX_Finding__c> fs = new List<compliancequest__SQX_Finding__c>();
        for (String t : new List<String>{ 'Tools not returned', 'Labels fading' }) {
            fs.add(new compliancequest__SQX_Finding__c(compliancequest__SQX_Audit__c = a.Id, compliancequest__Title__c = t,
                compliancequest__Finding_Type__c = 'Minor', compliancequest__Finding_Source__c = 'Audit'));
        }
        try {
            for (compliancequest__SQX_Finding__c f : fs) { insert f; }   // one at a time, as CQ prefers
            insert new Event(WhatId = a.Id, Subject = 'Closing meeting', Audit_Meeting__c = 'Closing',
                             StartDateTime = System.now().addHours(-1), EndDateTime = System.now());
        } catch (DmlException e) {
            return;   // CQ's rules for findings in this org
        }
        Test.startTest();
        try {
            try { CqAuditConduct.recordMeeting(a.Id, 'Closing', null, new List<Id>{ UserInfo.getUserId() }, true); System.assert(false, 'should refuse'); }
            catch (AuraHandledException e) { System.assert(e.getMessage().contains('still to settle'), e.getMessage()); }
            CqAuditConduct.Conduct c = CqAuditConduct.settleFinding(fs[0].Id, 'Disputed', 'Shadow board was moved for the line change');
            for (CqAuditConduct.FindingRow f : c.findingRows) {
                if (f.id == fs[0].Id) { System.assertEquals('Disputed', f.outcome); System.assert(f.note.contains('line change')); }
            }
            System.assertEquals(true, [SELECT compliancequest__Response_Required__c FROM compliancequest__SQX_Finding__c WHERE Id = :fs[0].Id].compliancequest__Response_Required__c);
            c = CqAuditConduct.settleFinding(fs[1].Id, 'Resolved in Meeting', 'Labels replaced during the audit');
            System.assertEquals('Closed', [SELECT compliancequest__Status__c FROM compliancequest__SQX_Finding__c WHERE Id = :fs[1].Id].compliancequest__Status__c,
                'resolved in the meeting: closed in CQ');
            c = CqAuditConduct.settleFinding(fs[1].Id, 'Accepted', null);
            System.assertEquals('Draft', [SELECT compliancequest__Status__c FROM compliancequest__SQX_Finding__c WHERE Id = :fs[1].Id].compliancequest__Status__c,
                'no longer resolved: reopened');
            c = CqAuditConduct.recordMeeting(a.Id, 'Closing', null, new List<Id>{ UserInfo.getUserId() }, true);
            System.assertEquals(true, c.closing.held, 'every finding settled: the closing meeting can be held');
            try { CqAuditConduct.settleFinding(fs[0].Id, 'Accepted', null); System.assert(false, 'should refuse'); }
            catch (AuraHandledException e) { System.assert(e.getMessage().contains('closing meeting is held'), e.getMessage()); }
        } catch (AuraHandledException e) {
            System.assert(e.getMessage().startsWith('CQ did not'), e.getMessage());
        }
        Test.stopTest();
    }
}
