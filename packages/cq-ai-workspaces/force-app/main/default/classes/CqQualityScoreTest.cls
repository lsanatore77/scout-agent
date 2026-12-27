@IsTest
private class CqQualityScoreTest {
    @TestSetup static void access() { CqTestAccess.grant(); }   /* fresh orgs: see CqTestAccess */

    static Id fakePart() { return Id.valueOf(compliancequest__SQX_Part__c.SObjectType.getDescribe().getKeyPrefix() + '000000000001'); }

    /** A complaint like COM-0000000030, in memory: everything filled in except the contact. */
    static compliancequest__SQX_Complaint__c balloon() {
        return new compliancequest__SQX_Complaint__c(
            compliancequest__Complaint_Title__c = 'Balloon did not fully deflate after inflation',
            compliancequest__Description__c = 'Incomplete balloon deflation; catheter withdrawn with some resistance and replaced. No patient injury.',
            compliancequest__SQX_Part__c = fakePart(), compliancequest__Lot_Number__c = 'L26-0908',
            compliancequest__Occurrence_Date__c = Date.today().addDays(-5), compliancequest__Aware_Date__c = Date.today().addDays(-4),
            compliancequest__Reported_Date__c = Date.today().addDays(-2), compliancequest__Complaint_Quantity__c = 1,
            compliancequest__Requested_Action__c = 'None', compliancequest__Country_of_Origin__c = 'United States',
            compliancequest__Manufacturing_Date__c = Date.today().addDays(-60));
    }

    static CqQualityScore.Check find(CqQualityScore.Score s, String suffix) {
        for (CqQualityScore.Check k : s.checks) { if (k.key.endsWith(suffix)) { return k; } }
        return null;
    }

    static CqQualityScore.Score run(compliancequest__SQX_Complaint__c c, List<String> answers, List<String> sameLot) {
        return CqQualityScore.evaluate(c, answers, sameLot, CqQualityScore.defaults(), new Map<String, CqQualityScore.Check>(),
                                       CqQualityScore.judgedText(c, answers));
    }

    @IsTest
    static void scoresEachCheckAndAddsUp() {
        CqQualityScore.Score s = run(balloon(), new List<String>(), new List<String>{ 'COM-0000000012', 'COM-0000000013' });
        System.assertEquals('Pass', find(s, '_Required').result);
        System.assertEquals('Pass', find(s, '_Description').result, find(s, '_Description').observation);
        System.assertEquals('Keywords', find(s, '_Description').method, 'no CQ.AI template in tests');
        System.assertEquals('Pass', find(s, '_Traceable').result);
        System.assertEquals('Pass', find(s, '_Patient').result);
        System.assertEquals('Pass', find(s, '_Dates').result);
        System.assertEquals('Fix', find(s, '_Contact').result);
        System.assertEquals('Fix', find(s, '_Same_Lot').result);
        System.assertEquals('decide', find(s, '_Same_Lot').action);
        System.assertEquals('Pass', find(s, '_Made').result, 'dated; no Manufacturing Location without the Site Scorecard');
        System.assertEquals(82, s.score, '90 of 110 points');
        System.assertEquals('Good', s.band);
        System.assertEquals(2, s.fixes);
        System.assert(s.summary.startsWith('Everything CQ needs is filled in.'), s.summary);
        System.assertEquals(2, CqQualityScore.failedLines(s).split('\n').size());
    }

    @IsTest
    static void checksThatDoNotApplyAreLeftOut() {
        compliancequest__SQX_Complaint__c c = balloon();
        c.compliancequest__Resolution__c = 'Complaint';
        CqQualityScore.Score s = run(c, new List<String>(), new List<String>());
        System.assertEquals('N/A', find(s, '_Same_Lot').result);
        System.assertEquals(100, s.possible);
        System.assertEquals(90, s.score, '90 of 100 points');
        CqQualityScore.Score decided = run(c, new List<String>(), new List<String>{ 'COM-0000000012' });
        System.assertEquals('Pass', find(decided, '_Same_Lot').result);
    }

