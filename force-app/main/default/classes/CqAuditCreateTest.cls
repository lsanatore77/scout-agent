/** CqAuditCreate: the options for New Audit, and the checks before an audit is made. */
@IsTest
private class CqAuditCreateTest {

    static Map<String, Object> full() {
        Contact auditee = new Contact(LastName = 'Auditee');
        insert auditee;
        String me = UserInfo.getUserId();
        return new Map<String, Object>{
            'type' => 'Internal', 'title' => 'Line 3 process audit', 'category' => 'Process', 'division' => 'Corporate',
            'leadAuditorId' => me, 'auditeeContactId' => auditee.Id, 'format' => 'On-site',
            'startDate' => String.valueOf(Date.today()), 'endDate' => String.valueOf(Date.today().addDays(2)),
            'checklists' => new List<Object>{ new Map<String, Object>{ 'id' => me, 'auditorId' => me } } };
    }

    static String refusal(Map<String, Object> p) {
        try { CqAuditCreate.create(JSON.serialize(p)); } catch (AuraHandledException e) { return e.getMessage(); }
        return null;
    }

    @IsTest
    static void theOptionsAreRead() {
        CqAuditCreate.Options o = CqAuditCreate.options();
        System.assertEquals(UserInfo.getUserId(), o.me);
        System.assertNotEquals(null, o.programs);
        System.assertNotEquals(null, o.categories);
    }

    @IsTest
    static void whatIsMissingIsNamed() {
        String m = refusal(new Map<String, Object>{ 'type' => 'Supplier' });
        System.assertNotEquals(null, m, 'an empty audit is refused');
        Map<String, Object> p = full();
        p.put('checklists', new List<Object>{ new Map<String, Object>{ 'id' => UserInfo.getUserId() } });
        System.assertNotEquals(null, refusal(p), 'every checklist needs an auditor');
    }

    @IsTest
    static void theEndCannotComeBeforeTheStart() {
        Map<String, Object> p = full();
        p.put('endDate', String.valueOf(Date.today().addDays(-3)));
        System.assertNotEquals(null, refusal(p));
    }

    @IsTest
    static void aProgramTakesOnlyItsOwnChecklists() {
        Map<String, Object> p = full();
        p.put('programId', UserInfo.getUserId());   // no scope rows: nothing is allowed
        System.assertNotEquals(null, refusal(p));
    }

    @IsTest
    static void aFilledInAuditIsMadeOrRefusedWithCqsReason() {
        // Whether CQ accepts the audit depends on the org's audit setup; either way nothing half-made is left behind.
        for (String type : new List<String>{ 'Internal', 'Supplier' }) {
            Map<String, Object> p = full();
            p.put('type', type);
            p.put('supplierId', UserInfo.getUserId());
            p.put('supplierLocation', 'Plant 2');
            try {
                CqAuditCreate.Created c = CqAuditCreate.create(JSON.serialize(p));
                System.assertNotEquals(null, c.id);
            } catch (AuraHandledException e) {
                System.assertEquals(0, [SELECT COUNT() FROM Audit_Checklist_Assignment__c], 'rolled back');
            }
        }
    }
}
