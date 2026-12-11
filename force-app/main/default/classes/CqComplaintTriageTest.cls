@IsTest
private class CqComplaintTriageTest {
    @TestSetup static void access() { CqTestAccess.grant(); }   /* fresh orgs: see CqTestAccess */

    static compliancequest__SQX_Complaint__c draft() {
        String country;
        for (Schema.PicklistEntry e : compliancequest__SQX_Complaint__c.compliancequest__Country_of_Origin__c.getDescribe().getPicklistValues()) { if (e.isActive()) { country = e.getValue(); break; } }
        compliancequest__SQX_Complaint__c c = new compliancequest__SQX_Complaint__c(compliancequest__Complaint_Title__c = 'Triage test',
            compliancequest__Description__c = 'Cracked connector.', compliancequest__Country_of_Origin__c = country);
        insert c;
        insert new Complaint_Question_Answer__c(Complaint__c = c.Id, Question__c = 'Was anyone hurt?', Answer__c = 'No', Order__c = 1);
        return c;
    }

    @IsTest
    static void loadShowsTheTriageView() {
        compliancequest__SQX_Complaint__c c = draft();
        CqComplaintTriage.Triage t = CqComplaintTriage.load(c.Id);
        System.assertEquals(false, t.inTriage, 'a new complaint is in Draft');
        System.assertEquals(1, t.answers.size());
        System.assert(t.gaps.contains('Part'), 'Part is missing');
        System.assert(!t.people.isEmpty());
    }

    @IsTest
    static void reportabilityIsSaved() {
        compliancequest__SQX_Complaint__c c = draft();
        CqComplaintTriage.Triage t = CqComplaintTriage.saveReportability(c.Id, 'May Be Reportable');
        System.assertEquals('May Be Reportable', t.reportability);
        try { CqComplaintTriage.saveReportability(c.Id, 'Maybe'); System.assert(false); } catch (AuraHandledException e) { System.assert(true); }
    }

    @IsTest
    static void finishNeedsTriage() {
        compliancequest__SQX_Complaint__c c = draft();
        System.assertEquals(c.Id, CqComplaintTriage.claim(c.Id).v.complaintId, 'a person-owned complaint needs no claim');
        try {
            CqComplaintTriage.finish(c.Id, null, '[]', null, null);
            System.assert(false, 'a Draft complaint cannot finish triage');
        } catch (AuraHandledException e) {
            System.assert(true);
        }
    }
}