    @IsTest
    static void weakRecordNeedsWork() {
        compliancequest__SQX_Complaint__c c = new compliancequest__SQX_Complaint__c(compliancequest__Complaint_Title__c = 'Bad',
            compliancequest__Description__c = 'Broken.', compliancequest__Occurrence_Date__c = Date.today().addDays(3),
            compliancequest__Aware_Date__c = Date.today(), compliancequest__Reported_Date__c = Date.today().addDays(-1));
        CqQualityScore.Score s = run(c, new List<String>(), null);
        System.assertEquals('Fix', find(s, '_Required').result);
        System.assertEquals('Fix', find(s, '_Traceable').result);
        System.assertEquals('Partly', find(s, '_Description').result, 'says what failed, nothing else');
        System.assertEquals('Fix', find(s, '_Patient').result);
        System.assertEquals('Fix', find(s, '_Dates').result);
        System.assertEquals('Needs work', s.band);
        System.assert(s.summary.startsWith('CQ still needs'), s.summary);

        c.compliancequest__Description__c = null;
        c.compliancequest__SQX_Part__c = fakePart();
        c.compliancequest__Occurrence_Date__c = null;
        CqQualityScore.Score s2 = run(c, new List<String>{ 'Was anyone hurt?: No' }, null);
        System.assertEquals('Fix', find(s2, '_Description').result);
        System.assertEquals('Pass', find(s2, '_Patient').result, 'the reportability answer says it');
        System.assertEquals('N/A', find(s2, '_Dates').result);
        System.assert(find(s2, '_Traceable').observation.contains('no lot'));

        c.compliancequest__Description__c = 'The unit arrived and the user could see that the outer carton had been opened already.';
        System.assertEquals('Partly', find(run(c, new List<String>(), null), '_Description').result, 'long, but no failure');
        c.compliancequest__Description__c = 'Odd.';
        System.assertEquals('Fix', find(run(c, new List<String>(), null), '_Description').result);
    }

    @IsTest
    static void whereAndWhenItWasMade() {
        compliancequest__SQX_Complaint__c c = balloon();
        CqQualityScore.mfgLocationOn = true;          // as with the Site Scorecard installed
        CqQualityScore.mfgLocationName = null;
        CqQualityScore.Check k = find(run(c, new List<String>(), null), '_Made');
        System.assertEquals('Fix', k.result);
        System.assert(k.observation.contains('manufacturing location'), k.observation);
        CqQualityScore.mfgLocationName = 'Chicago - Production';
        k = find(run(c, new List<String>(), null), '_Made');
        System.assertEquals('Pass', k.result);
        System.assert(k.observation.contains('Chicago - Production'), k.observation);
        c.compliancequest__Manufacturing_Date__c = null;
        k = find(run(c, new List<String>(), null), '_Made');
        System.assertEquals('Fix', k.result);
        System.assert(k.observation.contains('manufactured date'), k.observation);
    }

    @IsTest
    static void cqAiJudgesTheWordingWhenAvailable() {
        CqQualityScore.mockAi = 'Here you go: {"description":{"level":"Partly","observation":"No inflation pressure.","fix":"Ask for the pressure."},'
            + '"patient":{"level":"Meets","observation":"States no injury.","fix":""}}';
        CqQualityScore.Score s = run(balloon(), new List<String>(), new List<String>());
        CqQualityScore.Check d = find(s, '_Description');
        System.assertEquals('CQ.AI', d.method);
        System.assertEquals('Partly', d.result);
        System.assertEquals(14.0, d.earned, '70% of 20');
        System.assertEquals('CQ.AI', find(s, '_Patient').method);

        CqQualityScore.mockAi = '{"description":{"level":"Missing","observation":"Empty.","fix":"Describe it."}}';
        System.assertEquals('Fix', find(run(balloon(), new List<String>(), null), '_Description').result);
        CqQualityScore.mockAi = 'not json {';
        System.assertEquals('Keywords', find(run(balloon(), new List<String>(), null), '_Description').method);
        CqQualityScore.mockAi = '{"description":{"level":"Great"}}';
        System.assertEquals('Keywords', find(run(balloon(), new List<String>(), null), '_Description').method);
    }

    @IsTest
    static void scoringAComplaintSavesOncePerChange() {
        String country;
        for (Schema.PicklistEntry e : compliancequest__SQX_Complaint__c.compliancequest__Country_of_Origin__c.getDescribe().getPicklistValues()) { if (e.isActive()) { country = e.getValue(); break; } }
        compliancequest__SQX_Complaint__c c = new compliancequest__SQX_Complaint__c(compliancequest__Complaint_Title__c = 'Score test',
            compliancequest__Description__c = 'Cracked connector found when the unit was opened.', compliancequest__Country_of_Origin__c = country);
        insert c;
        insert new Complaint_Question_Answer__c(Complaint__c = c.Id, Question__c = 'Was anyone hurt?', Answer__c = 'No', Order__c = 1);
        CqQualityScore.mockAi = '{"description":{"level":"Meets","observation":"Clear.","fix":""},"patient":{"level":"Meets","observation":"Answered.","fix":""}}';

        Test.startTest();
        CqQualityScore.Score first = CqQualityScore.complaint(c.Id);
        CqQualityScore.mockAi = null;   // CQ.AI's saved judgement is reused while the wording is the same
        CqQualityScore.Score second = CqQualityScore.complaint(c.Id);
        Test.stopTest();

        System.assertEquals(first.score, second.score);
        System.assertEquals('CQ.AI', find(second, '_Description').method, 'reused, not asked again');
        List<Quality_Score__c> rows = [SELECT Score__c, Band__c, Stage__c, Record_Name__c, Fixes__c, Failed_Checks__c FROM Quality_Score__c WHERE Complaint__c = :c.Id];
        System.assertEquals(1, rows.size(), 'nothing changed, so one row');
        System.assertEquals('Triage', rows[0].Stage__c);
        System.assertEquals(first.score, rows[0].Score__c.intValue());
    }

