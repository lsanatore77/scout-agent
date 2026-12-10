@IsTest
private class CqFieldActionAgentContextTest {

    @IsTest
    static void noRecord() {
        CqFieldActionAgentContext.Request req = new CqFieldActionAgentContext.Request();
        List<CqFieldActionAgentContext.Response> out = CqFieldActionAgentContext.run(new List<CqFieldActionAgentContext.Request>{ req });
        System.assert(out[0].facts.contains('No record was given'), out[0].facts);
    }

    @IsTest
    static void otherObject() {
        String facts = CqFieldActionAgentContext.factsFor(UserInfo.getUserId());
        System.assert(facts.contains('only reads those two'), facts);
    }

    @IsTest
    static void signalsStrongestFirst() {
        List<CqFieldActionReview.Sig> sigs = new List<CqFieldActionReview.Sig>();
        sigs.add(sig('A', 'Assess', false, 90));
        sigs.add(sig('B', 'Escalate', false, 7.4));
        sigs.add(sig('C', 'Escalate', false, 66.7));
        sigs.add(sig('D', 'Escalate', true, 2));
        List<CqFieldActionReview.Sig> out = CqFieldActionAgentContext.strongestFirst(sigs);
        System.assertEquals('D,C,B,A', out[0].name + ',' + out[1].name + ',' + out[2].name + ',' + out[3].name);
    }

    @IsTest
    static void aReviewAndTheFieldActionOpenedFromItAreRead() {
        compliancequest__SQX_Part_Family__c fam = new compliancequest__SQX_Part_Family__c(Name = 'Context Family');
        insert fam;
        compliancequest__SQX_Part__c part = new compliancequest__SQX_Part__c(
            Name = 'Context Part', cqext__Title__c = 'Context Part', compliancequest__Part_Number__c = 'CTX-PART-1',
            compliancequest__Part_Family__c = fam.Id, compliancequest__Part_Type__c = 'Finished Product',
            compliancequest__Active__c = true, cqext__Part_Definition__c = 'Individual');
        insert part;
        compliancequest__SQX_Nonconformance__c nc = new compliancequest__SQX_Nonconformance__c(
            compliancequest__NC_Title__c = 'Seal open', compliancequest__Type__c = 'Internal', compliancequest__Type_Of_Issue__c = 'Product',
            compliancequest__Description__c = 'Seal open on the pouch', compliancequest__SQX_Part__c = part.Id, compliancequest__Lot_Number__c = 'CTX-L1',
            compliancequest__Defective_Quantity__c = 2, compliancequest__Occurrence_Date__c = Date.today());
        insert nc;
        Field_Action__c fa = new Field_Action__c(Title__c = 'Context action', Part__c = part.Id, Lot_Numbers__c = 'CTX-L1');
        insert fa;
        Field_Action_Review__c review = new Field_Action_Review__c(Title__c = 'Context review', Reason_for_Review__c = 'Open seals',
            Nonconformance__c = nc.Id, Field_Action__c = fa.Id);
        insert review;

        Test.startTest();
        String fromReview = CqFieldActionAgentContext.factsFor(review.Id);
        String fromAction = CqFieldActionAgentContext.factsFor(fa.Id);
        Test.stopTest();
        System.assert(fromReview.contains('The field action opened from this review follows.'), fromReview);
        System.assert(String.isNotBlank(fromAction));
        System.assert(!fromAction.contains('only reads those two'), 'a field action is one of the two it reads');
    }

    static CqFieldActionReview.Sig sig(String name, String strength, Boolean thisLot, Decimal times) {
        CqFieldActionReview.Sig s = new CqFieldActionReview.Sig();
        s.name = name; s.strength = strength; s.thisLot = thisLot; s.times = times;
        return s;
    }
}
