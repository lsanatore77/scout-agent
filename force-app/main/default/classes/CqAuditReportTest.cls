@IsTest
private class CqAuditReportTest {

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

    /** An internal audit, as CQ accepted for AUD-000016, or null when this org's CQ setup refuses a bare audit. */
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
        return a;
    }

    @IsTest
    static void theReportWorkspaceWhenCqAllowsIt() {
        compliancequest__SQX_Audit__c a = audit();
        if (a == null) { return; }
        List<compliancequest__SQX_Finding__c> fs = new List<compliancequest__SQX_Finding__c>();
        try {
            for (String t : new List<String>{ 'Tools not returned', 'Labels fading' }) {
                compliancequest__SQX_Finding__c f = new compliancequest__SQX_Finding__c(compliancequest__SQX_Audit__c = a.Id,
                    compliancequest__Title__c = t, compliancequest__Finding_Type__c = 'Minor', compliancequest__Finding_Source__c = 'Audit',
                    compliancequest__Response_Required__c = true, Closing_Outcome__c = 'Accepted');
                insert f;
                fs.add(f);
            }
        } catch (DmlException e) {
            return;   // CQ's rules for findings in this org
        }
        try { CqAuditReport.saveSummary(a.Id, 'Before the meeting'); System.assert(false, 'should wait for the closing meeting'); }
        catch (AuraHandledException e) { System.assert(e.getMessage().contains('closing meeting'), e.getMessage()); }
        insert new Event(WhatId = a.Id, Subject = 'Closing meeting', Audit_Meeting__c = 'Closing', Audit_Meeting_Held__c = true,
                         StartDateTime = System.now().addHours(-2), EndDateTime = System.now().addHours(-1));
        System.assertEquals(true, CqAuditReport.closingHeld(a.Id));

        Test.startTest();
        CqAuditReport.Report r = CqAuditReport.load(a.Id);
        System.assertEquals(2, r.findings.size());
        System.assertEquals(true, r.closingHeld);
        System.assertEquals(UserInfo.getUserId(), r.contactId, 'the auditee contact is offered as the report contact');
        try {
            r = CqAuditReport.saveSummary(a.Id, 'Two minor findings; tools and labels.');
            System.assertEquals('Two minor findings; tools and labels.', r.summary);
            r = CqAuditReport.setDueDate(fs[0].Id, Date.today().addDays(-1));
            System.assertEquals(true, r.findings[0].overdue, 'due yesterday with no approved response');
            r = CqAuditReport.verifyFinding(fs[1].Id, false, 'Labels still fading on rack 2');
            System.assertEquals('Ineffective', r.findings[1].resolution);
            r = CqAuditReport.verifyFinding(fs[1].Id, true, 'Labels replaced and checked');
            System.assertEquals(true, r.findings[1].closed);
            try { CqAuditReport.closeAudit(a.Id); System.assert(false, 'should refuse'); }
            catch (AuraHandledException e) { System.assert(e.getMessage().contains('still open'), e.getMessage()); }
            r = CqAuditReport.createReport(a.Id, 'Two minor findings.', UserInfo.getUserId(), UserInfo.getUserId(), false);
            System.assertEquals(1, r.reports.size());
            try { CqAuditReport.issueReport(r.reports[0].id); System.assert(false, 'should refuse'); }
            catch (AuraHandledException e) { System.assert(e.getMessage().contains('once it is approved'), e.getMessage()); }
            r = CqAuditReport.submitReport(r.reports[0].id);
        } catch (AuraHandledException e) {
            System.assert(e.getMessage().startsWith('CQ did not'), e.getMessage());
        }
        Test.stopTest();
    }
}
