@IsTest
private class CqLotSearchTest {
    @TestSetup static void access() { CqTestAccess.grant(); }   /* fresh orgs: see CqTestAccess */

    @IsTest
    static void listsThePartsLotsNotAlreadyOnTheNc() {
        compliancequest__SQX_Part_Family__c fam = new compliancequest__SQX_Part_Family__c(Name = 'Lot Search Family');
        insert fam;
        compliancequest__SQX_Part__c p = new compliancequest__SQX_Part__c(Name = 'Lot Search Part', cqext__Title__c = 'Lot Search Part',
            compliancequest__Part_Number__c = 'LOTSRCH-1', compliancequest__Part_Family__c = fam.Id,
            compliancequest__Part_Type__c = 'Finished Product', compliancequest__Active__c = true, cqext__Part_Definition__c = 'Individual');
        insert p;
        Date d = Date.today().addDays(-120);
        insert new List<compliancequest__SQX_Lot_Info__c>{
            new compliancequest__SQX_Lot_Info__c(Name = 'LS-001', Part__c = p.Id, compliancequest__Manufacturing_Date__c = d),
            new compliancequest__SQX_Lot_Info__c(Name = 'LS-002', Part__c = p.Id, compliancequest__Manufacturing_Date__c = d.addDays(3)),
            new compliancequest__SQX_Lot_Info__c(Name = 'LS-003', Part__c = p.Id, compliancequest__Manufacturing_Date__c = d.addDays(60))
        };
        compliancequest__SQX_Nonconformance__c n = new compliancequest__SQX_Nonconformance__c(compliancequest__NC_Title__c = 'Lot search',
            compliancequest__Type__c = 'Internal', compliancequest__Type_Of_Issue__c = 'Product', compliancequest__Description__c = 'Lot search',
            compliancequest__SQX_Part__c = p.Id, compliancequest__Lot_Number__c = 'LS-001', compliancequest__Occurrence_Date__c = Date.today());
        insert n;
        List<CqLotSearch.Option> o = CqLotSearch.lotsFor(n.Id);
        System.assertEquals(2, o.size(), 'the NC lot is left out');
        System.assertEquals('LS-003', o[0].lot, 'newest first');
        System.assertEquals('LS-002', o[1].lot);
        System.assert(o[1].suggested, 'made 3 days after the NC lot, so CQ.AI suggests it');
        System.assert(!o[0].suggested);
        // Report an NC: the part's lots before there is an NC
        System.assertEquals(3, CqLotSearch.lotsForPart(p.Id).size());
        System.assertEquals(0, CqLotSearch.lotsForPart(null).size());
    }
}
