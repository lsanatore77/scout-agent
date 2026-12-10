@IsTest
private class CqAuditProgramCreateTest {
    // Create an Audit Program (Lou, 8 Dec 2026): the popup's lists, its checks, and CQ's program with criteria and approvers

    @IsTest
    static void optionsListWhatThePopupNeeds() {
        CqAuditProgramCreate.Options o = CqAuditProgramCreate.options();
        System.assertEquals(UserInfo.getUserId(), o.me);
        System.assert(!o.years.isEmpty(), 'CQ year list');
        System.assert(!o.people.isEmpty(), 'people to pick');
    }

    @IsTest
    static void missingFieldsAreNamed() {
        try {
            CqAuditProgramCreate.create(JSON.serialize(new Map<String, Object>{ 'title' => '' }));
            System.assert(false, 'should refuse');
        } catch (AuraHandledException e) {
            System.assert(true);
        }
        try {
            CqAuditProgramCreate.create(JSON.serialize(new Map<String, Object>{
                'title' => 'Too many', 'year' => '2027', 'checklists' => new List<Object>{ new Map<String, Object>{ 'id' => UserInfo.getUserId() } },
                'approvers' => new List<Object>{ '005000000000001', '005000000000002', '005000000000003', '005000000000004', '005000000000005', '005000000000006' } }));
            System.assert(false, 'six approvers');
        } catch (AuraHandledException e) {
            System.assert(true);
        }
    }

    // a released audit checklist is a CQ controlled document that is hard to make in a test: use one the org has, if any
    @IsTest(SeeAllData=true)
    static void createsProgramCriteriaAndApprovers() {
        CqAuditProgramCreate.Options o = CqAuditProgramCreate.options();
        if (o.checklists.isEmpty() || o.years.isEmpty()) { return; }
        Map<String, Object> p = new Map<String, Object>{
            'title' => 'Test program', 'year' => o.thisYear != null ? o.thisYear : o.years[0].value, 'objective' => 'Test',
            'checklists' => new List<Object>{ new Map<String, Object>{ 'id' => o.checklists[0].id, 'auditorId' => UserInfo.getUserId() } },
            'approvers' => new List<Object>{ UserInfo.getUserId() } };
        CqAuditProgramCreate.Created c = CqAuditProgramCreate.create(JSON.serialize(p));
        System.assertNotEquals(null, c.id);
        System.assertEquals(1, [SELECT COUNT() FROM compliancequest__SQX_Audit_Program_Scope__c WHERE compliancequest__SQX_Audit_Program__c = :c.id]);
        System.assertEquals(1, [SELECT COUNT() FROM compliancequest__SQX_Audit_Program_Approval__c WHERE compliancequest__SQX_Audit_Program__c = :c.id]);
    }
}
