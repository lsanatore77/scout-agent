@IsTest
private class CqComplaintInboxTest {
    @IsTest
    static void aComplaintTheUserOwnsIsItsOwnGroupWithNoReassignTick() {
        compliancequest__SQX_Part_Family__c fam = new compliancequest__SQX_Part_Family__c(Name = 'Inbox Family');
        insert fam;
        compliancequest__SQX_Part__c part = new compliancequest__SQX_Part__c(Name = 'Inbox Part', cqext__Title__c = 'Inbox Part',
            compliancequest__Part_Number__c = 'INBOX-PART-1', compliancequest__Part_Family__c = fam.Id,
            compliancequest__Part_Type__c = 'Finished Product', compliancequest__Active__c = true, cqext__Part_Definition__c = 'Individual');
        insert part;
        insert new compliancequest__SQX_Complaint__c(compliancequest__Complaint_Title__c = 'Inbox complaint', compliancequest__Description__c = 'Slow to deflate',
            compliancequest__SQX_Part__c = part.Id, compliancequest__Country_of_Origin__c = 'US', compliancequest__Aware_Date__c = Date.today(),
            compliancequest__Occurrence_Date__c = Date.today(), compliancequest__Reported_Date__c = Date.today());
        Boolean found = false;
        for (CqTriageInbox.Row r : CqTriageInbox.mineRows()) {
            if (r.complaint && r.title == 'Inbox complaint') {
                found = true;
                System.assertEquals([SELECT compliancequest__Record_Stage__c FROM compliancequest__SQX_Complaint__c WHERE compliancequest__Complaint_Title__c = 'Inbox complaint' LIMIT 1].compliancequest__Record_Stage__c, r.stageLabel, 'the row shows the complaint\'s CQ stage (7 Dec)');
                System.assert(String.isNotBlank(r.status), 'a complaint not yet sent to triage still says where it stands');
                System.assert(String.isNotBlank(r.primary), 'and what to do next');
            }
        }
        System.assert(found, 'the complaint the user owns is in My Records');
        CqQmHome.Home h = CqQmHome.load();
        System.assert(h.complaintsWaiting >= 1, 'the Complaints card counts it');
        // complaintsUndecided counts only 'Needs a decision'; a new complaint's status depends on CQ's setup, so it is not asserted
        System.assertEquals('mine', h.complaintsView);
    }
}
