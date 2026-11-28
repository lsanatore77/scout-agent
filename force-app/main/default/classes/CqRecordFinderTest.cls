@IsTest
private class CqRecordFinderTest {
    static compliancequest__SQX_Nonconformance__c make() {
        compliancequest__SQX_Part_Family__c fam = new compliancequest__SQX_Part_Family__c(Name = 'Finder Family');
        insert fam;
        compliancequest__SQX_Part__c p = new compliancequest__SQX_Part__c(Name = 'Finder Part', cqext__Title__c = 'Finder Part',
            compliancequest__Part_Number__c = 'FINDER-1', compliancequest__Part_Family__c = fam.Id,
            compliancequest__Part_Type__c = 'Finished Product', compliancequest__Active__c = true, cqext__Part_Definition__c = 'Individual');
        insert p;
        compliancequest__SQX_Nonconformance__c n = new compliancequest__SQX_Nonconformance__c(compliancequest__NC_Title__c = 'Finder seal open',
            compliancequest__Type__c = 'Internal', compliancequest__Type_Of_Issue__c = 'Product', compliancequest__Description__c = 'Finder seal open',
            compliancequest__SQX_Part__c = p.Id, compliancequest__Lot_Number__c = 'FND-LOT-77', compliancequest__Occurrence_Date__c = Date.today());
        insert n;
        return [SELECT Id, Name, compliancequest__Record_Stage__c FROM compliancequest__SQX_Nonconformance__c WHERE Id = :n.Id];
    }

    @IsTest
    static void allFindsByLotPartTitleAndNumber() {
        compliancequest__SQX_Nonconformance__c n = make();
        for (String term : new List<String>{ 'FND-LOT-77', 'finder-1', 'seal open', n.Name }) {
            CqRecordFinder.Result r = CqRecordFinder.find('all', term, null, null, null);
            Boolean found = false;
            for (CqRecordFinder.Row row : r.rows) { if (row.id == n.Id) { found = true; System.assertEquals('nc', row.kind); } }
            System.assert(found, 'found by ' + term);
            System.assertEquals('all', r.kinds[0].value, 'All comes first on the picker');
            System.assert(r.stages.isEmpty(), 'no stage filter on All');
        }
        System.assertEquals(0, CqRecordFinder.find('all', 'NO-SUCH-THING-123', null, null, null).total);
    }

    @IsTest
    static void pickingATypeAddsItsStages() {
        compliancequest__SQX_Nonconformance__c n = make();
        CqRecordFinder.Result r = CqRecordFinder.find('nc', 'FND-LOT-77', 'me', 30, null);
        System.assertEquals(1, r.total);
        System.assertEquals('FND-LOT-77', r.rows[0].lot);
        System.assertEquals('FINDER-1', r.rows[0].part);
        System.assert(!r.stages.isEmpty(), 'the NC stages to filter by');
        // its own stage keeps it; another stage leaves it out
        System.assertEquals(1, CqRecordFinder.find('nc', 'FND-LOT-77', null, null, n.compliancequest__Record_Stage__c).total);
        System.assertEquals(0, CqRecordFinder.find('nc', 'FND-LOT-77', null, null, 'Closed').total);
        // the other types still show their counts
        Integer kinds = CqRecordFinder.find('nc', null, null, null, null).kinds.size();
        System.assertEquals(CqRecordFinder.KINDS.size() + 1, kinds);
    }
}
