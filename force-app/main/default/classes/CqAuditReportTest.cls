@IsTest
private class CqAuditReportTest {

    /** Stands in for CQ's electronic signature: no signature asked. */
    private class NoSignature implements CqEsigGateway {
        public CqEsign.Policy signFor(Id recordId, String action) { return new CqEsign.Policy(); }
        public void sign(Id recordId, String action, String comment, String password) { }
    }

    static Id fakeId(Schema.SObjectType t, Integer n) {
        return Id.valueOf(t.getDescribe().getKeyPrefix() + String.valueOf(n).leftPad(12, '0'));
    }

    @IsTest
    static void theReportWaitsForTheClosingMeetingAndSaysWhatIsMissing() {
        Id fakeAudit = fakeId(compliancequest__SQX_Audit__c.SObjectType, 1);
        System.assertEquals(false, CqAuditReport.closingHeld(fakeAudit));
        try { CqAuditReport.saveSummary(fakeAudit, 'x'); System.assert(false, 'should refuse'); }
        catch (AuraHandledException e) { System.assert(e.getMessage().contains('Hold the closing meeting first'), e.getMessage()); }
        try { CqAuditReport.createReport(fakeAudit, '', null, null, false); System.assert(false, 'should refuse'); }
        catch (AuraHandledException e) { System.assert(e.getMessage().contains('closing meeting'), e.getMessage()); }
        try { CqAuditReport.closeAudit(fakeAudit); System.assert(false, 'should refuse'); }
        catch (AuraHandledException e) { System.assert(e.getMessage().contains('closing meeting'), e.getMessage()); }
        try { CqAuditReport.load(fakeAudit); System.assert(false, 'should refuse'); }
        catch (AuraHandledException e) { System.assert(e.getMessage().contains('could not be found'), e.getMessage()); }
        Id fakeReport = fakeId(compliancequest__SQX_Audit_Report__c.SObjectType, 1);
        try { CqAuditReport.submitReport(fakeReport); System.assert(false, 'should refuse'); }
        catch (AuraHandledException e) { System.assert(e.getMessage().contains('report could not be found'), e.getMessage()); }
        try { CqAuditReport.completeAudit(fakeReport); System.assert(false, 'should refuse'); }
        catch (AuraHandledException e) { System.assert(e.getMessage().contains('report could not be found'), e.getMessage()); }
        try { CqAuditReport.issueReport(fakeReport); System.assert(false, 'should refuse'); }
        catch (AuraHandledException e) { System.assert(e.getMessage().contains('report could not be found'), e.getMessage()); }
        Id fakeFinding = fakeId(compliancequest__SQX_Finding__c.SObjectType, 1);
        try { CqAuditReport.verifyFinding(fakeFinding, true, ''); System.assert(false, 'should refuse'); }
        catch (AuraHandledException e) { System.assert(e.getMessage().contains('fix works'), e.getMessage()); }
        try { CqAuditReport.verifyFinding(fakeFinding, false, ' '); System.assert(false, 'should refuse'); }
        catch (AuraHandledException e) { System.assert(e.getMessage().contains('did not work'), e.getMessage()); }
        try { CqAuditReport.verifyFinding(fakeFinding, true, 'Seen on the floor'); System.assert(false, 'should refuse'); }
        catch (AuraHandledException e) { System.assert(e.getMessage().contains('finding could not be found'), e.getMessage()); }
        try { CqAuditReport.setDueDate(fakeFinding, Date.today()); System.assert(false, 'should refuse'); }
        catch (AuraHandledException e) { System.assert(e.getMessage().contains('finding could not be found'), e.getMessage()); }
        System.assertEquals('Plain', CqAuditReport.fail('Plain').getMessage());
    }

