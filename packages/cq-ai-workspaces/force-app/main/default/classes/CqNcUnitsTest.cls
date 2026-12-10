@IsTest
private class CqNcUnitsTest {
    static compliancequest__SQX_Nonconformance__c make(String lot, Boolean serialized) {
        compliancequest__SQX_Part_Family__c fam = new compliancequest__SQX_Part_Family__c(Name = 'Units Family');
        insert fam;
        compliancequest__SQX_Part__c p = new compliancequest__SQX_Part__c(Name = 'Units Part', cqext__Title__c = 'Units Part',
            compliancequest__Part_Number__c = 'UNITS-1', compliancequest__Part_Family__c = fam.Id,
            compliancequest__Part_Type__c = 'Finished Product', compliancequest__Active__c = true, cqext__Part_Definition__c = 'Individual',
            Serialized__c = serialized);
        insert p;
        List<Lot_Unit__c> us = new List<Lot_Unit__c>();
        for (Integer i = 1; i <= 6; i++) {
            us.add(new Lot_Unit__c(Name = 'SN-' + i, Lot_Number__c = lot, Part__c = p.Id, Status__c = i <= 4 ? 'In Stock' : 'Shipped', Source__c = 'Manual'));
        }
        us.add(new Lot_Unit__c(Name = 'SN-OTHER', Lot_Number__c = 'OTHER-LOT', Part__c = p.Id, Status__c = 'In Stock', Source__c = 'Manual'));
        insert us;
        compliancequest__SQX_Nonconformance__c n = new compliancequest__SQX_Nonconformance__c(compliancequest__NC_Title__c = 'Units test',
            compliancequest__Type__c = 'Internal', compliancequest__Type_Of_Issue__c = 'Product', compliancequest__Description__c = 'Units test',
            compliancequest__SQX_Part__c = p.Id, compliancequest__Lot_Number__c = lot, compliancequest__Occurrence_Date__c = Date.today());
        insert n;
        return n;
    }
    static List<Id> ids(List<String> serials) {
        List<Id> out = new List<Id>();
        for (Lot_Unit__c u : [SELECT Id FROM Lot_Unit__c WHERE Name IN :serials ORDER BY Name]) { out.add(u.Id); }
        return out;
    }

    @IsTest
    static void aSerializedLotIsScopedByThePickedUnits() {
        compliancequest__SQX_Nonconformance__c n = make('UN-001', true);
        CqTriageImpact.Impact x = CqTriageImpact.getImpact(n.Id);
        System.assert(x.serialized, 'the NC part is serialized');
        System.assert(x.lots[0].serialized && x.lots[0].pending, 'the reported lot, not stored yet');
        System.assertEquals(6, x.lots[0].lotUnits, 'the lot has 6 units in the ERP');

        CqNcUnits.Units u = CqNcUnits.getUnits(n.Id, null, 'UN-001');
        System.assertEquals(6, u.total);
        System.assertEquals(6, u.units.size());

        // two in stock, one shipped, and one the ERP does not know
        Id lotId = CqNcUnits.saveUnits(n.Id, null, 'UN-001', ids(new List<String>{ 'SN-1', 'SN-2', 'SN-5' }),
            JSON.serialize(new List<Map<String, String>>{ new Map<String, String>{ 'serial' => 'SN-NEW', 'reason' => 'ERP a day behind' } }));
        x = CqTriageImpact.getImpact(n.Id);
        System.assertEquals(lotId, x.lots[0].id);
        System.assertEquals(4, x.lots[0].units);
        System.assertEquals(4, x.lots[0].qty, 'the quantity is the count');
        System.assertEquals(4, [SELECT compliancequest__Defective_Quantity__c FROM compliancequest__SQX_Nonconformance__c WHERE Id = :n.Id].compliancequest__Defective_Quantity__c, 'the NC agrees with its lots');
        System.assertEquals('Mixed', x.lots[0].whereIs);
        System.assertEquals('In Stock 2 · Shipped 1', x.lots[0].whereSplit);
        System.assertEquals('ERP', x.lots[0].whereFrom);

        u = CqNcUnits.getUnits(n.Id, lotId, null);
        System.assertEquals(7, u.units.size(), 'the 6 ERP units and the one added');
        System.assert(u.units[0].notInErp && u.units[0].picked, 'the added unit comes first');
        System.assertEquals('ERP a day behind', u.units[0].reason);

        // untick one, keep the added one with a new reason
        CqNcUnits.saveUnits(n.Id, lotId, null, ids(new List<String>{ 'SN-1', 'SN-2' }),
            JSON.serialize(new List<Map<String, String>>{ new Map<String, String>{ 'serial' => 'SN-NEW', 'reason' => 'Found on the line' } }));
        x = CqTriageImpact.getImpact(n.Id);
        System.assertEquals(3, x.lots[0].units);
        System.assertEquals('In Stock', x.lots[0].whereIs);
        System.assertEquals('Found on the line', [SELECT Not_In_ERP_Reason__c FROM NC_Unit__c WHERE Serial_Number__c = 'SN-NEW'].Not_In_ERP_Reason__c);
    }

