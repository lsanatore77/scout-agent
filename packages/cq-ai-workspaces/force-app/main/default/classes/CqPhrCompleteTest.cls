@IsTest
private class CqPhrCompleteTest {
    @IsTest
    static void blockerNamesWhatIsMissing() {
        compliancequest__SQX_Product_History_Review__c p = new compliancequest__SQX_Product_History_Review__c(
            compliancequest__Pending_PHR_Checklist_Count__c = 2, compliancequest__Product_History_Review_Summary__c = 'Done');
        System.assertEquals('2 checklist items are still pending.', CqPhrComplete.blockerOf(p));
        p.compliancequest__Pending_PHR_Checklist_Count__c = 1;
        System.assertEquals('1 checklist item is still pending.', CqPhrComplete.blockerOf(p));
        p.compliancequest__Pending_PHR_Checklist_Count__c = 0;
        p.compliancequest__Product_History_Review_Summary__c = ' ';
        System.assertEquals('The PHR Summary is not written.', CqPhrComplete.blockerOf(p));
        p.compliancequest__Product_History_Review_Summary__c = 'Done';
        System.assertEquals(null, CqPhrComplete.blockerOf(p));
    }
}
