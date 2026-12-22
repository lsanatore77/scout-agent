@IsTest
private class CqMeasureEngineTest {
    @TestSetup static void access() { CqTestAccess.grant(); }   /* fresh orgs: see CqTestAccess */

    static Quality_Measure__c plain() { return new Quality_Measure__c(); }   // no shares set: the spreadsheet's defaults

    static void near(Decimal expected, Decimal actual, String what) {
        System.assert(Math.abs(expected - actual) < 0.000001, what + ': expected ' + expected + ', got ' + actual);
    }

    // ---------------------------------------------------------------- the spreadsheet's own examples

    @IsTest
    static void standardDeviationMatchesTheSpreadsheet() {
        List<Decimal> periods = new List<Decimal>{ 153, 102, 160, 15, 109 };   // Model - STDV, B4:B8
        Decimal avg = CqMeasureEngine.mean(periods), sd = CqMeasureEngine.stdev(periods);
        near(107.8, avg, 'average (B9)');
        near(57.911138824927285, sd, 'SD with n - 1 (E11)');

        CqMeasureEngine.Scored up = CqMeasureEngine.scoreSD(160, avg, sd, false, 1, plain());   // Scoring Calculation - Positive
        System.assertEquals('1 SD', up.band);
        near(0.0482767788377337, up.deduction, 'calculated deduction (B33)');
        near(0.9517232211622663, up.score, 'total weighted score (B34)');

        CqMeasureEngine.Scored down = CqMeasureEngine.scoreSD(75, avg, sd, true, 1, plain());   // Scoring Calculation - Negative
        System.assertEquals('1 SD', down.band);
        near(0.03325924078338181, down.deduction, 'calculated deduction (B47)');
        near(0.9667407592166182, down.score, 'total weighted score (B48)');
    }

    @IsTest
    static void bucketsMatchTheSpreadsheet() {
        CqMeasureEngine.Scored over = CqMeasureEngine.scoreBucket(25, 24, false, 100, plain());   // Scoring Formula - Positive
        near(90, over.score, 'B13');
        CqMeasureEngine.Scored under = CqMeasureEngine.scoreBucket(80, 97, true, 25, plain());    // Scoring Formula - Negative
        near(22.5, under.score, 'B27');
    }

    @IsTest
    static void everyBandAndBucket() {
        Quality_Measure__c m = plain();
        System.assertEquals('On target', CqMeasureEngine.scoreSD(10, 10, 3, false, 50, m).band);
        System.assertEquals('Green', CqMeasureEngine.scoreSD(12, 10, 3, false, 50, m).color);
        CqMeasureEngine.Scored two = CqMeasureEngine.scoreSD(15, 10, 3, false, 50, m);
        System.assertEquals('2 SD', two.band); System.assertEquals('Yellow', two.color);
        near(50 - 50 * 0.20 * 15 / 16, two.score, '2 SD: share x value / limit');
        CqMeasureEngine.Scored three = CqMeasureEngine.scoreSD(18, 10, 3, false, 50, m);
        System.assertEquals('3 SD', three.band); System.assertEquals('Red', three.color);
        CqMeasureEngine.Scored beyond = CqMeasureEngine.scoreSD(30, 10, 3, false, 50, m);
        System.assertEquals('Beyond 3 SD', beyond.band); near(0, beyond.score, 'the full weight goes');
        System.assertEquals('Beyond 3 SD', CqMeasureEngine.scoreSD(0, 80, 5, true, 50, m).band);

        m.Band2_Share__c = 50; m.Band2_Color__c = 'Red';                               // configurable
        CqMeasureEngine.Scored custom = CqMeasureEngine.scoreSD(16, 10, 3, false, 50, m);
        System.assertEquals('Red', custom.color); near(25, custom.score, 'custom share');

        Quality_Measure__c b = plain();
        System.assertEquals('On target', CqMeasureEngine.scoreBucket(20, 24, false, 100, b).band);
        near(80, CqMeasureEngine.scoreBucket(34, 24, false, 100, b).score, '26-50% over');
        near(60, CqMeasureEngine.scoreBucket(40, 24, false, 100, b).score, '51-75% over');
        near(20, CqMeasureEngine.scoreBucket(46, 24, false, 100, b).score, '76-100% over');
        near(0, CqMeasureEngine.scoreBucket(60, 24, false, 100, b).score, 'over 100%');
        near(0, CqMeasureEngine.scoreBucket(3, 0, false, 100, b).score, 'target 0, something happened');
        near(100, CqMeasureEngine.scoreBucket(0, 0, false, 100, b).score, 'target 0, nothing happened');
        near(0, CqMeasureEngine.stdev(new List<Decimal>{ 4 }), 'one value');
        System.assertEquals(null, CqMeasureEngine.mean(new List<Decimal>()));
    }

    // ---------------------------------------------------------------- the engine, on records this package owns