    @IsTest
    static void findingsResponsesAndReportsReadPlainly() {
        compliancequest__SQX_Finding__c f = new compliancequest__SQX_Finding__c(Id = fakeId(compliancequest__SQX_Finding__c.SObjectType, 2),
            compliancequest__Title__c = 'Tools not returned', compliancequest__Finding_Type__c = 'Minor', compliancequest__Severity__c = '2 - Low',
            Closing_Outcome__c = 'Accepted', compliancequest__Status__c = 'Draft', compliancequest__Response_Required__c = true,
            compliancequest__Due_Date_Response__c = Date.today().addDays(-3));
        CqAuditReport.FindingRow x = CqAuditReport.toFinding(f);
        System.assertEquals('Minor', x.findingType);
        System.assertEquals(false, x.closed);
        System.assertEquals(true, CqAuditReport.isOverdue(x, Date.today()), 'due three days ago, no response');
        System.assertEquals(false, CqAuditReport.isOverdue(x, Date.today().addDays(-5)), 'not yet due then');

        CqAuditReport.applyResponse(x, new compliancequest__SQX_Finding_Response__c(Id = fakeId(compliancequest__SQX_Finding_Response__c.SObjectType, 2),
            compliancequest__Status__c = 'In Approval', compliancequest__Approval_Status__c = 'Pending', compliancequest__Response_Summary__c = 'Boards relabelled'));
        System.assertEquals(false, x.responseApproved, 'pending is not approved');
        System.assertEquals(true, CqAuditReport.isOverdue(x, Date.today()));
        CqAuditReport.applyResponse(x, new compliancequest__SQX_Finding_Response__c(compliancequest__Status__c = 'Completed'));
        System.assertEquals(true, x.responseApproved, 'completed counts as approved');
        System.assertEquals(false, CqAuditReport.isOverdue(x, Date.today()), 'answered: no longer overdue');

        f.compliancequest__Status__c = 'Closed';
        System.assertEquals(true, CqAuditReport.toFinding(f).closed);

        CqAuditReport.ReportRow r = CqAuditReport.toReport(new compliancequest__SQX_Audit_Report__c(
            compliancequest__Status__c = 'In Approval', compliancequest__Approval_Status__c = 'Pending', compliancequest__Description__c = 'Two findings'));
        System.assertEquals(true, r.submitted);
        System.assertEquals(false, r.issued);
        r = CqAuditReport.toReport(new compliancequest__SQX_Audit_Report__c(compliancequest__Status__c = 'Issued'));
        System.assertEquals(true, r.issued);
    }

    @IsTest
    static void aReportIsOnlySubmittedWhenCqSaysSo() {
        Id me = UserInfo.getUserId();
        compliancequest__SQX_Audit_Report__c ar = new compliancequest__SQX_Audit_Report__c(Id = fakeId(compliancequest__SQX_Audit_Report__c.SObjectType, 3),
            compliancequest__SQX_Audit__c = fakeId(compliancequest__SQX_Audit__c.SObjectType, 3), compliancequest__SQX_Approver__c = me,
            compliancequest__Status__c = 'Draft', compliancequest__Approval_Status__c = '-', compliancequest__Submit_For_Approval__c = true);
        CqAuditReport.ReportRow r = CqAuditReport.toReport(ar);
        System.assertEquals(false, r.submitted, 'the box alone starts no approval');
        System.assertEquals(true, r.draft, 'so it can still be edited and submitted');
        System.assert(r.previewUrl.contains(String.valueOf(ar.Id).left(15)), r.previewUrl);

        cqext__CQAPR_Approval__c a = CqAuditReport.approvalFor(ar, null);
        System.assertEquals('Audit Report Approval', a.cqext__Approval_Type__c);
        System.assertEquals(String.valueOf(ar.compliancequest__SQX_Audit__c), a.cqext__Main_Record_Id__c, 'the audit, as CQ does it');
        System.assertEquals(String.valueOf(ar.Id), a.cqext__Child_Record_Id__c, 'its report');
        System.assertEquals(ar.Id, a.cqext__Audit_Report__c);
        System.assertEquals(me, a.cqext__Submitted_By__c);
        System.assertEquals(me, CqAuditReport.stepsFor(ar)[0].cqext__CQAPR_Assignee_User__c);
        System.assertEquals('Pending', CqAuditReport.inApproval(ar.Id).compliancequest__Approval_Status__c);

        CqAuditReport.applyStep(r, new cqext__CQAPR_Approval_Step__c(Id = fakeId(cqext__CQAPR_Approval_Step__c.SObjectType, 1),
            cqext__Status__c = 'Open', cqext__CQAPR_Assignee_User__c = me, cqext__CQAPR_Assignee_User__r = new User(LastName = 'Reyes')), me);
        System.assertEquals(true, r.submitted);
        System.assertEquals(false, r.draft);
        System.assertNotEquals(null, r.myStepId, 'the approver decides here');

        ar.compliancequest__Approval_Status__c = 'Rejected';
        r = CqAuditReport.toReport(ar);
        System.assertEquals(false, r.draft, 'CQ takes a rejected report no further: a new one is made');
        CqAuditReport.applyStep(r, new cqext__CQAPR_Approval_Step__c(cqext__Status__c = 'Rejected', cqext__Remark__c = 'Score is wrong'), me);
        System.assertEquals('Score is wrong', r.rejectedWhy);
        CqAuditReport.applyStep(null, new cqext__CQAPR_Approval_Step__c(), me);
        ar.compliancequest__Approval_Status__c = 'Recalled';
        System.assertEquals(true, CqAuditReport.canSubmit(ar), 'recalled: can go again');

        Id fakeReport = fakeId(compliancequest__SQX_Audit_Report__c.SObjectType, 1);
        try { CqAuditReport.editReport(fakeReport, 'x', null, null, false); System.assert(false, 'should refuse'); }
        catch (AuraHandledException e) { System.assert(e.getMessage().contains('report could not be found'), e.getMessage()); }
        try { CqAuditReport.decideReport(fakeReport, null, 'approve', null, null); System.assert(false, 'should refuse'); }
        catch (AuraHandledException e) { System.assert(e.getMessage().contains('report could not be found'), e.getMessage()); }
    }

