@IsTest
private class CqPhrCompleteTest {
    /** A PHR with CQ's roll-up and summary set: the roll-up cannot be written, so the record is built from JSON. */
    static compliancequest__SQX_Product_History_Review__c phr(Integer pending, String summary) {
        return (compliancequest__SQX_Product_History_Review__c) JSON.deserialize(JSON.serialize(new Map<String, Object>{
            'compliancequest__Pending_PHR_Checklist_Count__c' => pending,
            'compliancequest__Product_History_Review_Summary__c' => summary }), compliancequest__SQX_Product_History_Review__c.class);
    }

    @IsTest
    static void blockerNamesWhatIsMissing() {
        System.assertEquals('2 checklist items are still pending.', CqPhrComplete.blockerOf(phr(2, 'Done')));
        System.assertEquals('1 checklist item is still pending.', CqPhrComplete.blockerOf(phr(1, 'Done')));
        System.assertEquals('The PHR Summary is not written.', CqPhrComplete.blockerOf(phr(0, ' ')));
        System.assertEquals(null, CqPhrComplete.blockerOf(phr(0, 'Done')));
    }
}
