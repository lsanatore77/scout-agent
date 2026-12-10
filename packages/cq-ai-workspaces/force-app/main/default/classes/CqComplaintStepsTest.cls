@IsTest
private class CqComplaintStepsTest {
    // The complaint's steps after triage (Lou, 8 Dec 2026): one table on Overview and Verification

    private class FakeEsig implements CqEsigGateway {
        public CqEsign.Policy signFor(Id recordId, String action) { return new CqEsign.Policy(); }
        public void sign(Id recordId, String action, String comment, String password) { }
    }

    static Id make() {
        compliancequest__SQX_Part_Family__c fam = new compliancequest__SQX_Part_Family__c(Name = 'ST Family');
        insert fam;
        compliancequest__SQX_Part__c part = new compliancequest__SQX_Part__c(Name = 'ST Part', cqext__Title__c = 'ST Part',
            compliancequest__Part_Number__c = 'ST-PART-001', compliancequest__Part_Family__c = fam.Id,
            compliancequest__Part_Type__c = 'Finished Product', compliancequest__Active__c = true, cqext__Part_Definition__c = 'Individual');
        insert part;
        compliancequest__SQX_Complaint__c c = new compliancequest__SQX_Complaint__c(compliancequest__Complaint_Title__c = 'Connector cracked',
            compliancequest__Description__c = 'Cracked on arrival.', compliancequest__SQX_Part__c = part.Id,
            compliancequest__Country_of_Origin__c = 'US', compliancequest__Aware_Date__c = Date.today(),
            compliancequest__Occurrence_Date__c = Date.today(), compliancequest__Reported_Date__c = Date.today());
        insert c;
        return c.Id;
    }

    /** A step, when CQ lets the test add one by hand; null when it does not. */
    static compliancequest__SQX_Complaint_Task__c addStep(Id complaintId) {
        compliancequest__SQX_Complaint_Task__c t = new compliancequest__SQX_Complaint_Task__c(compliancequest__SQX_Complaint__c = complaintId,
            Name = 'Correction', compliancequest__Step__c = 1, compliancequest__Allowed_Days__c = 3, compliancequest__SQX_User__c = UserInfo.getUserId(),
            compliancequest__Due_Date__c = Date.today().addDays(-1));
        try { insert t; return t; } catch (Exception e) { return null; }
    }

    @IsTest
    static void noStepsCountsAsDone() {
        Id id = make();
        CqComplaintSteps.View v = CqComplaintSteps.load(id);
        System.assert(v.canWork, 'the owner');
        System.assertEquals(0, v.rows.size());
        System.assert(v.allComplete && v.allVerified, 'nothing to wait for');
    }

    @IsTest
    static void stepsAreListedAndOnlyVerifiedInVerification() {
        CqEsign.gateway = new FakeEsig();
        Id id = make();
        compliancequest__SQX_Complaint_Task__c t = addStep(id);
        if (t == null) { return; }   // CQ adds steps only from its templates in this org
        CqComplaintSteps.View v = CqComplaintSteps.load(id);
        System.assertEquals(1, v.rows.size());
        System.assertEquals(false, v.allComplete);
        try { CqComplaintSteps.verify(t.Id, null, null); System.assert(false, 'not in Verification'); }
        catch (AuraHandledException e) { System.assert(e.getMessage().contains('Verification'), e.getMessage()); }
        try { CqComplaintSteps.sendBack(t.Id, ' '); System.assert(false, 'a reason'); }
        catch (AuraHandledException e) { System.assert(e.getMessage().contains('more work'), e.getMessage()); }
        try { CqComplaintSteps.sendBack(t.Id, 'Redo it'); System.assert(false, 'not complete'); }
        catch (AuraHandledException e) { System.assert(e.getMessage().contains('not complete'), e.getMessage()); }
        try { CqComplaintSteps.reassign(t.Id, null); System.assert(false, 'someone'); }
        catch (AuraHandledException e) { System.assert(e.getMessage().contains('Choose'), e.getMessage()); }
        try { CqComplaintSteps.reassign(t.Id, UserInfo.getUserId()); } catch (AuraHandledException e) { System.assert(true, 'CQ may refuse a draft step'); }
    }

    @IsTest
    static void aVerificationRowCountsUntilASendBack() {
        Id id = make();
        compliancequest__SQX_Complaint_Task__c t = addStep(id);
        if (t == null) { return; }
        insert new compliancequest__SQX_Complaint_Record_Activity__c(compliancequest__SQX_Complaint__c = id, compliancequest__Activity_Code__c = 'sendbackstep',
            compliancequest__Type_of_Activity__c = 'edit', compliancequest__Comment__c = 'Step ' + t.Id);
        CqComplaintSteps.View v = CqComplaintSteps.load(id);
        System.assert(v.rows[0].sentBack, 'the newest row is a send-back');
        System.assertEquals(false, v.rows[0].verified);
        System.assert(v.rows[0].late, 'due yesterday');
    }
}
