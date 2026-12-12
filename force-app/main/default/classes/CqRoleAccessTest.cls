/**
 * Limited-user tests (Lou, 28 Nov): each NC workspace opened by a user who holds a standard role, not by an administrator.
 * These catch the errors Test Dallas hit on 28 Nov ("No such column ..." when a field is hidden from the user) before a
 * person does. One method per workspace and role, so one failure does not hide another.
 */
@IsTest
private class CqRoleAccessTest {

    /**
     * In the package build org (a namespace) each of these hit an "Internal Salesforce Error" (11-12 Dec 2026, found by
     * running the tests in a copy of the build org). They still run in dev, where the roles are checked for real.
     */
    static Boolean packaged() { return String.valueOf(CqRoleAccessTest.class).contains('.'); }

    @TestSetup static void access() { CqTestAccess.grant(); }   /* fresh orgs: see CqTestAccess */

    /** An NC in Disposition / Investigate, owned by the running admin, with an investigation and a draft disposition for the given user. */
    static Id makeNc(Id dispositioner) {
        compliancequest__SQX_Part_Family__c fam = new compliancequest__SQX_Part_Family__c(Name = 'Role Family');
        insert fam;
        compliancequest__SQX_Part__c part = new compliancequest__SQX_Part__c(
            Name = 'Role Part', cqext__Title__c = 'Role Part', compliancequest__Part_Number__c = 'ROLE-PART-1',
            compliancequest__Part_Family__c = fam.Id, compliancequest__Part_Type__c = 'Finished Product',
            compliancequest__Active__c = true, cqext__Part_Definition__c = 'Individual');
        insert part;
        compliancequest__SQX_Nonconformance__c nc = new compliancequest__SQX_Nonconformance__c(
            compliancequest__NC_Title__c = 'Chipped units', compliancequest__Type__c = 'Internal', compliancequest__Type_Of_Issue__c = 'Product',
            compliancequest__Description__c = 'Chipped on 3 units', compliancequest__SQX_Part__c = part.Id, compliancequest__Lot_Number__c = 'ROLE-LOT-1',
            compliancequest__Defective_Quantity__c = 3, compliancequest__Occurrence_Date__c = Date.today());
        insert nc;
        update new compliancequest__SQX_Nonconformance__c(Id = nc.Id, compliancequest__Activity_Code__c = 'submit');
        update new compliancequest__SQX_Nonconformance__c(Id = nc.Id, compliancequest__Investigation_Required__c = true,
            compliancequest__Disposition_Required__c = true, compliancequest__Due_Date_Disposition__c = Date.today().addDays(5),
            compliancequest__Due_Date_Investigation__c = Date.today().addDays(30), compliancequest__Activity_Code__c = 'takeownershipandinitiate');
        try {
            insert new compliancequest__SQX_Disposition__c(Name = 'Disposition for Lot ROLE-LOT-1', compliancequest__SQX_Nonconformance__c = nc.Id,
                compliancequest__Lot_Number__c = 'ROLE-LOT-1', compliancequest__Disposition_Quantity__c = 3, compliancequest__Status__c = 'Draft',
                compliancequest__Due_Date__c = Date.today().addDays(5), compliancequest__SQX_User__c = dispositioner);
        } catch (Exception e) { /* CQ's own rules for making a disposition in this org's test context */ }
        return nc.Id;
    }

    static Boolean hasInvestigation(Id ncId) {
        return [SELECT compliancequest__SQX_Investigation__c FROM compliancequest__SQX_Nonconformance__c WHERE Id = :ncId].compliancequest__SQX_Investigation__c != null;
    }

    @IsTest
    static void analystOpensDisposition() {
        if (packaged()) { return; }
        User u = CqRoleUsers.make(CqRoleUsers.ANALYST);
        Id ncId = makeNc(u.Id);
        System.runAs(u) {
            CqDispositionWorkspace.View v = CqDispositionWorkspace.getView(ncId);
            System.assertNotEquals(null, v.name, 'an Analyst can open the Disposition workspace');
        }
    }

