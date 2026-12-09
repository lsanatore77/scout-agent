@IsTest
private class CqDecisionTreeTest {
    // The decision tree step in the complaint workspace (Lou, 8 Dec 2026). CQ adds steps from its templates, so these tests
    // check the rules that do not need a real step: CQ.AI's suggestions, and that only decision tree steps are run here.

    static Id complaint(String title, String description) {
        compliancequest__SQX_Part_Family__c fam = new compliancequest__SQX_Part_Family__c(Name = 'DT Family');
        insert fam;
        compliancequest__SQX_Part__c part = new compliancequest__SQX_Part__c(Name = 'DT Part', cqext__Title__c = 'DT Part',
            compliancequest__Part_Number__c = 'DT-PART-001', compliancequest__Part_Family__c = fam.Id,
            compliancequest__Part_Type__c = 'Finished Product', compliancequest__Active__c = true, cqext__Part_Definition__c = 'Individual');
        insert part;
        compliancequest__SQX_Complaint__c c = new compliancequest__SQX_Complaint__c(compliancequest__Complaint_Title__c = title,
            compliancequest__Description__c = description, compliancequest__SQX_Part__c = part.Id, compliancequest__Country_of_Origin__c = 'US',
            compliancequest__Aware_Date__c = Date.today(), compliancequest__Occurrence_Date__c = Date.today(), compliancequest__Reported_Date__c = Date.today());
        insert c;
        return c.Id;
    }

    static CqDecisionTree.Tree tree(Id complaintId) {
        CqDecisionTree.Tree t = new CqDecisionTree.Tree();
        t.complaintId = complaintId;
        for (String text : new List<String>{ 'Did the device cause or contribute to a death or serious injury?', 'Did the device malfunction?',
                'Would the malfunction be likely to cause or contribute to a death or serious injury if it were to recur?' }) {
            CqDecisionTree.Question q = new CqDecisionTree.Question();
            q.text = text; q.isOptions = true;
            for (String v : new List<String>{ 'Yes', 'No' }) { CqDecisionTree.Option o = new CqDecisionTree.Option(); o.value = v; q.options.add(o); }
            t.questions.add(q);
        }
        return t;
    }

    @IsTest
    static void aCrackedConnectorWithNoInjuryIsSuggestedNotReportable() {
        CqDecisionTree.Tree t = tree(complaint('Connector cracked', 'The connector was cracked on arrival. No injury.'));
        CqDecisionTree.suggest(t);
        System.assertEquals('No', t.questions[0].suggest, 'no injury reported');
        System.assertEquals('No', t.questions[2].suggest, 'nobody was hurt');
        System.assertNotEquals(null, t.questions[0].suggestWhy);
    }

    @IsTest
    static void anInjuryIsSuggestedYes() {
        CqDecisionTree.Tree t = tree(complaint('Burn from heater', 'The patient was injured by a burn from the warming pad.'));
        CqDecisionTree.suggest(t);
        System.assertEquals('Yes', t.questions[0].suggest);
        System.assertEquals('Yes', t.questions[2].suggest);
    }

    @IsTest
    static void anUnknownStepIsRefused() {
        try { CqDecisionTree.load(complaint('x', 'y')); System.assert(false, 'not a step'); }
        catch (Exception e) { System.assert(true); }
    }
}
