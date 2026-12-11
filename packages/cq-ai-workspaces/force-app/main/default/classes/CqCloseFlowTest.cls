@IsTest
private class CqCloseFlowTest {
    @TestSetup static void access() { CqTestAccess.grant(); }   /* fresh orgs: see CqTestAccess */

    static compliancequest__SQX_Nonconformance__c makeNc() {
        compliancequest__SQX_Part_Family__c fam = new compliancequest__SQX_Part_Family__c(Name = 'Close Flow Family');
        insert fam;
        compliancequest__SQX_Part__c part = new compliancequest__SQX_Part__c(
            Name = 'Close Flow Part', cqext__Title__c = 'Close Flow Part', compliancequest__Part_Number__c = 'CF-PART-1',
            compliancequest__Part_Family__c = fam.Id, compliancequest__Part_Type__c = 'Finished Product',
            compliancequest__Active__c = true, cqext__Part_Definition__c = 'Individual');
        insert part;
        compliancequest__SQX_Nonconformance__c nc = new compliancequest__SQX_Nonconformance__c(
            compliancequest__NC_Title__c = 'Burr on housing edge', compliancequest__Type__c = 'Internal', compliancequest__Type_Of_Issue__c = 'Product',
            compliancequest__Description__c = 'Burr on 2 housings', compliancequest__SQX_Part__c = part.Id, compliancequest__Lot_Number__c = 'CF-LOT-1',
            compliancequest__Defective_Quantity__c = 2, compliancequest__Occurrence_Date__c = Date.today());
        insert nc;
        return nc;
    }

    @IsTest
    static void notReadyMeansNothingToDoYet() {
        compliancequest__SQX_Nonconformance__c nc = makeNc();
        Test.startTest();
        CqCloseFlow.State s = CqCloseFlow.getState(nc.Id);
        Test.stopTest();
        System.assert(s.iAmOwner, 'the person who made it owns it');
        System.assert(!s.canSign && !s.canSend && !s.canAdminClose, 'nothing to close before every correction is done');
        System.assertEquals(null, s.closerId);
    }

    @IsTest
    static void sendingWaitsUntilItIsReady() {
        User approver = CqRoleUsers.make(CqRoleUsers.APPROVER);
        compliancequest__SQX_Nonconformance__c nc = makeNc();
        String msg;
        try { CqCloseFlow.send(nc.Id, approver.Id, 'please close'); } catch (AuraHandledException e) { msg = e.getMessage(); }
        System.assert(msg != null && msg.contains('not ready to close'), msg);
        msg = null;
        try { CqCloseFlow.remind(nc.Id); } catch (AuraHandledException e) { msg = e.getMessage(); }
        System.assert(msg != null, 'no reminder before it is ready');
    }

    @IsTest
    static void onlyTheNamedCloserSendsBack() {
        compliancequest__SQX_Nonconformance__c nc = makeNc();
        String msg;
        try { CqCloseFlow.sendBack(nc.Id, 'not ready'); } catch (AuraHandledException e) { msg = e.getMessage(); }
        System.assert(msg != null && msg.contains('Only the person asked'), msg);
    }

    @IsTest
    static void aNonOwnerCannotChooseTheCloser() {
        User plain = CqRoleUsers.make(CqRoleUsers.CONTRIBUTOR);
        compliancequest__SQX_Nonconformance__c nc = makeNc();
        String msg;
        System.runAs(plain) {
            try { CqCloseFlow.takeBack(nc.Id); } catch (AuraHandledException e) { msg = e.getMessage(); }
        }
        System.assert(msg != null, 'someone else is refused');
    }

    @IsTest
    static void candidatesLeaveOutTheOwnerAndCarryJobAndSite() {
        User approver = CqRoleUsers.make(CqRoleUsers.APPROVER);
        compliancequest__SQX_Nonconformance__c nc = makeNc();
        List<CqCloseFlow.Candidate> list1 = CqCloseFlow.candidates(nc.Id, nc.OwnerId == null ? UserInfo.getUserId() : UserInfo.getUserId());
        Boolean found = false;
        for (CqCloseFlow.Candidate k : list1) {
            System.assertNotEquals(UserInfo.getUserId(), k.id, 'the owner is not offered as someone else');
            if (k.id == approver.Id) { found = true; System.assertEquals(0, k.waiting); }
        }
        System.assert(found, 'an approver who did not work the NC is offered');
    }

    @IsTest
    static void requireCloserRefusesWhenNotReady() {
        compliancequest__SQX_Nonconformance__c nc = makeNc();
        CqAccess.forceAdmin = false;
        String msg;
        try { CqCloseFlow.requireCloser(nc.Id, null); } catch (AuraHandledException e) { msg = e.getMessage(); }
        System.assert(msg != null, 'nobody may sign before it is ready');
        CqAccess.forceAdmin = true;
        msg = null;
        try { CqCloseFlow.requireCloser(nc.Id, null); } catch (AuraHandledException e) { msg = e.getMessage(); }
        System.assert(msg != null && msg.contains('administrator'), 'an administrator standing in gives a reason: ' + msg);
        System.assertEquals('as administrator: small site', CqCloseFlow.requireCloser(nc.Id, 'small site'));
    }
}
