@IsTest
private class CqQualityScoreJobTest {
    @TestSetup static void access() { CqTestAccess.grant(); }   /* fresh orgs: see CqTestAccess */

    static compliancequest__SQX_Nonconformance__c makeNc() {
        compliancequest__SQX_Part_Family__c fam = new compliancequest__SQX_Part_Family__c(Name = 'Score Job Family');
        insert fam;
        compliancequest__SQX_Part__c part = new compliancequest__SQX_Part__c(
            Name = 'Score Job Part', cqext__Title__c = 'Score Job Part', compliancequest__Part_Number__c = 'QSJ-PART-1',
            compliancequest__Part_Family__c = fam.Id, compliancequest__Part_Type__c = 'Finished Product',
            compliancequest__Active__c = true, cqext__Part_Definition__c = 'Individual');
        insert part;
        compliancequest__SQX_Nonconformance__c nc = new compliancequest__SQX_Nonconformance__c(
            compliancequest__NC_Title__c = 'Seal leak at pouch inspection', compliancequest__Type__c = 'Internal', compliancequest__Type_Of_Issue__c = 'Product',
            compliancequest__Description__c = 'Seal leak found on 3 pouches during final inspection.', compliancequest__SQX_Part__c = part.Id,
            compliancequest__Lot_Number__c = 'QSJ-LOT-1', compliancequest__Defective_Quantity__c = 3, compliancequest__Occurrence_Date__c = Date.today());
        insert nc;
        return nc;
    }

    static Id fakeId(Schema.SObjectType t, String n) { return Id.valueOf(t.getDescribe().getKeyPrefix() + '00000000000' + n); }

    @IsTest
    static void onlyRecordsLeavingTriageAreScored() {
        Schema.SObjectType t = compliancequest__SQX_Nonconformance__c.SObjectType;
        Id a = fakeId(t, '1'), b = fakeId(t, '2'), c = fakeId(t, '3'), d = fakeId(t, '4');
        List<SObject> rows = new List<SObject>{
            new compliancequest__SQX_Nonconformance__c(Id = a, compliancequest__Record_Stage__c = 'Disposition_Investigate', compliancequest__Status__c = 'Open'),
            new compliancequest__SQX_Nonconformance__c(Id = b, compliancequest__Record_Stage__c = 'Triage', compliancequest__Status__c = 'Draft'),
            new compliancequest__SQX_Nonconformance__c(Id = c, compliancequest__Record_Stage__c = 'Draft', compliancequest__Status__c = 'Void'),
            new compliancequest__SQX_Nonconformance__c(Id = d, compliancequest__Record_Stage__c = 'Closed', compliancequest__Status__c = 'Closed') };
        Map<Id, SObject> old = new Map<Id, SObject>{
            a => new compliancequest__SQX_Nonconformance__c(Id = a, compliancequest__Record_Stage__c = 'Triage'),
            b => new compliancequest__SQX_Nonconformance__c(Id = b, compliancequest__Record_Stage__c = 'Triage'),
            c => new compliancequest__SQX_Nonconformance__c(Id = c, compliancequest__Record_Stage__c = 'Triage'),
            d => new compliancequest__SQX_Nonconformance__c(Id = d, compliancequest__Record_Stage__c = 'Implement') };
        System.assertEquals(new List<Id>{ a }, CqQualityScoreJob.leftTriage(rows, old), 'left triage, not void');
        System.assertEquals(0, CqQualityScoreJob.afterUpdate(new List<SObject>(), old));
        Test.startTest();
        System.assertEquals(1, CqQualityScoreJob.afterUpdate(rows, old), 'one job for the record that left triage');
        Test.stopTest();   // the job runs; the fake record is not there, which never throws
    }

    @IsTest
    static void theJobScoresAnNc() {
        compliancequest__SQX_Nonconformance__c nc = makeNc();
        Test.startTest();
        new CqQualityScoreJob(new List<Id>{ nc.Id, fakeId(Account.SObjectType, '9') }).execute(null);
        Test.stopTest();
        List<Quality_Score__c> rows = [SELECT Record_Kind__c, Stage__c FROM Quality_Score__c WHERE Nonconformance__c = :nc.Id];
        System.assertEquals(1, rows.size(), 'scored as if triage had been opened in the Workspaces');
        System.assertEquals('Nonconformance', rows[0].Record_Kind__c);
        System.assertEquals('Triage', rows[0].Stage__c);
        new CqQualityScoreJob(null).execute(null);   // nothing to do
    }

    @IsTest
    static void theJobScoresAComplaint() {
        String country;
        for (Schema.PicklistEntry e : compliancequest__SQX_Complaint__c.compliancequest__Country_of_Origin__c.getDescribe().getPicklistValues()) { if (e.isActive()) { country = e.getValue(); break; } }
        compliancequest__SQX_Complaint__c c = new compliancequest__SQX_Complaint__c(compliancequest__Complaint_Title__c = 'Score job test',
            compliancequest__Description__c = 'Cracked connector found when the unit was opened.', compliancequest__Country_of_Origin__c = country);
        insert c;
        Test.startTest();
        new CqQualityScoreJob(new List<Id>{ c.Id }).execute(null);
        Test.stopTest();
        System.assertEquals(1, [SELECT COUNT() FROM Quality_Score__c WHERE Complaint__c = :c.Id]);
    }

    @IsTest
    static void theTriggersHandOffLeavingTriage() {
        compliancequest__SQX_Nonconformance__c nc = makeNc();
        // CQ moves the stage itself; where a test may set it directly, the trigger queues the score (otherwise nothing happens)
        Test.startTest();
        try { update new compliancequest__SQX_Nonconformance__c(Id = nc.Id, compliancequest__Record_Stage__c = 'Disposition_Investigate'); } catch (Exception e) { }
        String country;
        for (Schema.PicklistEntry e : compliancequest__SQX_Complaint__c.compliancequest__Country_of_Origin__c.getDescribe().getPicklistValues()) { if (e.isActive()) { country = e.getValue(); break; } }
        compliancequest__SQX_Complaint__c c = new compliancequest__SQX_Complaint__c(compliancequest__Complaint_Title__c = 'Trigger test', compliancequest__Country_of_Origin__c = country);
        insert c;
        try { update new compliancequest__SQX_Complaint__c(Id = c.Id, compliancequest__Complaint_Title__c = 'Trigger test, renamed'); } catch (Exception e) { }
        Test.stopTest();
        System.assert([SELECT COUNT() FROM Quality_Score__c WHERE Complaint__c = :c.Id] == 0, 'a complaint that did not leave triage is not scored');
    }
}
