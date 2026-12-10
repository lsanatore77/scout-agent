@IsTest
private class CqNcAuditTest {
    static Id makeNc() {
        compliancequest__SQX_Part_Family__c fam = new compliancequest__SQX_Part_Family__c(Name = 'Audit Family');
        insert fam;
        compliancequest__SQX_Part__c part = new compliancequest__SQX_Part__c(
            Name = 'Audit Part', cqext__Title__c = 'Audit Part', compliancequest__Part_Number__c = 'AUD-PART-1',
            compliancequest__Part_Family__c = fam.Id, compliancequest__Part_Type__c = 'Finished Product',
            compliancequest__Active__c = true, cqext__Part_Definition__c = 'Individual');
        insert part;
        compliancequest__SQX_Nonconformance__c nc = new compliancequest__SQX_Nonconformance__c(
            compliancequest__NC_Title__c = 'Seal open', compliancequest__Type__c = 'Internal', compliancequest__Type_Of_Issue__c = 'Product',
            compliancequest__Description__c = 'Seal open', compliancequest__SQX_Part__c = part.Id, compliancequest__Lot_Number__c = 'AUD-LOT-1',
            compliancequest__Defective_Quantity__c = 3, compliancequest__Occurrence_Date__c = Date.today());
        insert nc;
        return nc.Id;
    }

    @IsTest
    static void aSuggestionIsKeptOnceAndItsDecisionPointsToIt() {
        Id ncId = makeNc();
        Id a = CqNcAudit.suggest(ncId, 'NC-1', 'Triage Risk', 'High', 'High (score 20 of 25)', new List<String>{ 'Severity: 4', 'Likelihood: 5' }, null);
        Id b = CqNcAudit.suggest(ncId, 'NC-1', 'Triage Risk', 'High', 'High (score 20 of 25)', null, null);
        System.assertNotEquals(null, a);
        System.assertEquals(a, b, 'the same suggestion is not written twice');
        CqNcAudit.decide(ncId, 'NC-1', 'Triage Risk', a, 'High', 'Medium', 'The lot was already contained.');
        CqNcAudit.decide(ncId, 'NC-1', 'Triage Path', null, 'Investigate', 'Investigate', 'ignored: same as CQ.AI');

        List<NC_Audit__c> rows = [SELECT Action__c, Suggestion__c, Reason__c FROM NC_Audit__c WHERE Record_Id__c = :String.valueOf(ncId) ORDER BY CreatedDate, Name];
        System.assertEquals(3, rows.size());
        System.assertEquals(CqNcAudit.CHANGED, rows[1].Action__c);
        System.assertEquals(a, rows[1].Suggestion__c);
        System.assertEquals('The lot was already contained.', rows[1].Reason__c);
        System.assertEquals(CqNcAudit.ACCEPTED, rows[2].Action__c);
        System.assertEquals(null, rows[2].Reason__c, 'a reason is kept only when the person chose differently');
    }

    @IsTest
    static void aChangedSuggestionIsWrittenAgainAndTheOldOneIsReplaced() {
        Id ncId = makeNc();
        CqNcAudit.suggest(ncId, 'NC-1', 'Triage Risk', 'Low', 'Low (score 4 of 25)', null, null);
        CqNcAudit.suggest(ncId, 'NC-1', 'Triage Risk', 'High', 'High (score 20 of 25)', null, null);
        System.assertEquals(2, [SELECT COUNT() FROM NC_Audit__c WHERE Record_Id__c = :String.valueOf(ncId) AND Action__c = :CqNcAudit.SUGGESTED]);
        CqAuditTrail.Trail t = CqAuditTrail.get(ncId);
        Set<String> results = new Set<String>();
        for (CqAuditTrail.Entry e : t.entries) { results.add(e.result); }
        System.assert(results.contains('Replaced'), String.valueOf(results));
        System.assert(results.contains('Not Answered Yet'), String.valueOf(results));
    }

    @IsTest
    static void theTrailShowsSuggestionsDecisionsChangesAndSignatures() {
        Id ncId = makeNc();
        Id s = CqNcAudit.suggest(ncId, 'NC-1', 'Triage Path', 'Investigate', 'Investigate', new List<String>{ 'Risk is High' }, null);
        CqNcAudit.decide(ncId, 'NC-1', 'Triage Path', s, 'Investigate', 'Log Only', 'Contained and understood.');
        insert new compliancequest__SQX_NC_Record_Activity__c(compliancequest__SQX_Nonconformance__c = ncId,
            compliancequest__Activity_Code2__c = 'completedisposition', compliancequest__Type_of_Activity__c = 'E-Signature',
            compliancequest__Purpose_Of_Signature__c = 'Completing the disposition', compliancequest__Comment_Long__c = 'Signed for: lot 1.',
            compliancequest__Modified_By__c = 'Test User (test@example.com) · Password (CQ)');

        CqAuditTrail.Trail t = CqAuditTrail.get(ncId);
        Integer suggestions = 0, changedDecisions = 0, signatures = 0;
        for (CqAuditTrail.Entry e : t.entries) {
            if (e.kind == 'suggestion') { suggestions++; System.assertEquals('Changed', e.result); }
            if (e.kind == 'decision' && e.changed) { changedDecisions++; System.assertEquals('Contained and understood.', e.reason); }
            if (e.kind == 'signature') { signatures++; }
        }
        System.assertEquals(1, suggestions, 'CQ.AI Suggestions filter');
        System.assertEquals(1, changedDecisions, 'Changed From CQ.AI filter');
        System.assertEquals(1, signatures, 'Signatures filter, in the timeline');
        System.assertEquals(1, t.signatures.size(), 'Signatures filter, its own list');
        System.assertEquals('Completing the disposition', t.signatures[0].meaning);
    }

    @IsTest
    static void anEntryCanNeverBeChangedOrDeleted() {
        Id ncId = makeNc();
        Id s = CqNcAudit.suggest(ncId, 'NC-1', 'Triage Risk', 'High', 'High', null, null);
        NC_Audit__c row = [SELECT Id, Reason__c FROM NC_Audit__c WHERE Id = :s];
        row.Reason__c = 'rewritten';
        try { update row; System.assert(false, 'an update must be refused'); } catch (DmlException e) { System.assert(e.getMessage().contains('cannot be changed or deleted'), e.getMessage()); }
        try { delete row; System.assert(false, 'a delete must be refused'); } catch (DmlException e) { System.assert(e.getMessage().contains('cannot be changed or deleted'), e.getMessage()); }
    }

    @IsTest
    static void loggingNeverBlocksTheWork() {
        CqNcAudit.enabled = false;
        System.assertEquals(null, CqNcAudit.suggest(makeNc(), 'NC-1', 'Triage Risk', 'High', 'High', null, null));
        CqNcAudit.enabled = true;
        CqNcAudit.triage(null, 'High', true);   // nothing to read: swallowed
        System.assertEquals(0, [SELECT COUNT() FROM NC_Audit__c]);
    }
}