    static Quality_Measure__c measure(String key, String kind) {
        return new Quality_Measure__c(Name = key, Measure_Key__c = key, Kind__c = kind, Active__c = true, Direction__c = 'Higher is worse',
            Model__c = 'Standard Deviation', Weight__c = 50, Lookback_Months__c = 12, Min_History_Months__c = 6, Min_SD__c = 0.5,
            Source_Object__c = 'Quality_Score__c', Date_Field__c = 'Scored_On__c', Site_Field__c = 'Record_Kind__c');
    }

    static Quality_Score__c qs(String site, Date d, Integer score, Integer i) {
        return new Quality_Score__c(Record_Kind__c = site, Scored_On__c = Datetime.newInstance(d, Time.newInstance(12, 0, 0, 0)),
            Score__c = score, Record_Id__c = site + i, Band__c = score >= 70 ? 'Good' : 'Needs work', Stage__c = 'Triage');
    }

    @IsTest
    static void setsTargetsFromHistoryAndScoresTheYear() {
        Integer y = Date.today().year();
        Date lastYear = Date.newInstance(y - 1, 1, 1);
        List<Quality_Score__c> rows = new List<Quality_Score__c>();
        Integer i = 0;
        for (Integer mo = 0; mo < 12; mo++) {                                   // Dallas: a year of history
            Integer per = Math.mod(mo, 3) + 1;
            for (Integer k = 0; k < per; k++) { rows.add(qs('Dallas', lastYear.addMonths(mo).addDays(3), 60 + 10 * k, i++)); }
        }
        rows.add(qs('Dallas', Date.newInstance(y, 1, 5), 50, i++));             // this year
        rows.add(qs('Dallas', Date.newInstance(y, 1, 9), 95, i++));
        rows.add(qs('Chicago', Date.newInstance(y, 1, 7), 80, i++));            // a new site: no history
        insert rows;

        Quality_Measure__c cnt = measure('T_COUNT', 'Count');
        Quality_Measure__c avg = measure('T_AVG', 'Average Value');
        avg.Value_Field__c = 'Score__c'; avg.Direction__c = 'Higher is better'; avg.One_Per_Field__c = 'Record_Id__c'; avg.One_Per_Keep__c = 'Latest';
        Quality_Measure__c rate = measure('T_RATE', 'Rate'); rate.Numerator_Filter__c = 'Band__c = \'Good\'';
        Quality_Measure__c tm = measure('T_TIME', 'Average Time'); tm.Start_Field__c = 'Scored_On__c'; tm.End_Field__c = 'CreatedDate';
        Quality_Measure__c late = measure('T_LATE', 'Late Count'); late.Due_Field__c = 'Scored_On__c'; late.Done_Field__c = 'CreatedDate';
        Quality_Measure__c bucket = measure('T_BUCKET', 'Count'); bucket.Model__c = 'Percent Bucket';
        insert new List<Quality_Measure__c>{ cnt, avg, rate, tm, late, bucket };

        // Houston: history imported from a previous system (monthly totals only)
        List<Measure_Result__c> imported = new List<Measure_Result__c>();
        for (Integer mo = 0; mo < 6; mo++) {
            Date d = lastYear.addMonths(6 + mo);
            imported.add(new Measure_Result__c(Measure__c = cnt.Id, Site__c = 'Houston', Period_Start__c = d, Value__c = 4 + mo,
                Source__c = 'Imported', Unique_Key__c = 'T_COUNT|Houston|' + String.valueOf(d).left(7)));
        }
        insert imported;

        Test.startTest();
        CqMeasureEngine.run(y, Date.newInstance(y, 1, 1));
        Test.stopTest();

        Measure_Target__c dallas = [SELECT Target__c, SD__c, Status__c, Source__c, Months_Used__c FROM Measure_Target__c WHERE Unique_Key__c = :('T_COUNT|Dallas|' + y)];
        System.assertEquals('Active', dallas.Status__c);
        System.assertEquals('CQ history', dallas.Source__c);
        near(12, dallas.Months_Used__c, 'months used');
        near(2, dallas.Target__c, 'average of 1,2,3 repeated');
        Measure_Result__c jan = [SELECT Value__c, Score__c, Band__c, Color__c FROM Measure_Result__c WHERE Unique_Key__c = :('T_COUNT|Dallas|' + y + '-01')];
        near(2, jan.Value__c, 'January count');
        System.assertEquals('On target', jan.Band__c);
        near(50, jan.Score__c, 'full weight');

        System.assertEquals('Collecting', [SELECT Status__c FROM Measure_Target__c WHERE Unique_Key__c = :('T_COUNT|Chicago|' + y)].Status__c);
        System.assertEquals(null, [SELECT Score__c FROM Measure_Result__c WHERE Unique_Key__c = :('T_COUNT|Chicago|' + y + '-01')].Score__c);

        Measure_Target__c houston = [SELECT Status__c, Source__c, Target__c FROM Measure_Target__c WHERE Unique_Key__c = :('T_COUNT|Houston|' + y)];
        System.assertEquals('Imported history', houston.Source__c);
        System.assertEquals('Active', houston.Status__c);
        near(6.5, houston.Target__c, 'average of 4 to 9');
        System.assertEquals(6, [SELECT COUNT() FROM Measure_Result__c WHERE Site__c = 'Houston' AND Source__c = 'Imported'], 'imported rows kept');

        System.assertNotEquals(null, [SELECT Score__c FROM Measure_Result__c WHERE Unique_Key__c = :('T_AVG|Dallas|' + y + '-01')].Score__c);
        near(50, [SELECT Value__c FROM Measure_Result__c WHERE Unique_Key__c = :('T_RATE|Dallas|' + y + '-01')].Value__c, '1 of 2 Good');
        near(2, [SELECT Value__c FROM Measure_Result__c WHERE Unique_Key__c = :('T_LATE|Dallas|' + y + '-01')].Value__c, 'both past due');
        System.assertNotEquals(null, [SELECT Value__c FROM Measure_Result__c WHERE Unique_Key__c = :('T_TIME|Dallas|' + y + '-01')].Value__c);
        System.assertNotEquals(null, [SELECT Score__c FROM Measure_Result__c WHERE Unique_Key__c = :('T_BUCKET|Dallas|' + y + '-01')].Score__c);
    }

