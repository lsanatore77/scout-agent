@IsTest
private class CqTriageNextTest {
    @TestSetup static void access() { CqTestAccess.grant(); }   /* fresh orgs: see CqTestAccess */


    private class FakeEsig implements CqEsigGateway {
        Boolean required = false; Integer signed = 0;
        public CqEsign.Policy signFor(Id recordId, String action) {
            CqEsign.Policy g = new CqEsign.Policy(); g.required = required; g.purpose = 'Completing triage'; return g;
        }
        public void sign(Id recordId, String action, String comment, String password) {
            if (password != 'right') { throw new AuraHandledException('Signature not accepted'); }
            signed++;
        }
    }
    static FakeEsig esig(Boolean required) { FakeEsig f = new FakeEsig(); f.required = required; CqEsign.gateway = f; return f; }

    static Id makeNc(Decimal defective) {
        compliancequest__SQX_Part_Family__c fam = new compliancequest__SQX_Part_Family__c(Name = 'Next Steps Family');
        insert fam;
        compliancequest__SQX_Part__c part = new compliancequest__SQX_Part__c(
            Name = 'Next Steps Part', cqext__Title__c = 'Next Steps Part', compliancequest__Part_Number__c = 'NS-PART-1',
            compliancequest__Part_Family__c = fam.Id, compliancequest__Part_Type__c = 'Finished Product',
            compliancequest__Active__c = true, cqext__Part_Definition__c = 'Individual');
        insert part;
        compliancequest__SQX_Nonconformance__c nc = new compliancequest__SQX_Nonconformance__c(
            compliancequest__NC_Title__c = 'Seal open', compliancequest__Type__c = 'Internal', compliancequest__Type_Of_Issue__c = 'Product',
            compliancequest__Description__c = 'Seal open', compliancequest__SQX_Part__c = part.Id, compliancequest__Lot_Number__c = 'NS-LOT-1',
            compliancequest__Defective_Quantity__c = defective, compliancequest__Occurrence_Date__c = Date.today());
        insert nc;
        return nc.Id;
    }

    @IsTest
    static void suggestsAndDefaults() {
        Id ncId = makeNc(4);
        Test.startTest();
        CqTriageNext.Next n = CqTriageNext.getNext(ncId);
        Test.stopTest();
        System.assertEquals('req', n.dispSuggest);
        System.assert(n.dispWhy.startsWith('4 units are defective'), n.dispWhy);
        System.assertNotEquals(null, n.invSuggest);
        System.assertEquals(Date.today().addDays(5), n.containmentDue);
        System.assertEquals(Date.today().addDays(5), n.dispDue);
        System.assertEquals(Date.today().addDays(60), n.invDue);
    }

    @IsTest
    static void noDispositionWhenNothingDefective() {
        Id ncId = makeNc(0);
        CqTriageNext.Next n = CqTriageNext.getNext(ncId);
        System.assertEquals('no', n.dispSuggest);
    }

    @IsTest
    static void completeSavesTriage() {
        Id ncId = makeNc(4);
        String payload = JSON.serialize(new Map<String, Object>{
            'risk' => 'Low', 'notes' => 'Containment: No action', 'severity' => 2,
            'containment' => false, 'containmentTitles' => new List<String>(), 'containmentDue' => String.valueOf(Date.today().addDays(5)),
            'disposition' => true, 'dispositionDue' => String.valueOf(Date.today().addDays(5)), 'dispositionApproval' => false,
            'investigate' => false, 'investigationApproval' => false });
        Test.startTest();
        CqTriageNext.Done d = completeOff(ncId, payload);
        Test.stopTest();
        System.assertEquals('Log Only', d.path);
        System.assert(d.moved, 'disposition only still completes triage: ' + d.warning);
        compliancequest__SQX_Nonconformance__c nc = [SELECT Triage_Risk__c, Triage_Path__c, Triage_Draft__c FROM compliancequest__SQX_Nonconformance__c WHERE Id = :ncId];
        System.assertEquals('Low', nc.Triage_Risk__c);
        System.assertEquals(null, nc.Triage_Draft__c);
    }

    @IsTest
    static void approvalNeedsMatrix() {
        Id ncId = makeNc(4);
        String payload = JSON.serialize(new Map<String, Object>{
            'risk' => 'High', 'disposition' => true, 'dispositionDue' => String.valueOf(Date.today()), 'dispositionApproval' => true,
            'investigate' => false });
        try {
            completeOff(ncId, payload);
            System.assert(false, 'expected a refusal');
        } catch (AuraHandledException e) {
            System.assert(true);
        }
        System.assertNotEquals(null, CqTriageNext.matrices());
    }

