@IsTest
private class CqMyWorkTest {
    static compliancequest__SQX_Nonconformance__c makeNc() {
        compliancequest__SQX_Part_Family__c fam = new compliancequest__SQX_Part_Family__c(Name = 'MyWork Family');
        insert fam;
        compliancequest__SQX_Part__c part = new compliancequest__SQX_Part__c(
            Name = 'MyWork Part', cqext__Title__c = 'MyWork Part', compliancequest__Part_Number__c = 'MW-PART-1',
            compliancequest__Part_Family__c = fam.Id, compliancequest__Part_Type__c = 'Finished Product',
            compliancequest__Active__c = true, cqext__Part_Definition__c = 'Individual');
        insert part;
        compliancequest__SQX_Nonconformance__c nc = new compliancequest__SQX_Nonconformance__c(
            compliancequest__NC_Title__c = 'Label smudged on carton', compliancequest__Type__c = 'Internal', compliancequest__Type_Of_Issue__c = 'Product',
            compliancequest__Description__c = 'Smudged labels on 6 cartons', compliancequest__SQX_Part__c = part.Id, compliancequest__Lot_Number__c = 'MW-LOT-1',
            compliancequest__Defective_Quantity__c = 6, compliancequest__Occurrence_Date__c = Date.today());
        insert nc;
        return nc;
    }

    @IsTest
    static void reportedListsWhatIReported() {
        compliancequest__SQX_Nonconformance__c nc = makeNc();
        Test.startTest();
        List<CqMyWork.Reported> rows = CqMyWork.reported();
        Test.stopTest();
        Boolean found = false;
        for (CqMyWork.Reported r : rows) {
            if (r.id == nc.Id) { found = true; System.assert(r.open, 'a new NC is open'); System.assertEquals('MW-PART-1', r.part); System.assertNotEquals(null, r.reported); }
        }
        System.assert(found, 'the NC I reported is listed');
    }

    @IsTest
    static void assignedLeavesOutMyOwnNcs() {
        compliancequest__SQX_Nonconformance__c nc = makeNc();
        compliancequest__SQX_Containment__c k;
        try {
            k = new compliancequest__SQX_Containment__c(compliancequest__SQX_Nonconformance__c = nc.Id, compliancequest__Title__c = 'Hold the cartons',
                compliancequest__Due_Date__c = Date.today().addDays(2), compliancequest__SQX_User__c = UserInfo.getUserId());
            insert k;
        } catch (Exception e) { k = null; }   // CQ's own rules for making a containment in this org's test context
        compliancequest__SQX_Disposition__c d;
        try {
            compliancequest__SQX_NC_Impacted_Product__c ip = new compliancequest__SQX_NC_Impacted_Product__c(compliancequest__SQX_Nonconformance__c = nc.Id,
                compliancequest__SQX_Impacted_Part__c = nc.compliancequest__SQX_Part__c, compliancequest__Lot_Number__c = 'MW-LOT-1', compliancequest__Lot_Quantity__c = 6);
            insert ip;
            d = new compliancequest__SQX_Disposition__c(Name = 'Disposition for Lot MW-LOT-1', compliancequest__SQX_Nonconformance__c = nc.Id,
                compliancequest__SQX_NC_Impacted_Product__c = ip.Id, compliancequest__SQX_Part__c = nc.compliancequest__SQX_Part__c,
                compliancequest__Lot_Number__c = 'MW-LOT-1', compliancequest__Disposition_Quantity__c = 6, compliancequest__Status__c = 'Draft',
                compliancequest__Due_Date__c = Date.today().addDays(5), compliancequest__SQX_User__c = UserInfo.getUserId());
            insert d;
        } catch (Exception e) { d = null; }
        Test.startTest();
        List<CqMyWork.Item> items = CqMyWork.assigned();
        Test.stopTest();
        CqMyWork.Counts c = CqMyWork.count(items);
        System.assertEquals(items.size(), c.total);
        Set<Id> ids = new Set<Id>();
        for (CqMyWork.Item i : items) { ids.add(i.id); System.assert(i.ncId != null, 'every item is on an NC'); }
        if (d != null) { System.assert(CqMyWork.hasOpenDisposition(nc.Id), 'my Draft disposition counts as open'); }
        System.assert(!CqMyWork.hasOpenDisposition(null));
        // I own this NC (My Records lists it), and it is still in Draft: neither item shows here (Lou, 29 Nov)
        if (k != null) { System.assert(!ids.contains(k.Id), 'a containment on my own NC, still in Draft, is left out'); }
        if (d != null) { System.assert(!ids.contains(d.Id), 'a disposition on my own NC is left out'); }
        // soonest due first
        for (Integer x = 1; x < items.size(); x++) {
            if (items[x].dueDays != null && items[x - 1].dueDays != null) { System.assert(items[x - 1].dueDays <= items[x].dueDays); }
        }
    }

    @IsTest
    static void countsOverdue() {
        CqMyWork.Item late = new CqMyWork.Item(); late.kind = 'Correction'; late.dueDays = -2;
        CqMyWork.Item soon = new CqMyWork.Item(); soon.kind = 'Investigation'; soon.dueDays = 3;
        CqMyWork.Counts c = CqMyWork.count(new List<CqMyWork.Item>{ late, soon });
        System.assertEquals(1, c.corrections); System.assertEquals(1, c.investigations); System.assertEquals(1, c.overdue); System.assertEquals(2, c.total);
    }

    @IsTest
    static void workBringsTheThreeViews() {
        compliancequest__SQX_Nonconformance__c nc = makeNc();
        CqMyWork.Work w = CqMyWork.work();
        System.assertNotEquals(null, w.assigned);
        System.assertNotEquals(null, w.toClose);
        System.assert(!w.reported.isEmpty(), 'the NC just reported is there');
        System.assertEquals(0, CqMyWork.toClose().size(), 'nobody asked this user to close anything');
    }
}
