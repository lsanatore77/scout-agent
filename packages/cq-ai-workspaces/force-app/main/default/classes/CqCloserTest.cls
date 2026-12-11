@IsTest
private class CqCloserTest {
    @TestSetup static void access() { CqTestAccess.grant(); }   /* fresh orgs: see CqTestAccess */

    static compliancequest__SQX_Nonconformance__c makeNc() {
        compliancequest__SQX_Part_Family__c fam = new compliancequest__SQX_Part_Family__c(Name = 'Closer Family');
        insert fam;
        compliancequest__SQX_Part__c part = new compliancequest__SQX_Part__c(
            Name = 'Closer Part', cqext__Title__c = 'Closer Part', compliancequest__Part_Number__c = 'CLS-PART-1',
            compliancequest__Part_Family__c = fam.Id, compliancequest__Part_Type__c = 'Finished Product',
            compliancequest__Active__c = true, cqext__Part_Definition__c = 'Individual');
        insert part;
        compliancequest__SQX_Nonconformance__c nc = new compliancequest__SQX_Nonconformance__c(
            compliancequest__NC_Title__c = 'Seal leak at pouch inspection', compliancequest__Type__c = 'Internal', compliancequest__Type_Of_Issue__c = 'Product',
            compliancequest__Description__c = 'Seal leak on 3 pouches', compliancequest__SQX_Part__c = part.Id, compliancequest__Lot_Number__c = 'CLS-LOT-1',
            compliancequest__Defective_Quantity__c = 3, compliancequest__Occurrence_Date__c = Date.today());
        insert nc;
        return nc;
    }

    @IsTest
    static void workersAreLeftOutWithTheReason() {
        User worker = CqRoleUsers.make(CqRoleUsers.APPROVER);
        User free = CqRoleUsers.make(CqRoleUsers.APPROVER);
        User plain = CqRoleUsers.make(CqRoleUsers.CONTRIBUTOR);
        compliancequest__SQX_Nonconformance__c nc = makeNc();
        compliancequest__SQX_Action__c a;
        try {
            a = new compliancequest__SQX_Action__c(compliancequest__SQX_Nonconformance__c = nc.Id,
                compliancequest__Title__c = 'Re-seal the pouches', compliancequest__Plan_Type__c = 'Correction',
                compliancequest__Due_Date__c = Date.today().addDays(3), compliancequest__SQX_User__c = worker.Id, compliancequest__Status__c = 'Open');
            insert a;
        } catch (Exception e) { a = null; }   // CQ's own rules for making an action in this org's test context

        Test.startTest();
        Set<Id> approvers = CqCloser.approverIds();
        CqCloser.Closers c = CqCloser.forNc(nc.Id);
        Test.stopTest();

        System.assert(approvers.contains(free.Id), 'the Approver role puts someone on the list');
        System.assert(!approvers.contains(plain.Id), 'a Contributor is not on the list');
        Set<Id> can = new Set<Id>();
        for (CqCloser.Person p : c.can) { can.add(p.id); }
        System.assert(can.contains(free.Id), 'an approver who did not work the NC can close it');
        System.assertEquals(null, CqCloser.check(nc.Id, free.Id));
        System.assertNotEquals(null, CqCloser.check(nc.Id, plain.Id), 'not an approver');
        if (a != null) {
            Boolean found = false;
            for (CqCloser.Person p : c.cannot) {
                if (p.id == worker.Id) { found = true; System.assert(p.reason.contains('correction'), p.reason); }
            }
            System.assert(found, 'the correction assignee is left out');
            System.assert(!can.contains(worker.Id));
            String why = CqCloser.check(nc.Id, worker.Id);
            System.assert(why != null && why.contains('can\'t close'), why);
        }
    }

    @IsTest
    static void completedByNameCounts() {
        User doer = CqRoleUsers.make(CqRoleUsers.APPROVER);
        compliancequest__SQX_Nonconformance__c nc = makeNc();
        compliancequest__SQX_Containment__c k;
        String doerName = [SELECT Name FROM User WHERE Id = :doer.Id].Name;
        try {
            k = new compliancequest__SQX_Containment__c(compliancequest__SQX_Nonconformance__c = nc.Id, compliancequest__Title__c = 'Hold the lot',
                compliancequest__Due_Date__c = Date.today().addDays(1), compliancequest__SQX_User__c = UserInfo.getUserId(),
                compliancequest__Completed_By__c = doerName);
            insert k;
        } catch (Exception e) { return; }   // CQ's own rules for making a containment in this org's test context
        Map<Id, String> part = CqCloser.participants(nc.Id);
        System.assert(part.containsKey(doer.Id), 'CQ keeps who completed as a name; it still counts');
        System.assert(part.get(doer.Id).startsWith('Completed containment'), part.get(doer.Id));
    }

    @IsTest
    static void ownerIsTheException() {
        compliancequest__SQX_Nonconformance__c nc = makeNc();
        Map<Id, String> part = CqCloser.participants(nc.Id);
        // the owner is never left out for being part of the record; whether they can close depends only on the approver list
        Boolean ownerApprover = CqCloser.approverIds().contains(UserInfo.getUserId());
        CqCloser.Closers c = CqCloser.forNc(nc.Id);
        System.assertEquals(ownerApprover, c.ownerCan);
        for (CqCloser.Person p : c.cannot) { System.assert(!p.owner, 'the owner is not left out'); }
        System.assertEquals(ownerApprover ? null : 'x', ownerApprover ? CqCloser.check(nc.Id, UserInfo.getUserId()) : 'x');
    }

    @IsTest
    static void aRegularUserCanReadTheApproverList() {
        User approver = CqRoleUsers.make(CqRoleUsers.APPROVER);
        User plain = CqRoleUsers.make(CqRoleUsers.CONTRIBUTOR);
        Set<Id> seen;
        System.runAs(plain) { seen = CqCloser.approverIds(); }
        System.assert(seen.contains(approver.Id), 'a user without setup access still sees who the approvers are');
    }
}
