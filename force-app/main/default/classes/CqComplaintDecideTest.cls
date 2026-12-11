@isTest
private class CqComplaintDecideTest {
    @TestSetup
    static void setup() {
        CqTestAccess.grant();   /* fresh orgs: see CqTestAccess */
        compliancequest__SQX_Part_Family__c fam = new compliancequest__SQX_Part_Family__c(Name = 'CD Family');
        insert fam;
        compliancequest__SQX_Part__c part = new compliancequest__SQX_Part__c(Name = 'CD Part', cqext__Title__c = 'CD Part',
            compliancequest__Part_Number__c = 'CD-PART-001', compliancequest__Part_Family__c = fam.Id,
            compliancequest__Part_Type__c = 'Finished Product', compliancequest__Active__c = true, cqext__Part_Definition__c = 'Individual');
        insert part;
        insert new compliancequest__SQX_Complaint__c(compliancequest__Complaint_Title__c = 'Balloon slow to deflate',
            compliancequest__Description__c = 'Slow deflation after each inflation. No patient injury.', compliancequest__SQX_Part__c = part.Id,
            compliancequest__Country_of_Origin__c = 'US', compliancequest__Aware_Date__c = Date.today(),
            compliancequest__Occurrence_Date__c = Date.today(), compliancequest__Reported_Date__c = Date.today(), compliancequest__Lot_Number__c = 'CD-LOT-1');
    }
    static Id first() { return [SELECT Id FROM compliancequest__SQX_Complaint__c LIMIT 1].Id; }

    @isTest static void differsOnlyFromCqAisSuggestion() {
        CqComplaintWorkspace.View v = new CqComplaintWorkspace.View();
        v.suggestResolution = 'Complaint'; v.suggestType = 'Product Quality';
        System.assertEquals(false, CqComplaintDecide.differs(v, 'Complaint', 'Product Quality'));
        System.assertEquals(true, CqComplaintDecide.differs(v, 'Complaint', 'Adverse Event'));
        System.assertEquals(true, CqComplaintDecide.differs(v, 'Inquiry', null));
        v.suggestResolution = null;
        System.assertEquals(false, CqComplaintDecide.differs(v, 'Inquiry', null), 'no suggestion, nothing to differ from');
    }

    @isTest static void aDifferentChoiceNeedsAReasonAndIsKeptInTheAuditEntries() {
        Id id = first();
        Boolean refused = false;
        try { CqComplaintDecide.saveDecision(id, 'Inquiry', null, null, ' '); } catch (AuraHandledException e) { refused = true; }
        System.assert(refused, 'Inquiry differs from CQ.AI: a reason is needed');
        System.assertEquals(0, [SELECT COUNT() FROM Complaint_Audit__c]);
        CqComplaintDecide.saveDecision(id, 'Inquiry', null, null, 'The customer only asked a question.');
        CqComplaintDecide.saveDecision(id, 'Complaint', 'Product Quality', null, null);
        Integer changed = 0, accepted = 0, suggested = 0;
        for (Complaint_Audit__c r : [SELECT Action__c, Reason__c FROM Complaint_Audit__c WHERE Record_Id__c = :String.valueOf(id)]) {
            if (r.Action__c == CqComplaintAudit.CHANGED) { changed++; System.assertEquals('The customer only asked a question.', r.Reason__c); }
            if (r.Action__c == CqComplaintAudit.ACCEPTED) { accepted++; }
            if (r.Action__c == CqComplaintAudit.SUGGESTED) { suggested++; }
        }
        System.assertEquals(1, changed);
        System.assert(accepted >= 2, 'Resolution and Complaint Type were accepted the second time');
        System.assert(suggested >= 2);
    }

    @isTest static void anEntryCanNeverBeChanged() {
        Id id = first();
        Id s = CqComplaintAudit.suggest(id, 'COM-1', 'Resolution', 'Complaint', 'Complaint', null);
        Complaint_Audit__c row = [SELECT Id, Reason__c FROM Complaint_Audit__c WHERE Id = :s];
        row.Reason__c = 'rewritten';
        try { update row; System.assert(false, 'an update must be refused'); } catch (DmlException e) { System.assert(e.getMessage().contains('cannot be changed or deleted')); }
        try { delete row; System.assert(false, 'a delete must be refused'); } catch (DmlException e) { System.assert(e.getMessage().contains('cannot be changed or deleted')); }
    }
}