    @IsTest
    static void aManualTargetScoresANewSiteFromDayOne() {
        Integer y = Date.today().year();
        insert qs('Chicago', Date.newInstance(y, 1, 7), 80, 1);
        insert qs('Chicago', Date.newInstance(y, 1, 8), 80, 2);
        insert measure('T_COUNT', 'Count');

        Test.startTest();
        CqSiteScorecard.Card card = CqSiteScorecard.setManualTarget('T_COUNT', 'Chicago', y, 1);
        Test.stopTest();

        Measure_Target__c t = [SELECT Status__c, Source__c, Target__c FROM Measure_Target__c WHERE Unique_Key__c = :('T_COUNT|Chicago|' + y)];
        System.assertEquals('Baseline', t.Status__c, 'not enough history yet');
        System.assertEquals('Manual', t.Source__c);
        Measure_Result__c jan = [SELECT Score__c, Band__c FROM Measure_Result__c WHERE Unique_Key__c = :('T_COUNT|Chicago|' + y + '-01')];
        near(0, jan.Score__c, '2 against a target of 1 is 100% over');
        System.assertEquals(1, card.sites.size());
        System.assertEquals('Chicago', card.sites[0].name);
        Integer n = Date.today().month();                                     // January scores 0, the empty months after it are on target
        System.assertEquals(Integer.valueOf((Decimal.valueOf(50 * (n - 1)) / n / 50 * 100).round(System.RoundingMode.HALF_UP)), card.sites[0].score);
    }

    // ---------------------------------------------------------------- the six complaint measures, setup, screen and job

    @IsTest
    static void defaultComplaintMeasuresRun() {
        Integer y = Date.today().year();
        String country;
        for (Schema.PicklistEntry e : compliancequest__SQX_Complaint__c.compliancequest__Country_of_Origin__c.getDescribe().getPicklistValues()) { if (e.isActive()) { country = e.getValue(); break; } }
        insert new compliancequest__SQX_Complaint__c(compliancequest__Complaint_Title__c = 'Scorecard test', compliancequest__Country_of_Origin__c = country,
            compliancequest__Aware_Date__c = Date.newInstance(y, 1, 2));

        Test.startTest();
        System.assertEquals(6, CqSiteScorecard.setupMeasures());
        System.assertEquals(0, CqMeasureSetup.loadDefaults(), 'already there');
        CqSiteScorecard.Card card = CqSiteScorecard.recalculate(y);     // every default query runs against the CQ objects
        CqMeasureJob.runFor(Date.newInstance(y, 1, 15));
        String jobId = CqMeasureJob.scheduleMonthly();
        Test.stopTest();

        System.assert(card.hasMeasures);
        System.assertEquals(6, card.measures.size());
        System.assertNotEquals(null, jobId);
        System.assert([SELECT COUNT() FROM Measure_Target__c] > 0, 'a target for the complaint\'s site');
        System.assertEquals('Unassigned', card.sites[card.sites.size() - 1].name, 'no manufacturing site on the test complaint');
        System.assertEquals('12 days', CqSiteScorecard.show(12, 'days'));
        System.assertEquals('12.5%', CqSiteScorecard.show(12.46, '%'));
        System.assertEquals('—', CqSiteScorecard.show(null, 'days'));
        System.assertNotEquals(null, CqSiteScorecard.getScorecard(null));
    }
}