    @IsTest
    static void checksComeFromSetupOrDefaults() {
        System.assert(!CqQualityScore.defs('Complaint', 'Triage').isEmpty());
        System.assert(CqQualityScore.defs('Nonconformance', 'Nowhere').isEmpty());
        System.assertEquals(8, CqQualityScore.defaults().size());
        System.assertEquals('Strong', CqQualityScore.bandOf(85));
        System.assertEquals('Good', CqQualityScore.bandOf(70));
        System.assertEquals('Needs work', CqQualityScore.bandOf(69));
        System.assert(!CqQualityScore.defs('Nonconformance', 'Triage').isEmpty());
        Decimal total = 0;
        for (CqQualityScore.Def d : CqQualityScore.ncDefaults()) { total += d.weight; }
        System.assertEquals(7, CqQualityScore.ncDefaults().size());
        System.assertEquals(100, total, 'the NC checks add up to 100 points');
    }

    // ================================================================ Nonconformance (Lou, 27 Dec 2026)

    /** An NC in memory with everything filled in. */
    static compliancequest__SQX_Nonconformance__c goodNc() {
        compliancequest__SQX_Nonconformance__c nc = new compliancequest__SQX_Nonconformance__c(
            compliancequest__NC_Title__c = 'Seal leak at pouch inspection',
            compliancequest__Description__c = 'Seal leak found on 3 pouches during final inspection on line 2; pouches were set aside.',
            compliancequest__SQX_Part__c = fakePart(), compliancequest__Lot_Number__c = 'L26-0908', compliancequest__Is_Part_Impacted__c = 'Yes',
            compliancequest__Defective_Quantity__c = 3, compliancequest__Type__c = 'Internal', compliancequest__Type_Of_Issue__c = 'Product',
            compliancequest__Occurrence_Date__c = Date.today().addDays(-3), compliancequest__Report_Date__c = Date.today().addDays(-2),
            compliancequest__Containment_Required__c = true, compliancequest__Due_Date_Containment__c = Date.today().addDays(5),
            compliancequest__SQX_Location__c = Id.valueOf(compliancequest__SQX_Location__c.SObjectType.getDescribe().getKeyPrefix() + '000000000001'));
        nc.putSObject('compliancequest__SQX_Location__r', new compliancequest__SQX_Location__c(Name = 'Chicago - Production'));
        return nc;
    }

    static CqQualityScore.Score runNc(compliancequest__SQX_Nonconformance__c nc, String batchLocation) {
        return CqQualityScore.evaluateNc(nc, batchLocation, CqQualityScore.ncDefaults(), new Map<String, CqQualityScore.Check>(), CqQualityScore.ncText(nc));
    }

    @IsTest
    static void ncWithEverythingScoresFull() {
        CqQualityScore.Score s = runNc(goodNc(), null);
        System.assertEquals('Nonconformance', s.recordKind);
        System.assertEquals(100, s.score, 'every check passes: ' + CqQualityScore.failedLines(s));
        System.assertEquals('Strong', s.band);
        System.assertEquals('Nothing to fix.', s.summary);
        System.assertEquals('Keywords', find(s, '_Description').method, 'no CQ.AI template in tests');
        System.assert(find(s, '_Where').observation.contains('Chicago - Production'));
    }

    @IsTest
    static void weakNcNeedsWork() {
        compliancequest__SQX_Nonconformance__c nc = new compliancequest__SQX_Nonconformance__c(
            compliancequest__NC_Title__c = 'Issue', compliancequest__Description__c = 'Bad.', compliancequest__SQX_Part__c = fakePart(),
            compliancequest__Is_Part_Impacted__c = 'Yes', compliancequest__Containment_Required__c = true,
            compliancequest__Occurrence_Date__c = Date.today().addDays(-1), compliancequest__Report_Date__c = Date.today().addDays(-3));
        CqQualityScore.Score s = runNc(nc, null);
        System.assertEquals('Needs work', s.band);
        for (String sfx : new List<String>{ '_Description', '_Traceable', '_Where', '_Type', '_Quantity', '_Dates', '_Containment' }) {
            System.assertEquals('Fix', find(s, sfx).result, sfx + ' should need a fix');
        }
        System.assertEquals(0, s.score);
        System.assertEquals('7 fixes would make it stronger.', s.summary);
    }

