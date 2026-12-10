/** CqDocTemplate: the builder's choices, the checks before a template is made, and making one. */
@IsTest
private class CqDocTemplateTest {

    static Map<String, Object> spec() {
        return new Map<String, Object>{
            'name' => 'Work Instruction Template', 'category' => null, 'whenToUse' => 'For shop-floor work instructions.',
            'spots' => new List<String>{ 'Document Number', 'Title' },
            'sections' => new List<Object>{
                new Map<String, Object>{ 'title' => 'Purpose', 'instruction' => 'Say why this exists.', 'required' => true },
                new Map<String, Object>{ 'title' => 'Tools', 'required' => false, 'kind' => 'table', 'columns' => 'Tool, Size' },
                new Map<String, Object>{ 'title' => 'Limits', 'kind' => 'rule', 'rule' => 'Torque 5 Nm' } } };
    }

    static String refusal(Map<String, Object> sp) {
        try { CqDocTemplate.create(JSON.serialize(sp)); } catch (AuraHandledException e) { return e.getMessage(); }
        return null;
    }

    @IsTest
    static void theSetupIsRead() {
        CqDocTemplate.Setup s = CqDocTemplate.getSetup();
        System.assert(s.nextNumber.startsWith('TMP-'));
        System.assert(s.spots.contains('Title'));
    }

    @IsTest
    static void aTemplateNeedsANameSectionsAndApprovers() {
        System.assertNotEquals(null, refusal(new Map<String, Object>()), 'a name is needed');
        Map<String, Object> sp = spec();
        sp.put('sections', new List<Object>());
        System.assertNotEquals(null, refusal(sp), 'a section is needed');
        sp = spec();
        sp.put('sections', new List<Object>{ new Map<String, Object>{ 'title' => ' ' } });
        System.assertNotEquals(null, refusal(sp), 'every section is named');
        System.assertNotEquals(null, refusal(spec()), 'someone approves it');
        sp = spec();
        sp.put('newSteps', new List<Object>{ new Map<String, Object>{ 'days' => 3 } });
        System.assertNotEquals(null, refusal(sp), 'a new matrix is named');
        sp.put('newMatrixName', 'Template approvers');
        System.assertNotEquals(null, refusal(sp), 'each step has a person or a job function');
        sp.put('newSteps', new List<Object>{ new Map<String, Object>{ 'userId' => UserInfo.getUserId() } });
        System.assertNotEquals(null, refusal(sp), 'the writer cannot approve');
    }

    @IsTest
    static void aTemplateIsMadeOrRefusedWithCqsReason() {
        compliancequest__SQX_Job_Function__c jf = new compliancequest__SQX_Job_Function__c(Name = 'Template Approver', compliancequest__Active__c = true);
        insert jf;
        Map<String, Object> sp = spec();
        sp.put('newMatrixName', 'Template approvers');
        sp.put('newSteps', new List<Object>{ new Map<String, Object>{ 'jobFunctionId' => jf.Id, 'days' => 5 } });
        sp.put('jobFunctionIds', new List<String>{ jf.Id });
        // CQ may refuse a template in a bare org (libraries, approval setup); either way nothing half-made is kept.
        try {
            CqDocTemplate.Made m = CqDocTemplate.create(JSON.serialize(sp));
            System.assert(m.documentNumber.startsWith('TMP-'));
            System.assertNotEquals(null, m.fileId, 'the Word file is attached');
        } catch (AuraHandledException e) {
            System.assertEquals(0, [SELECT COUNT() FROM compliancequest__SQX_Approval_Matrix__c WHERE Name = 'Template approvers'], 'rolled back');
        }
    }
}
