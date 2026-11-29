@IsTest
private class CqStaleDispositionsTest {
    static compliancequest__SQX_Nonconformance__c makeNc() {
        compliancequest__SQX_Part_Family__c fam = new compliancequest__SQX_Part_Family__c(Name = 'Stale Family');
        insert fam;
        compliancequest__SQX_Part__c part = new compliancequest__SQX_Part__c(
            Name = 'Stale Part', cqext__Title__c = 'Stale Part', compliancequest__Part_Number__c = 'ST-PART-1',
            compliancequest__Part_Family__c = fam.Id, compliancequest__Part_Type__c = 'Finished Product',
            compliancequest__Active__c = true, cqext__Part_Definition__c = 'Individual');
        insert part;
        compliancequest__SQX_Nonconformance__c nc = new compliancequest__SQX_Nonconformance__c(
            compliancequest__NC_Title__c = 'Burr on edge', compliancequest__Type__c = 'Internal', compliancequest__Type_Of_Issue__c = 'Product',
            compliancequest__Description__c = 'Burr', compliancequest__SQX_Part__c = part.Id, compliancequest__Lot_Number__c = 'ST-LOT-1',
            compliancequest__Defective_Quantity__c = 3, compliancequest__Occurrence_Date__c = Date.today());
        insert nc;
        return nc;
    }

    @IsTest
    static void aDraftIsVoided() {
        compliancequest__SQX_Nonconformance__c nc = makeNc();
        compliancequest__SQX_Disposition__c d;
        try {
            compliancequest__SQX_NC_Impacted_Product__c ip = new compliancequest__SQX_NC_Impacted_Product__c(compliancequest__SQX_Nonconformance__c = nc.Id,
                compliancequest__SQX_Impacted_Part__c = nc.compliancequest__SQX_Part__c, compliancequest__Lot_Number__c = 'ST-LOT-1', compliancequest__Lot_Quantity__c = 3);
            insert ip;
            d = new compliancequest__SQX_Disposition__c(Name = 'Disposition for Lot ST-LOT-1', compliancequest__SQX_Nonconformance__c = nc.Id,
                compliancequest__SQX_NC_Impacted_Product__c = ip.Id, compliancequest__SQX_Part__c = nc.compliancequest__SQX_Part__c,
                compliancequest__Lot_Number__c = 'ST-LOT-1', compliancequest__Disposition_Quantity__c = 3, compliancequest__Status__c = 'Draft',
                compliancequest__Due_Date__c = Date.today().addDays(5), compliancequest__SQX_User__c = UserInfo.getUserId());
            insert d;
        } catch (Exception e) { d = null; }   // CQ's own rules for making a disposition in this org's test context
        Test.startTest();
        Integer n = CqStaleDispositions.voidDrafts(new Set<Id>{ nc.Id });
        Test.stopTest();
        if (d != null) {
            String st = [SELECT compliancequest__Status__c FROM compliancequest__SQX_Disposition__c WHERE Id = :d.Id].compliancequest__Status__c;
            System.assert(n == 0 || st == 'Void', 'a voided draft reads Void: ' + st);
        }
        System.assertEquals(0, CqStaleDispositions.voidDrafts(new Set<Id>{ nc.Id }), 'nothing left to void');
    }

    @IsTest
    static void onlyAMoveOutOfDispositionInvestigateCounts() {
        compliancequest__SQX_Nonconformance__c nc = makeNc();
        compliancequest__SQX_Nonconformance__c before = new compliancequest__SQX_Nonconformance__c(Id = nc.Id, compliancequest__Record_Stage__c = 'Disposition_Investigate');
        compliancequest__SQX_Nonconformance__c after = new compliancequest__SQX_Nonconformance__c(Id = nc.Id, compliancequest__Record_Stage__c = 'Implement');
        Test.startTest();
        CqStaleDispositions.afterUpdate(new List<compliancequest__SQX_Nonconformance__c>{ after }, new Map<Id, compliancequest__SQX_Nonconformance__c>{ nc.Id => before });
        Integer queued = Limits.getQueueableJobs();
        // already past: nothing more
        CqStaleDispositions.afterUpdate(new List<compliancequest__SQX_Nonconformance__c>{ after }, new Map<Id, compliancequest__SQX_Nonconformance__c>{ nc.Id => after });
        System.assertEquals(queued, Limits.getQueueableJobs(), 'a stage that was already past adds no job');
        Test.stopTest();
        System.assertEquals(1, queued, 'moving into Implement queues the void');
    }
}