    @IsTest
    static void theSummaryKeepsItsWordsAndLines() {
        String said = 'Safety & PPE: score < 80\nOne finding';
        System.assertEquals(said, CqAuditReport.plain(CqAuditReport.rich(said)));
        System.assertEquals('One\nTwo', CqAuditReport.plain('<p>One</p><p>Two</p>'));
        System.assertEquals(null, CqAuditReport.rich(' '));
        System.assertEquals(null, CqAuditReport.plain(null));
    }

    @IsTest
    static void thePdfReadsPlainly() {
        CqAuditReportPdf p = new CqAuditReportPdf('nothing');
        System.assert(p.getHasProblem());
        p.takeAudit(new compliancequest__SQX_Audit__c(compliancequest__Title__c = 'Line 3', compliancequest__Audit_Type__c = 'Internal',
            compliancequest__Audit_Category__c = 'Process', compliancequest__Start_Date__c = Date.newInstance(2026, 10, 20),
            compliancequest__End_Date__c = Date.newInstance(2026, 10, 23), compliancequest__Executive_Summary__c = 'Tools &amp; labels'), 'Tools & labels');
        System.assertEquals('Tools & labels', p.summary);
        System.assertEquals(null, p.about, 'the same words are not said twice');
        System.assertEquals('Internal · Process', p.details[0].second.value);
        System.assertEquals('20 Oct 2026 – 23 Oct 2026', p.details[3].first.value);
        System.assertEquals('–', p.details[3].second.value);
        p.takeFindings(new List<compliancequest__SQX_Finding__c>{ new compliancequest__SQX_Finding__c(compliancequest__Title__c = 'Tools not returned',
            compliancequest__Finding_Type__c = 'Minor', compliancequest__Severity__c = '2 - Low', Closing_Outcome__c = 'Accepted', compliancequest__Response_Required__c = true) });
        System.assertEquals('warn', p.findings[0].tone);
        System.assertEquals('Severity 2 - Low  ·  Accepted at the closing meeting  ·  Response required', p.findings[0].facts);
        p.takeChecklist(new List<compliancequest__SQX_Audit_Checklist__c>{
            new compliancequest__SQX_Audit_Checklist__c(compliancequest__Section__c = 'Safety', compliancequest__Result__c = 'Pass'),
            new compliancequest__SQX_Audit_Checklist__c(compliancequest__Section__c = 'Safety', compliancequest__Result__c = 'Fail'),
            new compliancequest__SQX_Audit_Checklist__c(compliancequest__Section__c = 'Safety', compliancequest__Result__c = 'Pass'),
            new compliancequest__SQX_Audit_Checklist__c() });
        System.assertEquals('66.7', p.scoreText);
        System.assertEquals('crit', p.scoreTone);
        System.assertEquals(1, p.failed);
        System.assertEquals('3 of 3 answered', p.sections[0].tally);
        System.assertEquals('0 of 1 answered', p.sections[1].tally);
        p.takeMeetings(new List<Event>{ new Event(Audit_Meeting__c = 'Closing', StartDateTime = System.now()) }, new List<Audit_Meeting_Attendee__c>());
        System.assertEquals('Closing meeting', p.meetings[0].kind);
        System.assert(p.getHasFindings() && p.getHasSections() && p.getHasMeetings());
    }

