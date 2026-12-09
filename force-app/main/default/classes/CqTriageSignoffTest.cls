@IsTest
private class CqTriageSignoffTest {
    // Waiting for Your Triage Sign-off (Lou, 8 Dec 2026): only complaints whose triage is done, waiting for the sign-off

    static compliancequest__SQX_Complaint__c done() {
        String country;
        for (Schema.PicklistEntry e : compliancequest__SQX_Complaint__c.compliancequest__Country_of_Origin__c.getDescribe().getPicklistValues()) { if (e.isActive()) { country = e.getValue(); break; } }
        String action;
        for (Schema.PicklistEntry e : compliancequest__SQX_Complaint__c.compliancequest__Requested_Action__c.getDescribe().getPicklistValues()) { if (e.isActive()) { action = e.getValue(); break; } }
        return new compliancequest__SQX_Complaint__c(compliancequest__Complaint_Title__c = 'Sign-off test', compliancequest__Description__c = 'Cracked connector.',
            compliancequest__SQX_Part__c = UserInfo.getUserId(), compliancequest__Occurrence_Date__c = Date.today(), compliancequest__Aware_Date__c = Date.today(),
            compliancequest__Reported_Date__c = Date.today(), compliancequest__Complaint_Quantity__c = 1, compliancequest__Requested_Action__c = action,
            compliancequest__Country_of_Origin__c = country, compliancequest__Resolution__c = 'Complaint', compliancequest__Record_Stage__c = 'Triage',
            compliancequest__Complaint_Record_Type__c = 'Product Quality', Triage_Reportability__c = 'Not Reportable', Field_Action_Review__c = 'Not Needed');
    }

    @IsTest
    static void readyOnlyWhenTriageIsDone() {
        System.assert(CqTriageSignoff.ready(done(), true), 'everything done: waiting for the sign-off');
        compliancequest__SQX_Complaint__c c = done(); c.Triage_Reportability__c = null;
        System.assert(!CqTriageSignoff.ready(c, true), 'no reportability call yet: still being triaged');
        c = done(); c.compliancequest__Resolution__c = 'Inquiry';
        System.assert(!CqTriageSignoff.ready(c, true), 'an inquiry is closed, not signed off');
        c = done(); c.Field_Action_Review__c = null;
        System.assert(!CqTriageSignoff.ready(c, true), 'Field Action Review not decided');
        System.assert(CqTriageSignoff.ready(c, false), 'Field Action Review off: not needed');
        c = done(); c.compliancequest__Record_Stage__c = 'In Progress';
        System.assert(!CqTriageSignoff.ready(c, true), 'no longer in Triage');
        c = done(); c.compliancequest__SQX_Part__c = null;
        System.assert(!CqTriageSignoff.ready(c, true), 'CQ still needs the part');
    }

    @IsTest
    static void listRuns() {
        System.assertNotEquals(null, CqTriageSignoff.mine());
    }
}