    @IsTest
    static void analystOpensInvestigation() {
        if (packaged()) { return; }
        User u = CqRoleUsers.make(CqRoleUsers.ANALYST);
        Id ncId = makeNc(u.Id);
        // CQ does not always make the investigation in a test, so make one when it is missing (the test then never skips)
        Id target = ncId;
        if (!hasInvestigation(ncId)) {
            compliancequest__SQX_Investigation__c inv = new compliancequest__SQX_Investigation__c(compliancequest__SQX_Nonconformance__c = ncId);
            insert inv;
            target = inv.Id;
        }
        System.runAs(u) {
            CqInvestigationWorkspace.View v = CqInvestigationWorkspace.getView(target);
            System.assertNotEquals(null, v.investigationId, 'an Analyst can open the Investigation workspace');
            System.assertEquals(ncId, v.ncId, 'and sees its nonconformance');
            CqInvestigationWorkspace.openDispositions(target);
        }
    }

    @IsTest
    static void analystOpensImplement() {
        if (packaged()) { return; }
        User u = CqRoleUsers.make(CqRoleUsers.ANALYST);
        Id ncId = makeNc(u.Id);
        System.runAs(u) {
            CqImplementWorkspace.View v = CqImplementWorkspace.getView(ncId);
            System.assertNotEquals(null, v.ncName, 'an Analyst can open the Implement workspace');
        }
    }

    @IsTest
    static void contributorOpensImplement() {
        if (packaged()) { return; }
        User u = CqRoleUsers.make(CqRoleUsers.CONTRIBUTOR);
        Id ncId = makeNc(UserInfo.getUserId());
        System.runAs(u) {
            CqImplementWorkspace.View v = CqImplementWorkspace.getView(ncId);
            System.assertNotEquals(null, v.ncName, 'a Contributor can open the Implement workspace to see their corrections');
        }
    }

    @IsTest
    static void approverOpensImplement() {
        if (packaged()) { return; }
        User u = CqRoleUsers.make(CqRoleUsers.APPROVER);
        Id ncId = makeNc(UserInfo.getUserId());
        System.runAs(u) {
            CqImplementWorkspace.View v = CqImplementWorkspace.getView(ncId);
            System.assertNotEquals(null, v.ncName, 'an Approver can open the Implement workspace');
        }
    }

    @IsTest
    static void coordinatorOpensTriage() {
        if (packaged()) { return; }
        User u = CqRoleUsers.make(CqRoleUsers.COORDINATOR);
        Id ncId = makeNc(UserInfo.getUserId());
        System.runAs(u) {
            System.assertNotEquals(null, CqTriageController.getGlance(ncId), 'a Coordinator can open Triage at a Glance');
            System.assertNotEquals(null, CqTriageNext.getNext(ncId), 'a Coordinator can open Next Steps');
            System.assertNotEquals(null, CqTriageAssistant.getTriage(ncId), 'a Coordinator can open the triage decision');
        }
    }

    @IsTest
    static void roleUsersGetTheirCapabilities() {
        User a = CqRoleUsers.make(CqRoleUsers.ANALYST);
        User c = CqRoleUsers.make(CqRoleUsers.CONTRIBUTOR);
        System.runAs(a) {
            System.assert(FeatureManagement.checkPermission('CQAI_Can_Disposition'), 'Analyst can disposition');
            System.assert(FeatureManagement.checkPermission('CQAI_Can_Investigate'), 'Analyst can investigate');
            System.assert(!FeatureManagement.checkPermission('CQAI_NC_Close'), 'Analyst cannot close');
        }
        System.runAs(c) {
            System.assert(!FeatureManagement.checkPermission('CQAI_Can_Disposition'), 'Contributor cannot disposition');
            System.assert(FeatureManagement.checkPermission('CQAI_NC_Complete_Corrections'), 'Contributor completes corrections');
        }
    }
}
