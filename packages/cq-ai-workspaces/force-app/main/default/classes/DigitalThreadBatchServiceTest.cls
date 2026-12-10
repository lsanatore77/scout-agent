/**
 * Tests for DigitalThreadBatchService, brought into the CQ.AI Workspaces package on 10 Dec 2026 (Field Action Scope uses
 * its trace chain). A batch with no steps, measurements or parts list still gives a full answer: the product row, empty
 * lists and zero counts.
 */
@IsTest
private class DigitalThreadBatchServiceTest {

    static cqext__CQEBR_Batch__c batch() {
        compliancequest__SQX_Part_Family__c fam = new compliancequest__SQX_Part_Family__c(Name = 'DT Family');
        insert fam;
        compliancequest__SQX_Part__c part = new compliancequest__SQX_Part__c(Name = 'DT Part', cqext__Title__c = 'DT Part',
            compliancequest__Part_Number__c = 'DT-PART-1', compliancequest__Part_Family__c = fam.Id,
            compliancequest__Part_Type__c = 'Finished Product', compliancequest__Active__c = true, cqext__Part_Definition__c = 'Individual');
        insert part;
        // CQ's batch record rules: a batch needs a title, a process and its master batch record
        compliancequest__SQX_Standard_Service__c process = new compliancequest__SQX_Standard_Service__c(Name = 'DT Process');
        insert process;
        cqext__CQEBR_Master_Batch__c master = new cqext__CQEBR_Master_Batch__c(cqext__Master_Batch_Title__c = 'DT Master',
            cqext__CQEBR_Part__c = part.Id, cqext__CQEBR_Process__c = process.Id);
        insert master;
        cqext__CQEBR_Batch__c b = new cqext__CQEBR_Batch__c(cqext__Batch_Title__c = 'DT Batch', cqext__CQEBR_Part__c = part.Id, cqext__Quantity__c = 10,
            cqext__Part_Revision__c = 'A', cqext__CQEBR_Master_Batch__c = master.Id, cqext__CQEBR_Process__c = process.Id);
        insert b;
        return b;
    }

    @IsTest
    static void aBatchWithNothingRecordedGivesTheProductAndZeroCounts() {
        cqext__CQEBR_Batch__c b = batch();
        Test.startTest();
        Map<String, Object> chain = DigitalThreadBatchService.getTraceChain(String.valueOf(b.Id));
        Map<String, Object> review = DigitalThreadBatchService.getBatchReview(String.valueOf(b.Id));
        Map<String, Object> genealogy = DigitalThreadBatchService.getGenealogy(String.valueOf(b.Id));
        Test.stopTest();

        List<Object> rows = (List<Object>) chain.get('rows');
        System.assertEquals(1, rows.size(), 'only the product row: no parts list');
        Map<String, Object> root = (Map<String, Object>) rows[0];
        System.assertEquals(0, root.get('level'));
        System.assertEquals('DT-PART-1', root.get('partNumber'));
        Map<String, Object> parts = (Map<String, Object>) chain.get('parts');
        System.assertEquals(0, parts.get('total'));

        Map<String, Object> summary = (Map<String, Object>) review.get('summary');
        System.assertEquals(0, summary.get('stepsTotal'));
        System.assertEquals(false, summary.get('releaseReady'), 'a batch with no steps is not ready to release');
        System.assertEquals(0, ((List<Object>) review.get('equipment')).size());
        System.assertNotEquals(null, genealogy.get('events'));
    }

    @IsTest
    static void aBatchCanBeNamedByItsNumber() {
        cqext__CQEBR_Batch__c b = batch();
        String name = [SELECT Name FROM cqext__CQEBR_Batch__c WHERE Id = :b.Id].Name;
        Map<String, Object> chain = DigitalThreadBatchService.getTraceChain(name);
        System.assertEquals(b.Id, ((Map<String, Object>) chain.get('batch')).get('id'));
    }

    @IsTest
    static void noBatchOrAnUnknownOneSaysSo() {
        for (String bad : new List<String>{ null, '  ', 'NO-SUCH-BATCH' }) {
            try {
                DigitalThreadBatchService.getTraceChain(bad);
                System.assert(false, 'expected an error for ' + bad);
            } catch (AuraHandledException e) {
                System.assert(true);
            }
        }
    }
}
