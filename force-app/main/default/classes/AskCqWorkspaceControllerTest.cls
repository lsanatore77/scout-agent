/**
 * Tests for AskCqWorkspaceController, the PHR page: relevant records, review status, the checklist (draft, submit,
 * a single answer, accepting a CQ.AI suggestion). Data as PhrChecklistActionTest builds it.
 */
@IsTest
private class AskCqWorkspaceControllerTest {

    @TestSetup
    static void setup() {
        CqTestAccess.grant();   /* fresh orgs: see CqTestAccess */
        compliancequest__SQX_Part_Family__c fam = new compliancequest__SQX_Part_Family__c(Name = 'Workspace Family');
        insert fam;
        compliancequest__SQX_Part__c part = new compliancequest__SQX_Part__c(
            Name = 'Workspace Product', cqext__Title__c = 'Workspace Product', compliancequest__Part_Number__c = 'WS-OWN',
            compliancequest__Part_Family__c = fam.Id, compliancequest__Part_Type__c = 'Finished Product',
            compliancequest__Active__c = true, cqext__Part_Definition__c = 'Individual');
        insert part;
        compliancequest__SQX_Complaint__c c = new compliancequest__SQX_Complaint__c(
            compliancequest__Complaint_Title__c = 'Workspace complaint', compliancequest__Description__c = 'Workspace complaint description',
            compliancequest__SQX_Part__c = part.Id, compliancequest__Country_of_Origin__c = 'US',
            compliancequest__Aware_Date__c = Date.today(), compliancequest__Occurrence_Date__c = Date.today(),
            compliancequest__Reported_Date__c = Date.today(), compliancequest__Lot_Number__c = 'LOT-WS');
        insert c;
        compliancequest__SQX_Product_History_Review__c phr = new compliancequest__SQX_Product_History_Review__c(
            compliancequest__SQX_Complaint__c = c.Id, compliancequest__Completed_By__c = 'Tester');
        insert phr;
        insert new List<compliancequest__SQX_Product_History_Answer__c>{
            answer(phr.Id, 'Was there a high scrap rate?'),
            answer(phr.Id, 'Is the label legible?')
        };
    }

    static compliancequest__SQX_Product_History_Answer__c answer(Id phrId, String q) {
        return new compliancequest__SQX_Product_History_Answer__c(compliancequest__SQX_Product_History_Review__c = phrId, compliancequest__Question__c = q);
    }

    static Id phrId() { return [SELECT Id FROM compliancequest__SQX_Product_History_Review__c LIMIT 1].Id; }

    static List<compliancequest__SQX_Product_History_Answer__c> answers() {
        return [SELECT Id, compliancequest__Question__c, compliancequest__Answer__c, compliancequest__Notes__c
                FROM compliancequest__SQX_Product_History_Answer__c ORDER BY Name];   // inserted in this order; Question is long text and cannot be sorted
    }

    @IsTest
    static void statusShowsTheReviewAndItsComplaint() {
        AskCqWorkspaceController.StepStatus st = AskCqWorkspaceController.getStatus(phrId());
        System.assertNotEquals(null, st.complaintId);
        System.assertEquals('LOT-WS', st.lotNumber);
        System.assertEquals('Workspace Product', st.partName);
        System.assertEquals(2, st.questionsTotal);
        System.assertEquals(0, st.questionsAnswered);
        System.assertEquals(0, st.recordsAdded);
        System.assertEquals(false, st.summarySaved);
    }

    @IsTest
    static void theChecklistListsEveryQuestionWithAnswersToPick() {
        List<AskCqWorkspaceController.Question> qs = AskCqWorkspaceController.getChecklist(phrId());
        System.assertEquals(2, qs.size());
        for (AskCqWorkspaceController.Question q : qs) {
            System.assertEquals(false, q.answered);
            System.assert(!q.options.isEmpty(), 'every question has answers to pick from');
        }
    }

    @IsTest
    static void aDraftIsKeptAndShownUntilSubmitted() {
        List<compliancequest__SQX_Product_History_Answer__c> ans = answers();
        AskCqWorkspaceController.saveDraft(phrId(), JSON.serialize(new Map<String, Object>{ ans[0].Id => 'No' }));
        Boolean shown = false;
        for (AskCqWorkspaceController.Question q : AskCqWorkspaceController.getChecklist(phrId())) {
            if (q.id == ans[0].Id) { shown = q.draftAnswer == 'No'; }
        }
        System.assert(shown, 'the draft answer comes back');
        AskCqWorkspaceController.saveDraft(phrId(), '{}');
        System.assertEquals(null, [SELECT Checklist_Draft__c FROM compliancequest__SQX_Product_History_Review__c WHERE Id = :phrId()].Checklist_Draft__c);
    }

    @IsTest
    static void submitNeedsEveryAnswerThenSavesThemAndClearsTheDraft() {
        List<compliancequest__SQX_Product_History_Answer__c> ans = answers();
        AskCqWorkspaceController.AnswerRow one = new AskCqWorkspaceController.AnswerRow();
        one.id = ans[0].Id; one.answer = 'Yes'; one.suggested = false;
        try {
            AskCqWorkspaceController.saveChecklist(phrId(), JSON.serialize(new List<Object>{ one }));
            System.assert(false, 'one question was left blank');
        } catch (AuraHandledException e) {
            System.assert(true);
        }
        AskCqWorkspaceController.AnswerRow two = new AskCqWorkspaceController.AnswerRow();
        two.id = ans[1].Id; two.answer = 'No'; two.suggested = true; two.basis = 'No nonconformances';
        AskCqWorkspaceController.saveDraft(phrId(), JSON.serialize(new Map<String, Object>{ ans[0].Id => 'Yes' }));
        AskCqWorkspaceController.saveChecklist(phrId(), JSON.serialize(new List<Object>{ one, two }));
        List<compliancequest__SQX_Product_History_Answer__c> after = answers();
        System.assertEquals('Yes', after[0].compliancequest__Answer__c);
        System.assertEquals('No', after[1].compliancequest__Answer__c);
        System.assert(after[1].compliancequest__Notes__c.startsWith(PhrChecklistAction.CQ_MARK), 'a suggested answer keeps its stamp');
        System.assertEquals(null, [SELECT Checklist_Draft__c FROM compliancequest__SQX_Product_History_Review__c WHERE Id = :phrId()].Checklist_Draft__c);
    }

    @IsTest
    static void changingAnAcceptedSuggestionMakesItThePersonsOwn() {
        Id a = answers()[0].Id;
        AskCqWorkspaceController.acceptSuggestion(a, 'No', 'The rate is 0');
        System.assert([SELECT compliancequest__Notes__c FROM compliancequest__SQX_Product_History_Answer__c WHERE Id = :a].compliancequest__Notes__c.startsWith(PhrChecklistAction.CQ_MARK));
        AskCqWorkspaceController.saveAnswer(a, 'Yes');
        compliancequest__SQX_Product_History_Answer__c after = [SELECT compliancequest__Answer__c, compliancequest__Notes__c FROM compliancequest__SQX_Product_History_Answer__c WHERE Id = :a];
        System.assertEquals('Yes', after.compliancequest__Answer__c);
        System.assert(!after.compliancequest__Notes__c.startsWith(PhrChecklistAction.CQ_MARK), 'the stamp comes off');
    }

    @IsTest
    static void theRelevantRecordsPackageLoads() {
        AskCqWorkspaceController.PackageData p = AskCqWorkspaceController.getPackage(phrId());
        System.assertNotEquals(null, p);
        if (p.success) { System.assertNotEquals(null, p.rows); }
    }
}