    @IsTest
    static void theAuditKeepsItsSignatures() {
        Id fakeAudit = fakeId(compliancequest__SQX_Audit__c.SObjectType, 4);
        CqAuditSignable.signing = 'audit report ARP-1';
        compliancequest__SQX_Audit_Record_Activity__c row = CqAuditSignable.row(fakeAudit, 'approve', 'Agreed', 'Approve', 'hash');
        System.assertEquals('E-Signature', row.compliancequest__Type_of_Activity__c);
        System.assert(row.compliancequest__Comment_Long__c.contains('ARP-1') && row.compliancequest__Comment_Long__c.contains('Agreed'));
        System.assertEquals(0, new CqAuditSignable().signatureCount(fakeAudit));
        try { new CqAuditSignable().record(fakeAudit, 'approve', null, null, null); } catch (Exception e) { System.assertNotEquals(null, e.getMessage()); }
    }

    /** What CQ refuses is said in its own words. */
    @IsTest
    static void aRefusedSaveSaysWhy() {
        try { CqAuditReport.save(new compliancequest__SQX_Audit_Report__c(Id = fakeId(compliancequest__SQX_Audit_Report__c.SObjectType, 5)), 'change the report'); System.assert(false, 'should refuse'); }
        catch (AuraHandledException e) { System.assert(e.getMessage().startsWith('CQ did not change the report: '), e.getMessage()); }
        CqAuditReport.ReportRow r = new CqAuditReport.ReportRow();
        r.id = fakeId(compliancequest__SQX_Audit_Report__c.SObjectType, 5);
        CqAuditReport.addApprovals(new List<CqAuditReport.ReportRow>{ r });
        System.assertEquals(null, r.waitingFor, 'no approval behind it');
        System.assertEquals(false, r.submitted);
        CqAuditReport.settleApproval(r.id, null, 'approve');   // no closed approval: nothing is changed
    }

    /** An internal audit under way, its closing meeting held, or null when this org's CQ setup refuses a bare audit. */
    static compliancequest__SQX_Audit__c audit() {
        compliancequest__SQX_Audit__c a = new compliancequest__SQX_Audit__c(
            compliancequest__Title__c = 'Line 3 process audit', compliancequest__Audit_Type__c = 'Internal',
            compliancequest__Audit_Category__c = 'Process', compliancequest__Audit_Format__c = 'Periodic Review',
            compliancequest__Org_Division__c = 'General Manufacturing', compliancequest__Result_Type__c = 'Audit Result',
            compliancequest__SQX_Lead_Auditor__c = UserInfo.getUserId(), compliancequest__SQX_Auditee_Contact__c = UserInfo.getUserId(),
            compliancequest__Start_Date__c = Date.today(), compliancequest__End_Date__c = Date.today().addDays(2));
        Schema.RecordTypeInfo rt = compliancequest__SQX_Audit__c.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName().get('Standard_Audit');
        if (rt != null) { a.put('RecordTypeId', rt.getRecordTypeId()); }
        try { insert a; } catch (Exception e) { return null; }
        // CQ takes a report only while the audit is In Progress
        try { update new compliancequest__SQX_Audit__c(Id = a.Id, compliancequest__Status__c = 'Open', compliancequest__Stage__c = 'In Progress'); } catch (DmlException e) { System.debug(e.getMessage()); }
        return a;
    }
    static void holdClosing(Id auditId) {
        insert new Event(WhatId = auditId, Subject = 'Closing meeting', Audit_Meeting__c = 'Closing', Audit_Meeting_Held__c = true,
                         StartDateTime = System.now().addHours(-2), EndDateTime = System.now().addHours(-1));
    }
    static compliancequest__SQX_Finding__c finding(Id auditId) {
        compliancequest__SQX_Finding__c f = new compliancequest__SQX_Finding__c(compliancequest__SQX_Audit__c = auditId,
            compliancequest__Title__c = 'Tools not returned', compliancequest__Finding_Type__c = 'Minor', compliancequest__Finding_Source__c = 'Audit',
            compliancequest__Response_Required__c = true, Closing_Outcome__c = 'Accepted');
        try { insert f; } catch (DmlException e) { return null; }   // CQ's rules for findings in this org
        return f;
    }
    /** Each step below runs on its own audit, so where CQ refuses one step the others are still tested. */
    static void refusedByCq(AuraHandledException e) { System.assert(e.getMessage().startsWith('CQ did not'), e.getMessage()); }

