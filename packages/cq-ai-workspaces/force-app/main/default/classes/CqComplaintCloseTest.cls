@IsTest
private class CqComplaintCloseTest {
    /** Stands in for CQ's electronic signature: none is asked. */
    private class FakeEsig implements CqEsigGateway {
        public CqEsign.Policy signFor(Id recordId, String action) { return new CqEsign.Policy(); }
        public void sign(Id recordId, String action, String comment, String password) { }
    }

    static Id make() {
        compliancequest__SQX_Part_Family__c fam = new compliancequest__SQX_Part_Family__c(Name = 'CC Family');
        insert fam;
        compliancequest__SQX_Part__c part = new compliancequest__SQX_Part__c(Name = 'CC Part', cqext__Title__c = 'CC Part',
            compliancequest__Part_Number__c = 'CC-PART-001', compliancequest__Part_Family__c = fam.Id,
            compliancequest__Part_Type__c = 'Finished Product', compliancequest__Active__c = true, cqext__Part_Definition__c = 'Individual');
        insert part;
        compliancequest__SQX_Complaint__c c = new compliancequest__SQX_Complaint__c(compliancequest__Complaint_Title__c = 'Balloon slow to deflate',
            compliancequest__Description__c = 'Slow deflation after each inflation.', compliancequest__SQX_Part__c = part.Id,
            compliancequest__Country_of_Origin__c = 'US', compliancequest__Aware_Date__c = Date.today(),
            compliancequest__Occurrence_Date__c = Date.today(), compliancequest__Reported_Date__c = Date.today(),
            compliancequest__Lot_Number__c = 'CC-LOT-1');
        insert c;
        return c.Id;
    }

    @IsTest
    static void whatWeFoundIsPlainWords() {
        CqComplaintWorkspace.View v = new CqComplaintWorkspace.View();
        System.assertEquals('Our investigation is complete.', CqComplaintClose.found(v));
        v.invConclusion = 'Confirmed';
        System.assertEquals('We confirmed the problem you reported.', CqComplaintClose.found(v), 'the conclusion as a sentence, not the code word');
        v.invConclusion = 'Not Confirmed'; v.invCauses = 2;
        System.assertEquals('We could not confirm the problem you reported. Our investigation identified 2 causes.', CqComplaintClose.found(v));
    }

    @IsTest
    static void theLetterIsDraftedAndCloseWaitsForTheSteps() {
        CqEsign.gateway = new FakeEsig();
        Id id = make();
        CqComplaintClose.State s = CqComplaintClose.getState(id);
        System.assertEquals('Draft', s.replyStatus);
        System.assert(s.body.startsWith('Dear'), 'the letter greets the customer');
        System.assert(s.body.contains('What we found.') && s.body.contains('What we are doing.'));
        System.assert(s.subject.contains('Balloon slow to deflate') && s.subject.contains('CC-LOT-1'));
        System.assertEquals(2, s.checks.size(), 'every step verified, and the customer reply');
        System.assertEquals(false, s.allDone, 'no reply yet');
        try { CqComplaintClose.closeComplaint(id, 'Summary', null, null, null); System.assert(false, 'refused'); }
        catch (AuraHandledException e) { System.assert(e.getMessage().contains('not done yet'), e.getMessage()); }
    }

    @IsTest
    static void aDraftIsKeptAndWrittenAgain() {
        CqEsign.gateway = new FakeEsig();
        Id id = make();
        CqComplaintClose.State s = CqComplaintClose.saveReply(id, 'Hello', 'My own words');
        System.assert(s.saved);
        System.assertEquals('My own words', s.body);
        s = CqComplaintClose.writeAgain(id);
        System.assertEquals(false, s.saved, 'the kept letter is gone');
        System.assert(s.body.startsWith('Dear'));
    }

    @IsTest
    static void noReplyNeedsAReasonAndCanBeReopened() {
        CqEsign.gateway = new FakeEsig();
        Id id = make();
        try { CqComplaintClose.noReply(id, ' '); System.assert(false, 'a reason is required'); } catch (AuraHandledException e) { System.assert(true); }
        CqComplaintClose.State s = CqComplaintClose.noReply(id, 'The customer asked not to be contacted.');
        System.assertEquals('No Reply', s.replyStatus);
        System.assertEquals(true, s.checks[1].done);
        try { CqComplaintClose.saveReply(id, 'x', 'y'); System.assert(false, 'settled'); } catch (AuraHandledException e) { System.assert(true); }
        s = CqComplaintClose.reopenReply(id);
        System.assertEquals('Draft', s.replyStatus);
        System.assertEquals(false, s.checks[1].done);
    }

    @IsTest
    static void aReplyNeedsAContactWithAnEmail() {
        CqEsign.gateway = new FakeEsig();
        Id id = make();
        try { CqComplaintClose.sendReply(id, 'Subject', 'Body'); System.assert(false, 'no contact'); }
        catch (AuraHandledException e) { System.assert(e.getMessage().contains('no contact'), e.getMessage()); }
        System.assertEquals('Draft', CqComplaintClose.getState(id).replyStatus, 'nothing was marked sent');
    }

    @IsTest
    static void aCloserIsChosenFromTheApproversNotTheOwner() {
        CqEsign.gateway = new FakeEsig();
        Id id = make();
        try { CqComplaintClose.sendToApprover(id, UserInfo.getUserId(), 'Summary', null, null); System.assert(false, 'owner refused'); }
        catch (AuraHandledException e) { System.assert(e.getMessage().contains('owner'), e.getMessage()); }
        try { CqComplaintClose.sendBack(id, 'More work'); System.assert(false, 'nothing was asked'); }
        catch (AuraHandledException e) { System.assert(e.getMessage().contains('not sent'), e.getMessage()); }
    }
}