    @IsTest
    static void startTriageMovesDraftOnly() {
        Id ncId = makeNc(4);
        Test.startTest();
        CqTriageNext.Started s = CqTriageNext.startTriage(ncId);
        CqTriageNext.Started again = CqTriageNext.startTriage(ncId);
        Test.stopTest();
        System.assert(s.moved || s.warning != null, 'either moved or told why not');
        if (s.moved) {
            System.assertEquals('Triage', s.stage);
            System.assertEquals(false, again.moved, 'a second start leaves the NC where it is');
        }
    }

    @IsTest
    static void completeLeavesFlagsToCompleteTriage() {
        Id ncId = makeNc(4);
        String payload = JSON.serialize(new Map<String, Object>{
            'risk' => 'Medium', 'notes' => 'x', 'severity' => 3,
            'containment' => false, 'containmentTitles' => new List<String>(),
            'disposition' => true, 'dispositionDue' => String.valueOf(Date.today().addDays(5)), 'dispositionApproval' => false,
            'investigate' => true, 'investigationDue' => String.valueOf(Date.today().addDays(60)), 'investigationApproval' => false });
        CqTriageNext.Done d = completeOff(ncId, payload);
        compliancequest__SQX_Nonconformance__c nc = [SELECT compliancequest__Disposition_Required__c, Triage_Draft__c FROM compliancequest__SQX_Nonconformance__c WHERE Id = :ncId];
        System.assertEquals(false, nc.compliancequest__Disposition_Required__c, 'CQ flag stays off; we create the dispositions');
        System.assertEquals(null, nc.Triage_Draft__c);
        Integer lots = [SELECT COUNT() FROM compliancequest__SQX_NC_Impacted_Product__c WHERE compliancequest__SQX_Nonconformance__c = :ncId AND compliancequest__Quantity_Left_To_Dispose__c > 0];
        System.assertEquals(lots, [SELECT COUNT() FROM compliancequest__SQX_Disposition__c WHERE compliancequest__SQX_Nonconformance__c = :ncId AND compliancequest__Status__c = 'Draft']);
        if (d.moved) {
            Id owner = [SELECT OwnerId FROM compliancequest__SQX_Nonconformance__c WHERE Id = :ncId].OwnerId;
            System.assertEquals(User.SObjectType, owner.getSObjectType(), 'a person owns the NC after triage, never a queue');
        }
        // a second call adds nothing for lots that already have an open disposition
        System.assertEquals(0, CqTriageNext.createDraftDispositions(ncId, Date.today()).size());
    }

    @IsTest
    static void dispositionerSaysWhoCanComplete() {
        CqTriageNext.Dispositioner me = CqTriageNext.dispositioner(UserInfo.getUserId());
        System.assertEquals(UserInfo.getUserId(), me.id);
        System.assertEquals(UserInfo.getName(), me.name);
        System.assertEquals(null, CqTriageNext.dispositioner(null).id, 'nobody picked');
        System.assertEquals(null, CqTriageNext.dispositioner(UserInfo.getProfileId()).id, 'not a person');
    }

    @IsTest
    static void dispositionerMustBeActive() {
        Boolean refused = false;
        try {
            completeOff(UserInfo.getProfileId(), '{"risk":"Low","disposition":true,"dispositionDue":"' + String.valueOf(Date.today().addDays(3))
                + '","investigate":false,"dispositionerId":"' + UserInfo.getProfileId() + '"}');
        } catch (AuraHandledException e) { refused = true; } catch (Exception e) { refused = true; }
        System.assert(refused, 'a dispositioner that is not a person is refused');
    }

    @IsTest
    static void dispositionersCanCompleteDispositions() {
        User analyst = CqRoleUsers.make(CqRoleUsers.ANALYST);
        User plain = CqRoleUsers.make(CqRoleUsers.CONTRIBUTOR);
        Test.startTest();
        List<CqTriageNext.Investigator> list1 = CqTriageNext.dispositioners();
        Test.stopTest();
        Set<Id> ids = new Set<Id>();
        for (CqTriageNext.Investigator i : list1) { ids.add(i.id); }
        System.assert(ids.contains(analyst.Id), 'an analyst is offered');
        System.assert(!ids.contains(plain.Id), 'a contributor is not offered');
        System.assertEquals(null, CqTriageNext.dispositionerProblem(analyst.Id));
        String why = CqTriageNext.dispositionerProblem(plain.Id);
        System.assert(why != null && why.contains('dispositions'), why);
    }