    @IsTest
    static void unitsMustBelongToTheLotAndNeedAReasonWhenNotInTheErp() {
        compliancequest__SQX_Nonconformance__c n = make('UN-010', true);
        Boolean wrongLot = false, noReason = false, none = false;
        try { CqNcUnits.saveUnits(n.Id, null, 'UN-010', ids(new List<String>{ 'SN-OTHER' }), null); } catch (AuraHandledException e) { wrongLot = true; }
        try {
            CqNcUnits.saveUnits(n.Id, null, 'UN-010', new List<Id>(),
                JSON.serialize(new List<Map<String, String>>{ new Map<String, String>{ 'serial' => 'SN-X', 'reason' => ' ' } }));
        } catch (AuraHandledException e) { noReason = true; }
        try { CqNcUnits.saveUnits(n.Id, null, 'UN-010', new List<Id>(), null); } catch (AuraHandledException e) { none = true; }
        System.assert(wrongLot, 'a unit of another lot is refused');
        System.assert(noReason, 'a unit not in the ERP needs a reason');
        System.assert(none, 'at least one unit');
        System.assertEquals('OTHER-LOT', CqNcUnits.findSerial('SN-OTHER'));
        System.assertEquals(null, CqNcUnits.findSerial('NOPE'));
    }

    @IsTest
    static void aUnitOnAnotherNcIsShownAndRemovingTheLotRemovesItsUnits() {
        compliancequest__SQX_Nonconformance__c n = make('UN-020', true);
        compliancequest__SQX_Nonconformance__c other = new compliancequest__SQX_Nonconformance__c(compliancequest__NC_Title__c = 'Other',
            compliancequest__Type__c = 'Internal', compliancequest__Type_Of_Issue__c = 'Product', compliancequest__Description__c = 'Other',
            compliancequest__SQX_Part__c = n.compliancequest__SQX_Part__c, compliancequest__Occurrence_Date__c = Date.today());
        insert other;
        insert new NC_Unit__c(Nonconformance__c = other.Id, Lot_Unit__c = ids(new List<String>{ 'SN-3' })[0], Serial_Number__c = 'SN-3');
        CqNcUnits.saveUnits(n.Id, null, 'UN-020', ids(new List<String>{ 'SN-1' }), null);
        Id added = CqNcUnits.saveUnits(n.Id, null, 'UN-021', new List<Id>(),
            JSON.serialize(new List<Map<String, String>>{ new Map<String, String>{ 'serial' => 'Z-1', 'reason' => 'Not loaded yet' } }));
        CqNcUnits.Units u = CqNcUnits.getUnits(n.Id, null, 'UN-020');
        Boolean seen = false;
        for (CqNcUnits.Unit x : u.units) { if (x.serial == 'SN-3') { seen = x.otherNc != null; } }
        System.assert(seen, 'SN-3 is on the other NC');
        CqTriageImpact.removeLot(n.Id, added);
        System.assertEquals(0, [SELECT COUNT() FROM NC_Unit__c WHERE Impacted_Lot__c = :added]);
    }

    @IsTest
    static void aPartThatIsNotSerializedKeepsItsQuantity() {
        compliancequest__SQX_Nonconformance__c n = make('UN-030', false);
        CqTriageImpact.Impact x = CqTriageImpact.getImpact(n.Id);
        System.assert(!x.serialized && !x.lots[0].serialized);
        System.assertEquals(null, x.lots[0].units);
    }
}
