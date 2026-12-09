@IsTest
private class CqVerifyInboxTest {
    /** A complaint you own still in its first stage: nothing is waiting for your verification. */
    @IsTest
    static void nothingBeforeVerification() {
        compliancequest__SQX_Part_Family__c fam = new compliancequest__SQX_Part_Family__c(Name = 'VI Family');
        insert fam;
        compliancequest__SQX_Part__c part = new compliancequest__SQX_Part__c(Name = 'VI Part', cqext__Title__c = 'VI Part',
            compliancequest__Part_Number__c = 'VI-PART-001', compliancequest__Part_Family__c = fam.Id,
            compliancequest__Part_Type__c = 'Finished Product', compliancequest__Active__c = true, cqext__Part_Definition__c = 'Individual');
        insert part;
        insert new compliancequest__SQX_Complaint__c(compliancequest__Complaint_Title__c = 'Not yet verified',
            compliancequest__Description__c = 'Still being worked.', compliancequest__SQX_Part__c = part.Id,
            compliancequest__Country_of_Origin__c = 'US', compliancequest__Aware_Date__c = Date.today(),
            compliancequest__Occurrence_Date__c = Date.today(), compliancequest__Reported_Date__c = Date.today());
        Test.startTest();
        List<CqVerifyInbox.Item> items = CqVerifyInbox.mine();
        Test.stopTest();
        System.assertEquals(0, items.size(), 'only complaints in Verification have steps to verify');
    }
}