    @IsTest
    static void ncChecksThatDoNotApplyOrFallBack() {
        compliancequest__SQX_Nonconformance__c nc = goodNc();
        nc.compliancequest__Containment_Required__c = false;
        nc.compliancequest__Is_Part_Impacted__c = 'No';
        nc.compliancequest__SQX_Location__c = null;
        nc.putSObject('compliancequest__SQX_Location__r', null);
        CqQualityScore.Score s = runNc(nc, 'Dallas - Production');
        System.assertEquals('N/A', find(s, '_Containment').result);
        System.assertEquals('N/A', find(s, '_Quantity').result);
        System.assertEquals('Pass', find(s, '_Where').result, 'the batch location counts');
        System.assert(find(s, '_Where').observation.contains('Dallas - Production'));
        System.assertEquals(100, s.score, 'checks that do not apply are left out');

        // a process NC needs no lot
        nc.compliancequest__SQX_Part__c = null;
        nc.compliancequest__SQX_Service__c = Id.valueOf(compliancequest__SQX_Standard_Service__c.SObjectType.getDescribe().getKeyPrefix() + '000000000001');
        System.assertEquals('Pass', find(runNc(nc, null), '_Traceable').result);
        // the description: what is wrong but not how it was found
        nc.compliancequest__NC_Title__c = 'Seal leak';   // the title counts too: "at pouch inspection" would say how it was found
        nc.compliancequest__Description__c = 'Seal leak on three pouches, all from the same carton.';
        System.assertEquals('Partly', find(runNc(nc, null), '_Description').result);
    }

    @IsTest
    static void cqAiJudgesTheNcDescriptionWhenAvailable() {
        CqQualityScore.mockAi = '{"description":{"level":"Partly","observation":"Says what leaked, not where it was found.","fix":"Add where it was found."}}';
        CqQualityScore.Score s = runNc(goodNc(), null);
        System.assertEquals('CQ.AI', find(s, '_Description').method);
        System.assertEquals('Partly', find(s, '_Description').result);
        System.assertEquals('Add where it was found.', find(s, '_Description').fix);
    }

    @IsTest
    static void scoringAnNcSavesOncePerChange() {
        compliancequest__SQX_Part_Family__c fam = new compliancequest__SQX_Part_Family__c(Name = 'Quality Family');
        insert fam;
        compliancequest__SQX_Part__c part = new compliancequest__SQX_Part__c(
            Name = 'Quality Part', cqext__Title__c = 'Quality Part', compliancequest__Part_Number__c = 'QS-PART-1',
            compliancequest__Part_Family__c = fam.Id, compliancequest__Part_Type__c = 'Finished Product',
            compliancequest__Active__c = true, cqext__Part_Definition__c = 'Individual');
        insert part;
        compliancequest__SQX_Nonconformance__c nc = new compliancequest__SQX_Nonconformance__c(
            compliancequest__NC_Title__c = 'Seal leak at pouch inspection', compliancequest__Type__c = 'Internal', compliancequest__Type_Of_Issue__c = 'Product',
            compliancequest__Description__c = 'Seal leak found on 3 pouches during final inspection.', compliancequest__SQX_Part__c = part.Id,
            compliancequest__Lot_Number__c = 'QS-LOT-1', compliancequest__Defective_Quantity__c = 3, compliancequest__Occurrence_Date__c = Date.today());
        insert nc;

        Test.startTest();
        CqQualityScore.Score first = CqQualityScore.nonconformance(nc.Id);
        CqQualityScore.Score second = CqQualityScore.nonconformance(nc.Id);
        Test.stopTest();

        System.assertEquals(first.score, second.score);
        System.assertEquals('Fix', find(first, '_Where').result, 'no location on the test NC');
        List<Quality_Score__c> rows = [SELECT Score__c, Record_Kind__c, Stage__c, Record_Name__c, Complaint__c FROM Quality_Score__c WHERE Nonconformance__c = :nc.Id];
        System.assertEquals(1, rows.size(), 'nothing changed, so one row');
        System.assertEquals('Nonconformance', rows[0].Record_Kind__c);
        System.assertEquals('Triage', rows[0].Stage__c);
        System.assertEquals(null, rows[0].Complaint__c);
        System.assertEquals(first.score, rows[0].Score__c.intValue());
    }
}