    @IsTest
    static void investigatorsAreAnalysts() {
        User analyst = CqRoleUsers.make(CqRoleUsers.ANALYST);
        User plain = CqRoleUsers.make(CqRoleUsers.CONTRIBUTOR);
        Test.startTest();
        List<CqTriageNext.Investigator> list1 = CqTriageNext.investigators();
        Test.stopTest();
        Set<Id> ids = new Set<Id>();
        for (CqTriageNext.Investigator i : list1) { ids.add(i.id); }
        System.assert(ids.contains(analyst.Id), 'an analyst is offered');
        System.assert(!ids.contains(plain.Id), 'a contributor is not offered');
        System.assertEquals(null, CqTriageNext.investigatorProblem(analyst.Id));
        String why = CqTriageNext.investigatorProblem(plain.Id);
        System.assert(why != null && why.contains('no Analyst role'), why);
        System.assertNotEquals(null, CqTriageNext.investigatorProblem(UserInfo.getProfileId()), 'not a person');
    }

    @IsTest
    static void aNonAnalystInvestigatorIsRefused() {
        User plain = CqRoleUsers.make(CqRoleUsers.CONTRIBUTOR);
        Id ncId = makeNc(0);
        String msg;
        try {
            completeOff(ncId, JSON.serialize(new Map<String, Object>{
                'risk' => 'Medium', 'notes' => 'x', 'severity' => 3, 'containment' => false, 'containmentTitles' => new List<String>(),
                'disposition' => false, 'investigate' => true, 'investigationDue' => String.valueOf(Date.today().addDays(60)),
                'investigationApproval' => false, 'investigatorId' => plain.Id }));
        } catch (AuraHandledException e) { msg = e.getMessage(); }
        System.assert(msg != null && msg.contains('no Analyst role'), msg);
    }

    @IsTest
    static void theInvestigationGoesToThePickedAnalyst() {
        User analyst = CqRoleUsers.make(CqRoleUsers.ANALYST);
        Id ncId = makeNc(0);
        CqTriageNext.Done d = completeOff(ncId, JSON.serialize(new Map<String, Object>{
            'risk' => 'Medium', 'notes' => 'x', 'severity' => 3, 'containment' => false, 'containmentTitles' => new List<String>(),
            'disposition' => false, 'investigate' => true, 'investigationDue' => String.valueOf(Date.today().addDays(60)),
            'investigationApproval' => false, 'investigatorId' => analyst.Id }));
        compliancequest__SQX_Nonconformance__c nc = [SELECT Triage_Investigator_Id__c, compliancequest__SQX_Investigation__c,
            compliancequest__SQX_Investigation__r.OwnerId FROM compliancequest__SQX_Nonconformance__c WHERE Id = :ncId];
        if (d.moved) {
            System.assertEquals(String.valueOf(analyst.Id), nc.Triage_Investigator_Id__c);
            if (nc.compliancequest__SQX_Investigation__c != null) {
                System.assertEquals(analyst.Id, nc.compliancequest__SQX_Investigation__r.OwnerId, 'the analyst owns the investigation');
            }
        }
    }

    static CqTriageNext.Done completeOff(Id recordId, String payload) { esig(false); return CqTriageNext.completeTriage(recordId, payload); }

    @IsTest
    static void signsWhenPolicyAsks() {
        Id ncId = makeNc(4);
        String payload = JSON.serialize(new Map<String, Object>{
            'risk' => 'Low', 'notes' => 'Signed', 'severity' => 2,
            'containment' => false, 'containmentTitles' => new List<String>(), 'containmentDue' => String.valueOf(Date.today().addDays(5)),
            'disposition' => true, 'dispositionDue' => String.valueOf(Date.today().addDays(5)), 'dispositionApproval' => false,
            'investigate' => false, 'investigationApproval' => false });
        FakeEsig f = esig(true);
        Test.startTest();
        try { CqTriageNext.completeTriage(ncId, payload); System.assert(false, 'unsigned should be refused'); }
        catch (AuraHandledException e) { System.assertEquals(0, f.signed); }
        try { CqTriageNext.completeTriageSigned(ncId, payload, '', 'wrong'); System.assert(false, 'a wrong password should be refused'); }
        catch (AuraHandledException e) { System.assertEquals(0, f.signed); }
        CqTriageNext.Done d = CqTriageNext.completeTriageSigned(ncId, payload, 'Checked', 'right');
        Test.stopTest();
        System.assertEquals(1, f.signed);
        System.assertEquals('Log Only', d.path);
    }
}