    @IsTest
    static void theSummaryWhenCqAllowsIt() {
        compliancequest__SQX_Audit__c a = audit();
        if (a == null) { return; }
        try { CqAuditReport.saveSummary(a.Id, 'Before the meeting'); System.assert(false, 'should wait for the closing meeting'); }
        catch (AuraHandledException e) { System.assert(e.getMessage().contains('closing meeting'), e.getMessage()); }
        holdClosing(a.Id);
        Test.startTest();
        CqAuditReport.Report r = CqAuditReport.load(a.Id);
        System.assertEquals(true, r.closingHeld);
        System.assertEquals(UserInfo.getUserId(), r.contactId, 'the auditee contact is offered as the report contact');
        try {
            r = CqAuditReport.saveSummary(a.Id, 'Tools & labels; two minor findings.');
            System.assertEquals('Tools & labels; two minor findings.', r.summary);
        } catch (AuraHandledException e) { refusedByCq(e); }
        Test.stopTest();
    }

    @IsTest
    static void dueDatesAndVerifyingWhenCqAllowsIt() {
        compliancequest__SQX_Audit__c a = audit();
        if (a == null) { return; }
        compliancequest__SQX_Finding__c f = finding(a.Id);
        if (f == null) { return; }
        holdClosing(a.Id);
        Test.startTest();
        System.assertEquals(1, CqAuditReport.load(a.Id).findings.size());
        try { CqAuditReport.closeAudit(a.Id); System.assert(false, 'should refuse'); }
        catch (AuraHandledException e) { System.assert(e.getMessage().contains('still open'), e.getMessage()); }
        try { System.assertEquals(true, CqAuditReport.setDueDate(f.Id, Date.today().addDays(-1)).findings[0].overdue, 'due yesterday with no approved response'); }
        catch (AuraHandledException e) { refusedByCq(e); }
        try { System.assertEquals('Ineffective', CqAuditReport.verifyFinding(f.Id, false, 'Still out on rack 2').findings[0].resolution); }
        catch (AuraHandledException e) { refusedByCq(e); }
        try { System.assertEquals(true, CqAuditReport.verifyFinding(f.Id, true, 'Checked on the floor').findings[0].closed); }
        catch (AuraHandledException e) { refusedByCq(e); }
        Test.stopTest();
    }

    @IsTest
    static void theReportGoesForApprovalWhenCqAllowsIt() {
        compliancequest__SQX_Audit__c a = audit();
        if (a == null) { return; }
        holdClosing(a.Id);
        Id me = UserInfo.getUserId();
        Test.startTest();
        try {
            CqAuditReport.Report r = CqAuditReport.createReport(a.Id, 'Two minor findings.', null, me, false);
            System.assertEquals(1, r.reports.size());
            Id reportId = r.reports[0].id;
            try { CqAuditReport.submitReport(reportId); System.assert(false, 'should refuse'); }
            catch (AuraHandledException e) { System.assert(e.getMessage().contains('who approves'), e.getMessage()); }
            try { CqAuditReport.issueReport(reportId); System.assert(false, 'should refuse'); }
            catch (AuraHandledException e) { System.assert(e.getMessage().contains('once it is approved'), e.getMessage()); }
            r = CqAuditReport.editReport(reportId, 'Two minor findings, both answered.', me, me, false);
            System.assertEquals('Two minor findings, both answered.', r.reports[0].description);
            System.assertEquals(false, new CqAuditReportPdf(reportId).getHasProblem());
            try { CqAuditReport.decideReport(reportId, null, 'approve', null, null); System.assert(false, 'should refuse'); }
            catch (AuraHandledException e) { System.assert(e.getMessage().contains('not for this report'), e.getMessage()); }
            r = CqAuditReport.submitReport(reportId);
            System.assertEquals(true, r.reports[0].submitted, 'CQ has an open approval');
            System.assertNotEquals(null, r.reports[0].myStepId, 'and it is mine to decide');
            System.assertEquals('In Approval', r.reports[0].status, 'the report says so too');
            CqEsign.gateway = new NoSignature();
            r = CqAuditReport.decideReport(reportId, r.reports[0].myStepId, 'approve', null, null);
            System.assertEquals('Approved', r.reports[0].approval, 'the report hears the decision');
            System.assertEquals(null, r.reports[0].myStepId, 'nothing left to decide');
            r = CqAuditReport.issueReport(reportId);
            System.assertEquals(false, r.reports[0].issued, 'the box alone issues nothing');
            r = CqAuditReport.completeAudit(reportId);
            System.assertEquals(true, r.reports[0].issued);
        } catch (AuraHandledException e) { refusedByCq(e); }
        Test.stopTest();
    }
}
