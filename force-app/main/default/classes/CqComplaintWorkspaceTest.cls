@isTest
private class CqComplaintWorkspaceTest {
    @TestSetup
    static void setup() {
        compliancequest__SQX_Part_Family__c fam = new compliancequest__SQX_Part_Family__c(Name = 'CW Family');
        insert fam;
        compliancequest__SQX_Part__c part = new compliancequest__SQX_Part__c(Name = 'CW Part', cqext__Title__c = 'CW Part',
            compliancequest__Part_Number__c = 'CW-PART-001', compliancequest__Part_Family__c = fam.Id,
            compliancequest__Part_Type__c = 'Finished Product', compliancequest__Active__c = true, cqext__Part_Definition__c = 'Individual');
        insert part;
        insert new List<compliancequest__SQX_Complaint__c>{ make(part.Id, 'Balloon slow to deflate', 'Slow deflation after each inflation. No patient injury.'),
            make(part.Id, 'Balloon did not deflate', 'Removed with resistance.') };
    }

    static compliancequest__SQX_Complaint__c make(Id partId, String title, String story) {
        return new compliancequest__SQX_Complaint__c(compliancequest__Complaint_Title__c = title, compliancequest__Description__c = story,
            compliancequest__SQX_Part__c = partId, compliancequest__Country_of_Origin__c = 'US', compliancequest__Aware_Date__c = Date.today(),
            compliancequest__Occurrence_Date__c = Date.today(), compliancequest__Reported_Date__c = Date.today(),
            compliancequest__Lot_Number__c = 'CW-LOT-1');
    }

    static Id first() { return [SELECT Id FROM compliancequest__SQX_Complaint__c WHERE compliancequest__Complaint_Title__c = 'Balloon slow to deflate' LIMIT 1].Id; }

    @isTest static void viewSuggestsAndListsTheLot() {
        CqComplaintWorkspace.View v = CqComplaintWorkspace.getView(first());
        System.assertEquals('Complaint', v.suggestResolution);
        System.assertEquals('Product Quality', v.suggestType);
        System.assertEquals(false, v.injury, 'no injury is said');
        System.assertEquals('CW-LOT-1', v.lot);
        Boolean other = false;
        for (CqComplaintWorkspace.Related r : v.related) { if (r.kind == 'Complaint') { other = true; } }
        System.assert(other, 'the other complaint on the lot is listed');
    }

    @isTest static void suggestRules() {
        CqComplaintWorkspace.View v = new CqComplaintWorkspace.View();
        CqComplaintWorkspace.suggest(v, 'Patient was injured when the tip broke');
        System.assertEquals('Adverse Event', v.suggestType);
        CqComplaintWorkspace.suggest(v, 'Shipping was late and the invoice was wrong');
        System.assertEquals('Customer Dissatisfaction', v.suggestType);
        CqComplaintWorkspace.suggest(v, 'How do I store these units?');
        System.assertEquals('Inquiry', v.suggestResolution);
        CqComplaintWorkspace.suggest(v, 'Customer called');
        System.assertEquals(null, v.suggestResolution);
    }

    @isTest static void savesTheDecision() {
        Id id = first();
        Test.startTest();
        CqComplaintWorkspace.View v = CqComplaintWorkspace.saveDecision(id, 'Complaint', 'Product Quality', null, 'Reason given in the test.');
        Test.stopTest();
        System.assertEquals('Complaint', v.resolution);
        System.assertEquals('Product Quality', v.complaintType);
    }

    @isTest static void refusesAnIncompleteDecision() {
        Id id = first();
        Boolean refused = false;
        try { CqComplaintWorkspace.saveDecision(id, 'Complaint', null, null, 'Reason given in the test.'); } catch (AuraHandledException e) { refused = true; }
        System.assert(refused, 'a complaint needs its type');
        refused = false;
        try { CqComplaintWorkspace.saveDecision(id, 'Nonsense', null, null, 'Reason given in the test.'); } catch (AuraHandledException e) { refused = true; }
        System.assert(refused, 'unknown resolution');
    }

    @isTest static void inquiryClearsTheType() {
        CqComplaintWorkspace.View v = CqComplaintWorkspace.saveDecision(first(), 'Inquiry', 'Product Quality', null, 'Reason given in the test.');
        System.assertEquals('Inquiry', v.resolution);
        System.assertEquals(null, v.complaintType);
    }

    @isTest static void listsPossibleDuplicatesAndLinksTheOriginal() {
        Id a = first();
        CqComplaintWorkspace.View v = CqComplaintWorkspace.getView(a);
        System.assertEquals(1, v.dups.size(), 'the other complaint on the same lot and part is a possible duplicate');
        System.assertEquals(true, v.dups[0].sameLot);
        System.assertEquals(1, CqComplaintWorkspace.searchComplaints(a, 'did not deflate').size());
        Boolean refused = false;
        try { CqComplaintWorkspace.saveDecision(a, 'Duplicate', null, null, 'Reason given in the test.'); } catch (AuraHandledException e) { refused = true; }
        System.assert(refused, 'a duplicate must name the original');
        CqComplaintWorkspace.View s = CqComplaintWorkspace.saveDecision(a, 'Duplicate', null, v.dups[0].id, 'Reason given in the test.');
        System.assertEquals(v.dups[0].id, s.parentId);
    }

    @isTest static void fieldActionReviewIsOffUntilSettingsTurnItOn() {
        Boolean refused = false;
        try { CqComplaintWorkspace.setFieldAction(first(), 'Not Needed', null); } catch (AuraHandledException e) { refused = true; }
        System.assert(refused, 'turned off by default');
        System.assertEquals(false, CqComplaintWorkspace.getView(first()).fa.enabled);
    }

    @isTest static void fieldActionReviewSendsAndWithdraws() {
        insert new Field_Action_Settings__c(SetupOwnerId = UserInfo.getOrganizationId(), NC_Field_Action_Review_On__c = true);
        Id id = first();
        CqComplaintWorkspace.View v = CqComplaintWorkspace.getView(id);
        System.assertEquals('Send for Review', v.fa.suggestion, 'another complaint is open on the same lot');
        Boolean refused = false;
        try { CqComplaintWorkspace.setFieldAction(id, 'Sent for Review', ' '); } catch (AuraHandledException e) { refused = true; }
        System.assert(refused, 'a reason is required');
        v = CqComplaintWorkspace.setFieldAction(id, 'Sent for Review', 'Same lot, two customers');
        System.assertEquals('Sent for Review', v.fa.status);
        System.assertNotEquals(null, v.fa.reviewId);
        System.assertEquals(1, [SELECT COUNT() FROM Field_Action_Review__c WHERE Complaint__c = :id]);
        v = CqComplaintWorkspace.setFieldAction(id, 'Not Needed', null);
        System.assertEquals('Not Needed', v.fa.status);
        System.assertEquals('Withdrawn', v.fa.reviewStatus);
    }

    @isTest static void noInvestigationYetIsReadAsNone() {
        CqComplaintWorkspace.View v = CqComplaintWorkspace.getView(first());
        System.assertEquals(null, v.invId);
        System.assertEquals(0, v.invCount);
        System.assertEquals(false, v.invComplete);
    }
}
