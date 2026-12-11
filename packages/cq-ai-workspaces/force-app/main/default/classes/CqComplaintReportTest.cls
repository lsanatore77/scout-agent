@IsTest
private class CqComplaintReportTest {
    @TestSetup static void access() { CqTestAccess.grant(); }   /* fresh orgs: see CqTestAccess */

    static String country() {
        List<CqComplaintReport.Option> cs = CqComplaintReport.options().countries;
        return cs.isEmpty() ? null : cs[0].value;
    }
    static List<Map<String, Object>> answers(String a) {
        List<Map<String, Object>> out = new List<Map<String, Object>>();
        for (CqComplaintReport.Question q : CqComplaintReport.questions()) { out.add(new Map<String, Object>{ 'key' => q.key, 'answer' => a }); }
        return out;
    }

    @IsTest
    static void optionsListTheQuestions() {
        CqComplaintReport.Options o = CqComplaintReport.options();
        System.assert(o.questions.size() >= 1, 'the setup list has questions');
        System.assert(!o.countries.isEmpty(), 'countries come from CQ');
    }

    @IsTest
    static void createSavesTheComplaintAndItsAnswers() {
        Account a = new Account(Name = 'Popup Test Hospital');
        insert a;
        Contact ct = new Contact(LastName = 'Price', FirstName = 'Dana', AccountId = a.Id);
        insert ct;
        Date d = Date.today();
        Map<String, Object> r = new Map<String, Object>{
            'description' => 'Cracked connectors on lot LT-2026-01.', 'asReported' => 'cracked connectors LT-2026-01',
            'title' => 'Cracked connectors', 'lot' => 'LT-2026-01', 'quantity' => 3, 'accountId' => a.Id, 'contactId' => ct.Id,
            'occurrence' => String.valueOf(d), 'aware' => String.valueOf(d), 'reported' => String.valueOf(d),
            'country' => country(), 'answers' => answers('No') };
        CqComplaintReport.Created c = CqComplaintReport.create(JSON.serialize(r));
        System.assertNotEquals(null, c.id);
        Integer n = CqComplaintReport.questions().size();
        System.assertEquals(n, [SELECT COUNT() FROM Complaint_Question_Answer__c WHERE Complaint__c = :c.id AND Answer__c = 'No' AND Source__c = 'Person']);

        // the same lot shows as a possible duplicate, and Merge adds a report to it
        List<CqComplaintReport.Dup> dups = CqComplaintReport.duplicates('Another one on LT-2026-01', null);
        System.assertEquals(1, dups.size());
        CqComplaintReport.Created m = CqComplaintReport.addToExisting(c.id, 'One more case');
        System.assertEquals(c.id, m.id);
        System.assertEquals(1, CqComplaintReport.contacts(a.Id).size());
    }

    @IsTest
    static void createNeedsEveryAnswer() {
        if (CqComplaintReport.questions().isEmpty()) { return; }
        Map<String, Object> r = new Map<String, Object>{ 'description' => 'x', 'country' => country(), 'answers' => new List<Object>() };
        try {
            CqComplaintReport.create(JSON.serialize(r));
            System.assert(false, 'should need answers');
        } catch (AuraHandledException e) {
            System.assert(true);
        }
    }

    @IsTest
    static void fillInReadsCqAi() {
        Account a = new Account(Name = 'MedLine Popup Supply', BillingCountry = 'United States');
        insert a;
        CqComplaintReport.mockFill = '{"TITLE":"Cracked luer connectors at receipt","UNITS AFFECTED":"14","CUSTOMER":"MedLine Popup Supply",'
            + '"OCCURRENCE DATE":"2026-12-01","AWARE DATE":"2026-12-03","REQUESTED ACTION":"a replacement and a credit"}';
        CqComplaintReport.Fill f = CqComplaintReport.fillIn('MedLine Popup Supply called. 14 units cracked.');
        System.assertEquals(true, f.cqai);
        System.assertEquals(14, f.quantity);
        System.assertEquals(a.Id, f.accountId);
        System.assertEquals('Cracked luer connectors at receipt', f.title);
        System.assert(f.aware <= Date.today() && f.occurrence <= f.aware);
    }

    @IsTest
    static void helpers() {
        System.assertEquals(Date.newInstance(2026, 12, 3), CqComplaintReport.toDate('2026-12-03'));
        System.assertEquals(Date.newInstance(2026, 12, 3), CqComplaintReport.toDate('12/3/2026'));
        System.assertEquals(null, CqComplaintReport.toDate('soon'));
        System.assertEquals('Hello world', CqComplaintReport.titleOf(null, 'hello world. More.'));
        System.assert(CqComplaintReport.lotTokens('lot AB-123 and 45').contains('AB-123'));
    }
}
