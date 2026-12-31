@IsTest
private class CqMeasureEngineTest {
    @TestSetup static void access() { CqScorecardTestAccess.grant(); }   /* fresh orgs: see CqScorecardTestAccess */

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
    // The sample data are Measure_Result__c rows under an inactive measure, T_SRC, so the tests need nothing outside the
    // scorecard (22 Dec 2026: the scorecard is its own package). The test measures read only those rows.

    static final String SRC_FILTER = 'Measure__r.Measure_Key__c = \'T_SRC\'';
    static Id srcId;
    static Map<String, String> sites = new Map<String, String>();

    /** The test Site record called name, made once (sites are lookups, never text: Lou, 22 Dec 2026). Null for no site. */
    static String sid(String name) {
        if (name == null) { return null; }
        if (!sites.containsKey(name)) {
            Quality_Site__c s = new Quality_Site__c(Name = name);
            insert s;
            sites.put(name, String.valueOf(s.Id));
        }
        return sites.get(name);
    }

    static Id src() {
        if (srcId == null) {
            Quality_Measure__c m = measure('T_SRC', 'Count');
            m.Active__c = false;
            insert m;
            srcId = m.Id;
        }
        return srcId;
    }

    static Quality_Measure__c measure(String key, String kind) {
        return new Quality_Measure__c(Name = key, Measure_Key__c = key, Kind__c = kind, Active__c = true, Direction__c = 'Higher is worse',
            Model__c = 'Standard Deviation', Weight__c = 50, Lookback_Months__c = 12, Min_History_Months__c = 6, Min_SD__c = 0.5,
            Source_Object__c = 'Measure_Result__c', Date_Field__c = 'Scored_On__c', Site_Field__c = 'Quality_Site__c', Filter__c = SRC_FILTER);
    }

    static Measure_Result__c qs(String site, Date d, Integer score, Integer i) {
        return new Measure_Result__c(Measure__c = src(), Quality_Site__c = sid(site), Scored_On__c = Datetime.newInstance(d, Time.newInstance(12, 0, 0, 0)),
            Score__c = score, Unique_Key__c = 'SRC|' + site + i, Band__c = score >= 70 ? 'Good' : 'Needs work');
    }

    @IsTest
    static void setsTargetsFromHistoryAndScoresTheYear() {
        Integer y = Date.today().year();
        Date lastYear = Date.newInstance(y - 1, 1, 1);
        List<Measure_Result__c> rows = new List<Measure_Result__c>();
        Integer i = 0;
        for (Integer mo = 0; mo < 12; mo++) {                                   // Dallas: a year of history
            Integer per = Math.mod(mo, 3) + 1;
            for (Integer k = 0; k < per; k++) { rows.add(qs('Dallas', lastYear.addMonths(mo).addDays(3), 60 + 10 * k, i++)); }
        }
        rows.add(qs('Dallas', Date.newInstance(y, 1, 5), 50, i++));             // this year
        rows.add(qs('Dallas', Date.newInstance(y, 1, 9), 95, i++));
        rows.add(qs('Chicago', Date.newInstance(y, 1, 7), 80, i++));            // a new site: no history
        rows.add(qs(null, Date.newInstance(y, 1, 8), 80, i++));                 // no site: Unassigned
        insert rows;

        Quality_Measure__c cnt = measure('T_COUNT', 'Count');
        Quality_Measure__c avg = measure('T_AVG', 'Average Value');
        avg.Value_Field__c = 'Score__c'; avg.Direction__c = 'Higher is better'; avg.One_Per_Field__c = 'Unique_Key__c'; avg.One_Per_Keep__c = 'Latest';
        Quality_Measure__c rate = measure('T_RATE', 'Rate'); rate.Numerator_Filter__c = 'Band__c = \'Good\'';
        Quality_Measure__c tm = measure('T_TIME', 'Average Time'); tm.Start_Field__c = 'Scored_On__c'; tm.End_Field__c = 'CreatedDate';
        Quality_Measure__c late = measure('T_LATE', 'Late Count'); late.Due_Field__c = 'Scored_On__c'; late.Done_Field__c = 'CreatedDate';
        Quality_Measure__c bucket = measure('T_BUCKET', 'Count'); bucket.Model__c = 'Percent Bucket';
        insert new List<Quality_Measure__c>{ cnt, avg, rate, tm, late, bucket };

        // Houston: history imported from a previous system (monthly totals only)
        List<Measure_Result__c> imported = new List<Measure_Result__c>();
        for (Integer mo = 0; mo < 6; mo++) {
            Date d = lastYear.addMonths(6 + mo);
            imported.add(new Measure_Result__c(Measure__c = cnt.Id, Quality_Site__c = sid('Houston'), Period_Start__c = d, Value__c = 4 + mo,
                Source__c = 'Imported', Unique_Key__c = 'T_COUNT|' + sid('Houston') + '|' + String.valueOf(d).left(7)));
        }
        insert imported;

        Test.startTest();
        CqMeasureEngine.run(y, Date.newInstance(y, 1, 1));
        Test.stopTest();

        Measure_Target__c dallas = [SELECT Target__c, SD__c, Status__c, Source__c, Months_Used__c FROM Measure_Target__c WHERE Unique_Key__c = :('T_COUNT|' + sid('Dallas') + '|' + y)];
        System.assertEquals('Active', dallas.Status__c);
        System.assertEquals('CQ history', dallas.Source__c);
        near(12, dallas.Months_Used__c, 'months used');
        near(2, dallas.Target__c, 'average of 1,2,3 repeated');
        Measure_Result__c jan = [SELECT Value__c, Score__c, Band__c, Color__c FROM Measure_Result__c WHERE Unique_Key__c = :('T_COUNT|' + sid('Dallas') + '|' + y + '-01')];
        near(2, jan.Value__c, 'January count');
        System.assertEquals('On target', jan.Band__c);
        near(50, jan.Score__c, 'full weight');

        System.assertEquals('Collecting', [SELECT Status__c FROM Measure_Target__c WHERE Unique_Key__c = :('T_COUNT|' + sid('Chicago') + '|' + y)].Status__c);
        System.assertEquals(null, [SELECT Quality_Site__c FROM Measure_Target__c WHERE Unique_Key__c = :('T_COUNT|Unassigned|' + y)].Quality_Site__c, 'no site: Unassigned');
        System.assertEquals(null, [SELECT Score__c FROM Measure_Result__c WHERE Unique_Key__c = :('T_COUNT|' + sid('Chicago') + '|' + y + '-01')].Score__c);

        Measure_Target__c houston = [SELECT Status__c, Source__c, Target__c FROM Measure_Target__c WHERE Unique_Key__c = :('T_COUNT|' + sid('Houston') + '|' + y)];
        System.assertEquals('Imported history', houston.Source__c);
        System.assertEquals('Active', houston.Status__c);
        near(6.5, houston.Target__c, 'average of 4 to 9');
        Id houId = sid('Houston');
        System.assertEquals(6, [SELECT COUNT() FROM Measure_Result__c WHERE Quality_Site__c = :houId AND Source__c = 'Imported'], 'imported rows kept');

        System.assertNotEquals(null, [SELECT Score__c FROM Measure_Result__c WHERE Unique_Key__c = :('T_AVG|' + sid('Dallas') + '|' + y + '-01')].Score__c);
        near(50, [SELECT Value__c FROM Measure_Result__c WHERE Unique_Key__c = :('T_RATE|' + sid('Dallas') + '|' + y + '-01')].Value__c, '1 of 2 Good');
        near(2, [SELECT Value__c FROM Measure_Result__c WHERE Unique_Key__c = :('T_LATE|' + sid('Dallas') + '|' + y + '-01')].Value__c, 'both past due');
        System.assertNotEquals(null, [SELECT Value__c FROM Measure_Result__c WHERE Unique_Key__c = :('T_TIME|' + sid('Dallas') + '|' + y + '-01')].Value__c);
        System.assertNotEquals(null, [SELECT Score__c FROM Measure_Result__c WHERE Unique_Key__c = :('T_BUCKET|' + sid('Dallas') + '|' + y + '-01')].Score__c);

        // late is never green (Lou, 27 Dec 2026): 0 green, 1 yellow with half the points, 2 or more red with none
        Measure_Result__c lateJan = [SELECT Score__c, Color__c FROM Measure_Result__c WHERE Unique_Key__c = :('T_LATE|' + sid('Dallas') + '|' + y + '-01')];
        if (lateJan.Score__c != null) { System.assertEquals('Red', lateJan.Color__c, 'two late'); near(0, lateJan.Score__c, 'no points'); }
        System.assertEquals('Green', CqMeasureEngine.scoreLate(0, 50).color);
        near(50, CqMeasureEngine.scoreLate(0, 50).score, 'none late: full');
        System.assertEquals('Yellow', CqMeasureEngine.scoreLate(1, 50).color);
        near(25, CqMeasureEngine.scoreLate(1, 50).score, 'one late: half');
        System.assertEquals('Red', CqMeasureEngine.scoreLate(3, 50).color);
        near(0, CqMeasureEngine.scoreLate(3, 50).score, 'two or more: none');
        System.assertEquals(0, CqMeasureEngine.auditMonths(lastYear, Date.newInstance(y, 1, 1)).size(), 'no audits in the test');
    }

    @IsTest
    static void aManualTargetScoresANewSiteFromDayOne() {
        Integer y = Date.today().year();
        insert qs('Chicago', Date.newInstance(y, 1, 7), 80, 1);
        insert qs('Chicago', Date.newInstance(y, 1, 8), 80, 2);
        insert measure('T_COUNT', 'Count');

        Test.startTest();
        CqSiteScorecard.Card card = CqSiteScorecard.setManualTarget('T_COUNT', sid('Chicago'), y, 12);   // 12 a year = 1 a month
        Test.stopTest();

        Measure_Target__c t = [SELECT Status__c, Source__c, Target__c, Target_Method__c, Ready_For_Automatic__c, Course_Status__c FROM Measure_Target__c WHERE Unique_Key__c = :('T_COUNT|' + sid('Chicago') + '|' + y)];
        System.assertEquals('Baseline', t.Status__c, 'not enough history yet');
        System.assertEquals('Manual', t.Source__c);
        System.assertEquals('Manual', t.Target_Method__c);
        near(1, t.Target__c, 'a count target is per year, spread over 12 months');
        System.assertEquals(false, t.Ready_For_Automatic__c);
        System.assertEquals(card.sites[0].cells[0].courseStatus, t.Course_Status__c, 'the course is saved as the scorecard shows it (Lou, 29 Dec 2026)');
        if (Date.today().month() > 1) { System.assertNotEquals(null, t.Course_Status__c, 'a finished month gives a course'); }
        Measure_Result__c jan = [SELECT Score__c, Band__c FROM Measure_Result__c WHERE Unique_Key__c = :('T_COUNT|' + sid('Chicago') + '|' + y + '-01')];
        near(0, jan.Score__c, '2 against a target of 1 is 100% over');
        System.assertEquals(1, card.sites.size());
        System.assertEquals('Chicago', card.sites[0].name);
        Quality_Site__c chi = [SELECT Score__c, Score_Year__c, Band__c, Last_Calculated__c FROM Quality_Site__c WHERE Name = 'Chicago'];
        near(y, chi.Score_Year__c, 'the site record gets this year\'s score');
        near(card.sites[0].score, chi.Score__c, 'the site score');
        System.assertNotEquals(null, chi.Last_Calculated__c);
        Integer n = Date.today().month();                                     // January scores 0, the empty months after it are on target
        System.assertEquals(Integer.valueOf((Decimal.valueOf(50 * (n - 1)) / n / 50 * 100).round(System.RoundingMode.HALF_UP)), card.sites[0].score);
    }

    @IsTest
    static void switchingBetweenAutomaticAndManual() {
        Integer y = Date.today().year();
        Date lastYear = Date.newInstance(y - 1, 1, 1);
        List<Measure_Result__c> rows = new List<Measure_Result__c>();
        Integer i = 0;
        for (Integer mo = 0; mo < 12; mo++) {
            Integer per = Math.mod(mo, 3) + 1;
            for (Integer k = 0; k < per; k++) { rows.add(qs('Dallas', lastYear.addMonths(mo).addDays(3), 60 + 10 * k, i++)); }
        }
        insert rows;
        Quality_Measure__c cnt = measure('T_COUNT', 'Count'); cnt.Order__c = 1;
        Quality_Measure__c avg = measure('T_AVG', 'Average Value'); avg.Order__c = 2;
        avg.Value_Field__c = 'Score__c'; avg.Direction__c = 'Higher is better';
        insert new List<Quality_Measure__c>{ cnt, avg };

        Test.startTest();
        CqSiteScorecard.setTargetMethod('T_COUNT', sid('Dallas'), y, 'Manual');
        System.assertEquals('Collecting', [SELECT Status__c FROM Measure_Target__c WHERE Unique_Key__c = :('T_COUNT|' + sid('Dallas') + '|' + y)].Status__c, 'Manual chosen, nothing typed yet');
        CqSiteScorecard.setManualTarget('T_COUNT', sid('Dallas'), y, 36);
        Measure_Target__c man = [SELECT Status__c, Target__c, Ready_For_Automatic__c FROM Measure_Target__c WHERE Unique_Key__c = :('T_COUNT|' + sid('Dallas') + '|' + y)];
        near(3, man.Target__c, '36 a year');
        System.assertEquals('Active', man.Status__c, 'a year of history behind it');
        System.assertEquals(true, man.Ready_For_Automatic__c, 'enough history for an automatic target');
        CqSiteScorecard.setManualTarget('T_AVG', sid('Dallas'), y, 70);
        near(70, [SELECT Target__c FROM Measure_Target__c WHERE Unique_Key__c = :('T_AVG|' + sid('Dallas') + '|' + y)].Target__c, 'an average is not divided');
        CqSiteScorecard.Card back = CqSiteScorecard.setTargetMethod('T_COUNT', sid('Dallas'), y, 'Automatic');
        Test.stopTest();

        Measure_Target__c auto = [SELECT Target__c, Manual_Target__c, Source__c, Target_Method__c FROM Measure_Target__c WHERE Unique_Key__c = :('T_COUNT|' + sid('Dallas') + '|' + y)];
        System.assertEquals('Automatic', auto.Target_Method__c);
        near(2, auto.Target__c, 'back to the calculated target');
        near(36, auto.Manual_Target__c, 'the manual figure is kept');
        System.assertEquals('CQ history', auto.Source__c);
        System.assertEquals('T_COUNT', back.measures[0].key);
        System.assert(back.measures[0].isCount);
        System.assert(!back.measures[1].isCount);
        try { CqSiteScorecard.setTargetMethod('T_COUNT', sid('Dallas'), y, 'Guess'); System.assert(false, 'should refuse'); }
        catch (AuraHandledException e) { System.assert(e != null); }
    }

    @IsTest
    static void aRangeOfYearsShowsEachYearAndTheRange() {
        Integer y = Date.today().year();
        Date lastYear = Date.newInstance(y - 1, 1, 1);
        List<Measure_Result__c> rows = new List<Measure_Result__c>();
        Integer i = 0;
        for (Integer mo = 0; mo < 12; mo++) { rows.add(qs('Dallas', lastYear.addMonths(mo).addDays(3), 70, i++)); }   // one a month last year
        rows.add(qs('Dallas', Date.newInstance(y, 1, 5), 70, i++));
        insert rows;
        insert measure('T_COUNT', 'Count');

        Test.startTest();
        CqSiteScorecard.setManualTarget('T_COUNT', sid('Dallas'), y - 1, 24);   // two a month: every month on target
        CqSiteScorecard.setManualTarget('T_COUNT', sid('Dallas'), y, 24);
        CqSiteScorecard.Card card = CqSiteScorecard.getScorecardRange(y, y - 1);   // From and To the wrong way round
        Test.stopTest();

        System.assertEquals(y - 1, card.fromYear);
        System.assertEquals(y, card.toYear);
        System.assert(card.isRange);
        System.assertEquals(2, card.calculatedYears.size(), 'both years have targets');
        CqSiteScorecard.Site dallas = card.sites[0];
        System.assertEquals(2, dallas.calendar.size(), 'a calendar row per year');
        System.assertEquals(12, dallas.calendar[0].months.size());
        System.assertEquals(y - 1, dallas.yearScores[0].year);
        System.assertEquals(100, dallas.yearScores[0].score, 'last year was on target every month');
        System.assertEquals(100, dallas.score, 'the range score');
        System.assertEquals(12, dallas.trend.size(), 'the To year');
        try { CqSiteScorecard.getScorecardRange(y - 20, y); System.assert(false, 'should refuse'); }
        catch (AuraHandledException e) { System.assert(e != null); }
    }

    // ---------------------------------------------------------------- course correction (Lou, 22 Dec 2026)

    static Measure_Result__c mr(Integer y, Integer month, Decimal v) {
        return new Measure_Result__c(Period_Start__c = Date.newInstance(y, month, 1), Value__c = v);
    }

    @IsTest
    static void courseCorrectionShowsTheWayToTheYearEndTarget() {
        Integer y = Date.today().year();
        Decimal perMonth = (Decimal.valueOf(100) / 12).setScale(4);          // a manual target of 100 a year, as the engine keeps it
        Quality_Measure__c cnt = new Quality_Measure__c(Kind__c = 'Count', Direction__c = 'Higher is worse', Unit__c = 'complaints');

        // Lou's example: 12 and 10 complaints in January and February, 3 so far in March
        CqSiteScorecard.todayD = Date.newInstance(y, 3, 15);
        CqSiteScorecard.Course c = CqSiteScorecard.courseOf(cnt, perMonth, new List<Measure_Result__c>{ mr(y, 1, 12), mr(y, 2, 10), mr(y, 3, 3) });
        near(132, c.forecastValue, '22 in two finished months is 132 a year');
        near(7.5, c.neededValue.setScale(2), '75 left over the 10 months still open, March included');
        System.assertEquals('Off track', c.status, '32% over the year target');
        System.assertEquals('Rest of year: 7.5 complaints / month or fewer', c.needed);
        System.assert(c.ytd.startsWith('25 complaints so far (3 complaints this month), target through Feb'), c.ytd);

        CqSiteScorecard.todayD = Date.newInstance(y, 3, 1);
        System.assertEquals('On track', CqSiteScorecard.courseOf(cnt, perMonth, new List<Measure_Result__c>{ mr(y, 1, 8), mr(y, 2, 8) }).status, 'on pace for 96');
        System.assertEquals('At risk', CqSiteScorecard.courseOf(cnt, perMonth, new List<Measure_Result__c>{ mr(y, 1, 9), mr(y, 2, 9) }).status, 'on pace for 108, within 10%');
        CqSiteScorecard.Course over = CqSiteScorecard.courseOf(cnt, perMonth, new List<Measure_Result__c>{ mr(y, 1, 60), mr(y, 2, 41) });
        System.assertEquals(false, over.reachable);
        System.assertEquals('Off track', over.status);
        System.assertEquals('Year-end target can\'t be reached', over.needed);
        System.assertEquals('101 of 100 complaints allowed this year', over.note, 'the allowance is used up (Lou, 27 Dec 2026)');
        System.assertEquals('75 complaints left this year', c.note, '100 a year less the 25 so far');
        Quality_Measure__c lateM = new Quality_Measure__c(Kind__c = 'Late Count', Direction__c = 'Higher is worse', Unit__c = 'reports');
        System.assertEquals('3 reports late this year', CqSiteScorecard.courseOf(lateM, 0.5, new List<Measure_Result__c>{ mr(y, 1, 1), mr(y, 2, 2) }).note,
            'a late count is never an allowance');

        // an average, higher is worse: cycle time 34 days in January and February against a target of 30
        Quality_Measure__c cycle = new Quality_Measure__c(Kind__c = 'Average Time', Direction__c = 'Higher is worse', Unit__c = 'days');
        CqSiteScorecard.todayD = Date.newInstance(y, 3, 10);
        CqSiteScorecard.Course ct = CqSiteScorecard.courseOf(cycle, 30, new List<Measure_Result__c>{ mr(y, 1, 34), mr(y, 2, 34) });
        near(29.2, ct.neededValue, '(30 x 12 - 68) / 10');
        System.assertEquals('Rest of year: 29.2 days or less', ct.needed);
        System.assertEquals('Off track', ct.status, '13% over');

        // higher is better: record quality 90 against a target of 80
        Quality_Measure__c qual = new Quality_Measure__c(Kind__c = 'Average Value', Direction__c = 'Higher is better', Unit__c = 'points');
        CqSiteScorecard.Course q = CqSiteScorecard.courseOf(qual, 80, new List<Measure_Result__c>{ mr(y, 1, 90), mr(y, 2, 90) });
        System.assertEquals('On track', q.status);
        System.assertEquals('Rest of year: 78 points or more', q.needed);

        // only December left: say December, not "per month"
        CqSiteScorecard.todayD = Date.newInstance(y, 12, 26);
        List<Measure_Result__c> elevenMonths = new List<Measure_Result__c>();
        for (Integer mo = 1; mo <= 11; mo++) { elevenMonths.add(mr(y, mo, 1)); }
        elevenMonths.add(mr(y, 12, 1));
        System.assertEquals('Dec: 88 complaints or fewer', CqSiteScorecard.courseOf(cnt, perMonth, elevenMonths).needed, '100 less the 12 so far');

        // the year is over
        CqSiteScorecard.todayD = Date.newInstance(y + 1, 1, 5);
        List<Measure_Result__c> year = new List<Measure_Result__c>();
        for (Integer mo = 1; mo <= 12; mo++) { year.add(mr(y, mo, 8)); }
        CqSiteScorecard.Course done = CqSiteScorecard.courseOf(cnt, perMonth, year);
        System.assertEquals('Year complete: target met', done.needed);
        System.assertEquals('On track', done.status);

        System.assertEquals(null, CqSiteScorecard.courseOf(cnt, null, year), 'no target, nothing to steer by');
        System.assertEquals(null, CqSiteScorecard.courseOf(cnt, perMonth, new List<Measure_Result__c>()), 'no months yet');
    }

    // ---------------------------------------------------------------- heavier and lighter months (Lou, 29 Dec 2026)

    /** 100 everywhere but the months given. */
    static List<Decimal> months(Map<Integer, Decimal> some) {
        List<Decimal> out = new List<Decimal>();
        for (Integer i = 1; i <= 12; i++) { out.add(some.containsKey(i) ? some.get(i) : 100); }
        return out;
    }

    static String refusal(String key, Integer year, List<Decimal> pct) {
        try { CqSiteScorecard.saveMonthPattern(key, year, JSON.serialize(pct)); return null; }
        catch (AuraHandledException e) { return e.getMessage(); }
    }

    @IsTest
    static void aHeavyMonthGetsAHigherTargetAndTheYearStaysTheSame() {
        Integer y = Date.today().year();
        List<Measure_Result__c> rows = new List<Measure_Result__c>();
        for (Integer i = 0; i < 3; i++) { rows.add(qs('Dallas', Date.newInstance(y, 1, 3), 80, i)); }   // three in January
        insert rows;
        Quality_Measure__c avg = measure('T_AVG', 'Average Value');
        avg.Value_Field__c = 'Score__c';
        insert new List<Quality_Measure__c>{ measure('T_COUNT', 'Count'), avg };
        String janKey = 'T_COUNT|' + sid('Dallas') + '|' + y + '-01';
        CqSiteScorecard.setManualTarget('T_COUNT', sid('Dallas'), y, 24);                               // 24 a year, 2 a month
        Measure_Result__c before = [SELECT Score__c, Month_Target__c, Target_To_Date__c FROM Measure_Result__c WHERE Unique_Key__c = :janKey];
        near(2, before.Month_Target__c, 'flat: every month gets a twelfth');
        System.assert(before.Score__c < 50, 'three against two is over');

        Test.startTest();
        System.assertEquals(100, CqSiteScorecard.getMonthPattern('T_COUNT', y).percents[0], 'nothing set: every month is 100');
        List<Decimal> pct = months(new Map<Integer, Decimal>{ 1 => 150, 2 => 50 });
        CqSiteScorecard.saveMonthPattern('T_COUNT', y, JSON.serialize(pct));
        Test.stopTest();

        Measure_Result__c jan = [SELECT Score__c, Month_Target__c, Target_To_Date__c FROM Measure_Result__c WHERE Unique_Key__c = :janKey];
        near(3, jan.Month_Target__c, 'January at 150%');
        near(3, jan.Target_To_Date__c, 'through January');
        near(50, jan.Score__c, 'three against three is on target');
        near(2, [SELECT Target__c FROM Measure_Target__c WHERE Unique_Key__c = :('T_COUNT|' + sid('Dallas') + '|' + y)].Target__c, 'the site\'s own target is unchanged');
        for (Measure_Result__c r : [SELECT Period_Start__c, Target_To_Date__c FROM Measure_Result__c WHERE Measure__r.Measure_Key__c = 'T_COUNT' AND Period_Start__c > :Date.newInstance(y, 1, 1)]) {
            near(2 * r.Period_Start__c.month(), r.Target_To_Date__c, 'the heavy and the light month even out from February on');
        }
        CqMonthPattern.View v = CqSiteScorecard.getMonthPattern('T_COUNT', y + 1);
        System.assertEquals(y, v.fromYear, 'the next year uses it too');
        System.assertEquals(150, v.percents[0]);
        System.assert(v.setBy.startsWith('Set by ' + UserInfo.getName()), v.setBy);
        System.assertEquals(null, CqSiteScorecard.getMonthPattern('T_COUNT', y - 1).fromYear, 'last year is not changed');
        CqSiteScorecard.Card card = CqSiteScorecard.getScorecard(y);
        for (CqSiteScorecard.Measure m : card.measures) {
            System.assertEquals(m.key == 'T_COUNT', m.canPattern, 'counts only');
            System.assertEquals(m.key == 'T_COUNT', m.hasPattern);
        }
    }

    @IsTest
    static void nextYearsPatternLeavesThisYearAlone() {
        Integer y = Date.today().year();
        insert qs('Dallas', Date.newInstance(y, 1, 3), 80, 1);
        insert new List<Quality_Measure__c>{ measure('T_COUNT', 'Count'), measure('T_LATE', 'Late Count') };
        List<Decimal> pct = months(new Map<Integer, Decimal>{ 10 => 120, 2 => 80 });
        Test.startTest();
        CqSiteScorecard.saveMonthPattern('T_COUNT', y + 1, JSON.serialize(pct));
        CqSiteScorecard.setManualTarget('T_COUNT', sid('Dallas'), y, 12);
        near(1, [SELECT Month_Target__c FROM Measure_Result__c WHERE Unique_Key__c = :('T_COUNT|' + sid('Dallas') + '|' + y + '-01')].Month_Target__c, 'this year is still flat');
        System.assertEquals(false, CqSiteScorecard.getScorecard(y).measures[0].hasPattern);
        Test.stopTest();
        System.assertEquals(y + 1, CqSiteScorecard.getMonthPattern('T_COUNT', y + 1).fromYear);

        System.assert(refusal('T_COUNT', y - 1, pct).contains('Past years'), 'a past year');
        System.assert(refusal('T_COUNT', y + 1, months(new Map<Integer, Decimal>{ 10 => 160 })).contains('average 105.0%'), 'does not average 100');
        System.assert(refusal('T_COUNT', y + 1, months(new Map<Integer, Decimal>{ 10 => -20, 2 => 220 })).contains('from 0 to'), 'below zero');
        System.assert(refusal('T_COUNT', y + 1, new List<Decimal>{ 100 }).contains('all twelve'), 'one month only');
        System.assert(refusal('T_LATE', y + 1, pct).contains('Only count'), 'late is late in any month');
    }

    @IsTest
    static void theForecastAllowsForABusySeason() {
        Integer y = Date.today().year();
        Quality_Measure__c cnt = new Quality_Measure__c(Kind__c = 'Count', Direction__c = 'Higher is worse', Unit__c = 'NCs');
        CqSiteScorecard.todayD = Date.newInstance(y, 3, 1);
        List<Measure_Result__c> busyStart = new List<Measure_Result__c>{ mr(y, 1, 15), mr(y, 2, 15) };     // target 10 a month
        System.assertEquals('Off track', CqSiteScorecard.courseOf(cnt, 10, busyStart).status, 'flat: on pace for 180');
        List<Decimal> f = new List<Decimal>{ 1.5, 1.5, 0.9, 0.9, 0.9, 0.9, 0.9, 0.9, 0.9, 0.9, 0.9, 0.9 };
        CqSiteScorecard.Course c = CqSiteScorecard.courseOf(cnt, 10, busyStart, f);
        System.assertEquals('On track', c.status, 'the busy months were expected');
        near(120, c.forecastValue, '30 is what the first two months should take');
        near(9, c.neededValue, '90 left over ten lighter months');
        System.assertEquals('Rest of year: average 9 NCs / month or fewer', c.needed);
        System.assert(c.ytd.endsWith('target through Feb 30 NCs'), c.ytd);
        near(3, CqMonthPattern.through(null, 3), 'a flat year');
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
        Integer complaintMeasures = CqMeasureSetup.hasRecordQuality() ? 6 : 5;     // six only with CQ.AI Workspaces' Record Quality
        Integer ncMeasures = CqMeasureSetup.hasNcRecordQuality() ? 5 : 4;          // five with Workspaces' NC Record Quality (27 Dec)
        Integer auditMeasures = CqMeasureSetup.hasAuditScore() ? 6 : 5;                                                  // internal Audits (Lou, 27 Dec 2026)
        Integer expected = complaintMeasures + ncMeasures + auditMeasures;          // and the Nonconformance ones (Lou, 26 Dec 2026)
        // where it was made: through the lot's batch when that link exists, else the complaint's own field (Lou, 26 Dec 2026)
        System.assertEquals(CqMeasureSetup.lotHasBatch() ? 'compliancequest__SQX_Lot_Info__r.Batch__r.cqext__CQEBR_Location__r.Quality_Site__c'
            : 'Manufacturing_Location__r.Quality_Site__c', CqMeasureSetup.defaults()[0].Site_Field__c);
        System.assertEquals(expected, CqMeasureSetup.defaults().size());
        System.assertEquals(expected, CqMeasureSetup.missingDefaults(), 'none in the org yet');
        System.assertEquals(expected, CqSiteScorecard.setupMeasures());
        System.assertEquals(0, CqMeasureSetup.missingDefaults());
        System.assertEquals(0, CqMeasureSetup.loadDefaults(), 'already there');
        Integer before = Limits.getQueries();
        CqSiteScorecard.Card card = CqSiteScorecard.recalculate(y);     // every default query runs against the CQ objects
        Integer used = Limits.getQueries() - before;
        Test.stopTest();
        System.assert(used < 60, 'all ' + expected + ' measures recalculate in ' + used + ' queries, well inside 100');

        System.assert(card.hasMeasures);
        System.assertEquals(expected, card.measures.size());
        System.assertEquals('Strong', CqSiteScorecard.bandOf(85));
        System.assertEquals('Good', CqSiteScorecard.bandOf(70));
        System.assertEquals('Needs work', CqSiteScorecard.bandOf(69));
        System.assert([SELECT COUNT() FROM Measure_Target__c] > 0, 'a target for the complaint\'s site');
        System.assertEquals('Unassigned', card.sites[card.sites.size() - 1].name, 'no manufacturing site on the test complaint');
        System.assertEquals('12 days', CqSiteScorecard.show(12, 'days'));
        System.assertEquals('1 complaint', CqSiteScorecard.show(1, 'complaints'));
        System.assertEquals(12, card.sites[0].trend.size(), 'the score calendar always has twelve months');
        Integer parts = 0;   // each month carries what made its score: each measure's result (Lou, 27 Dec 2026)
        for (CqSiteScorecard.Site st : card.sites) { for (CqSiteScorecard.Point pt : st.trend) { parts += pt.parts.size(); } }
        System.assert(parts > 0, 'the test complaint\'s month shows its measures');
        System.assertEquals('12.5%', CqSiteScorecard.show(12.46, '%'));
        System.assertEquals('—', CqSiteScorecard.show(null, 'days'));
        System.assertNotEquals(null, CqSiteScorecard.getScorecard(null));

        // one area at a time: Complaint Management and Nonconformance each have their own measures and site scores
        System.assertEquals(new List<String>{ 'Complaint Management', 'Nonconformance', 'Audits' }, card.areas);
        CqSiteScorecard.Card audits = CqSiteScorecard.getScorecardArea(y, y, 'Audits');
        System.assertEquals(auditMeasures, audits.measures.size());
        if (CqMeasureSetup.hasAuditScore()) {
            System.assertEquals('audit scores too low', CqScorecardSummary.phrase(audits.measures[auditMeasures - 1]));
        }
        System.assertEquals(true, CqMeasureEngine.isDateTime('compliancequest__SQX_Finding__c', 'CreatedDate'));
        System.assertEquals(false, CqMeasureEngine.isDateTime('compliancequest__SQX_Audit__c', 'compliancequest__End_Date__c'));
        System.assertEquals(null, CqMeasureEngine.isDateTime('compliancequest__SQX_Finding__c', 'compliancequest__SQX_Audit__r.Name'));
        System.assertEquals(complaintMeasures, CqSiteScorecard.getScorecardArea(y, y, 'Complaint Management').measures.size());
        CqSiteScorecard.Card nc = CqSiteScorecard.getScorecardArea(y, y, 'Nonconformance');
        System.assertEquals(ncMeasures, nc.measures.size());
        System.assertEquals('Nonconformance', nc.area);
        System.assertEquals(0, nc.missingDefaults);
    }

    // ---------------------------------------------------------------- best and worst month dropped (Lou, 27 Dec 2026)

    @IsTest
    static void bestAndWorstMonthCanBeDropped() {
        CqMeasureSetup.loadDefaults();
        Quality_Measure__c cnt = [SELECT Id FROM Quality_Measure__c WHERE Measure_Key__c = 'Complaint_Count'];
        Id delta = sid('Delta');
        Integer y = Date.today().year() - 1;
        // Chicago's 2026: mostly 96 and 100, with two months at 0 (points out of 50)
        List<Decimal> pts = new List<Decimal>{ 48, 48, 50, 50, 48, 50, 50, 48, 0, 0, 48, 50 };
        List<Measure_Result__c> rs = new List<Measure_Result__c>();
        for (Integer i = 0; i < 12; i++) {
            rs.add(new Measure_Result__c(Unique_Key__c = 'drop|' + i, Measure__c = cnt.Id, Quality_Site__c = delta,
                Period_Start__c = Date.newInstance(y, i + 1, 1), Value__c = 1, Score__c = pts[i], Weight__c = 50));
        }
        insert rs;

        Map<Integer, String> d = CqSiteScorecard.bestAndWorst(rs, Date.today().toStartOfMonth());
        System.assertEquals('Best month', d.get(2), 'the first of the best months (March)');
        System.assertEquals('Worst month', d.get(8), 'the first of the worst months (September); October still counts');
        System.assertEquals(2, d.size());
        System.assertEquals(0, CqSiteScorecard.bestAndWorst(new List<Measure_Result__c>{ rs[0], rs[1], rs[2] }, Date.today().toStartOfMonth()).size(),
            'fewer than 6 finished months: nothing dropped');
        Date mar = Date.newInstance(y, 3, 1);
        System.assertEquals(0, CqSiteScorecard.bestAndWorst(rs, mar).size(), 'only the finished months count: Jan and Feb are too few');

        System.assertEquals(false, CqSiteScorecard.dropBestWorst(), 'off unless a manager turns it on');
        System.assertEquals(82, CqSiteScorecard.getScorecardArea(y, y, null).sites[0].score, 'every month: 490 / 12 = 40.8 of 50');

        Test.startTest();
        CqSiteScorecard.Card c = CqSiteScorecard.setDropBestWorst(true, y, y, null);
        Test.stopTest();
        System.assertEquals(true, c.dropBestWorst);
        System.assert(c.dropChange.startsWith('Turned on by ' + UserInfo.getName()), c.dropChange);
        CqSiteScorecard.Cell cc;
        for (CqSiteScorecard.Cell x : c.sites[0].cells) { if (x.key == 'Complaint_Count') { cc = x; } }
        System.assertEquals(12, cc.yearTotal, 'a count measure gives the year so far, not only the latest month');
        System.assert(cc.yearTotalText.endsWith(' in ' + y), cc.yearTotalText);
        System.assertEquals(true, CqSiteScorecard.dropBestWorst());
        CqSiteScorecard.Site s = c.sites[0];
        System.assertEquals(88, s.score, 'best and worst dropped: 440 / 10 = 44 of 50');
        System.assertEquals(82, s.plainScore, 'with every month counted');
        CqSiteScorecard.Point sep = s.calendar[0].months[8];
        System.assertEquals(0, sep.score, 'September on its own is unchanged');
        String why;
        for (CqSiteScorecard.Part pt : sep.parts) { if (pt.dropped != null) { why = pt.dropped; } }
        System.assertEquals('Worst month', why, 'the month\'s details say it was left out');

        CqSiteScorecard.setDropBestWorst(false, y, y, null);
        System.assertEquals(false, CqSiteScorecard.dropBestWorst());
    }

    // ---------------------------------------------------------------- the Quality Home card (Lou, 27 Dec 2026)

    @IsTest
    static void summaryForTheQualityHome() {
        CqMeasureSetup.loadDefaults();
        Quality_Measure__c cnt = [SELECT Id FROM Quality_Measure__c WHERE Measure_Key__c = 'Complaint_Count'];
        Id alpha = sid('Alpha'), beta = sid('Beta');
        Date thisMonth = Date.today().toStartOfMonth(), lastMonth = thisMonth.addMonths(-1);
        insert new List<Measure_Result__c>{
            new Measure_Result__c(Unique_Key__c = 'sum|a|1', Measure__c = cnt.Id, Quality_Site__c = alpha, Period_Start__c = thisMonth, Value__c = 2, Score__c = 50, Weight__c = 50),
            new Measure_Result__c(Unique_Key__c = 'sum|a|2', Measure__c = cnt.Id, Quality_Site__c = alpha, Period_Start__c = lastMonth, Value__c = 9, Score__c = 25, Weight__c = 50),
            new Measure_Result__c(Unique_Key__c = 'sum|b|1', Measure__c = cnt.Id, Quality_Site__c = beta, Period_Start__c = thisMonth, Value__c = 1, Score__c = 20, Weight__c = 50),
            new Measure_Result__c(Unique_Key__c = 'sum|u|1', Measure__c = cnt.Id, Period_Start__c = thisMonth, Value__c = 3, Score__c = 50, Weight__c = 50) };

        Test.startTest();
        Map<String, Object> s = (Map<String, Object>) new CqScorecardSummary().call(CqScorecardSummary.SUMMARY_ACTION, new Map<String, Object>());
        Test.stopTest();

        System.assertNotEquals(null, s);
        List<Object> sites = (List<Object>) s.get('sites');
        System.assertEquals(2, sites.size(), 'Unassigned is not a site on the card');
        System.assertEquals('Beta', ((Map<String, Object>) sites[0]).get('name'), 'the lowest score first when nothing is off track');
        if (Date.today().month() > 1) { System.assertEquals('up', ((Map<String, Object>) sites[1]).get('trend'), 'Alpha: 100 this month, 50 last month'); }
        System.assertEquals('No targets yet', ((Map<String, Object>) sites[0]).get('issue'));
        System.assertEquals(null, ((Map<String, Object>) sites[0]).get('area'), 'no warning: the scorecard opens on its first area');
        System.assertEquals(CqMeasureSetup.SOLUTION_COMPLAINT, CqScorecardSummary.areasByKey().get('Complaint_Count'));
        System.assertEquals('3 complaints have no site this year', s.get('noSite'));
        System.assertEquals(0, s.get('more'));
        System.assert(((String) s.get('tab')).endsWith('Site_Scorecard'));
        System.assertEquals(null, new CqScorecardSummary().call('something else', null));

        // what is wrong, in plain words
        CqSiteScorecard.Measure nc = new CqSiteScorecard.Measure();
        nc.key = 'NC_Count'; nc.name = '# of NCs'; nc.direction = 'Higher is worse';
        System.assertEquals('too many NCs this year', CqScorecardSummary.phrase(nc));
        CqSiteScorecard.Measure later = new CqSiteScorecard.Measure();
        later.key = 'Supplier_Rating'; later.name = 'Supplier Rating'; later.direction = 'Higher is better';
        System.assertEquals('too low: Supplier Rating', CqScorecardSummary.phrase(later));

        // worst first: Off track before At risk before the lowest score
        List<Map<String, Object>> rows = new List<Map<String, Object>>{
            new Map<String, Object>{ 'key' => '1', 'name' => 'Low', 'score' => 40, 'offTrack' => 0, 'atRisk' => 0 },
            new Map<String, Object>{ 'key' => '2', 'name' => 'Risky', 'score' => 90, 'offTrack' => 0, 'atRisk' => 1 },
            new Map<String, Object>{ 'key' => '3', 'name' => 'Off', 'score' => 95, 'offTrack' => 1, 'atRisk' => 0 } };
        List<Map<String, Object>> sorted = CqScorecardSummary.worstFirst(rows);
        System.assertEquals('Off', sorted[0].get('name'));
        System.assertEquals('Risky', sorted[1].get('name'));
        System.assertEquals('Low', sorted[2].get('name'));
    }

    // ---------------------------------------------------------------- the nightly job: one background step per year

    @IsTest
    static void nightlyJobRunsEachYearOnItsOwn() {
        Integer y = Date.today().year();   // no measures needed here: the engine itself is tested above
        Test.startTest();
        System.assertEquals(2, CqMeasureJob.runFor(Date.newInstance(y, 1, 15)), 'January: last year, and the new year');
        System.assertEquals(1, CqMeasureJob.runFor(Date.newInstance(y, 6, 2)), 'any other month: this year only');
        new CqMeasureJob().execute(null);
        System.assertNotEquals(null, CqMeasureJob.scheduleNightly());
        System.assertNotEquals(null, CqMeasureJob.scheduleNightly(), 'starting it again replaces it');
        CqMeasureJob.YearRun run = new CqMeasureJob.YearRun(y, Date.newInstance(y, 5, 1));
        System.assertEquals(y, run.year);
        Test.stopTest();   // the queued years run here
        System.assertEquals(1, [SELECT COUNT() FROM CronTrigger WHERE CronJobDetail.Name = :CqMeasureJob.JOB_NAME]);
    }

    @IsTest
    static void aManagerTurnsTheNightlyScoringOnAndOff() {
        Test.startTest();
        CqSiteScorecard.setNightly(false);
        System.assertEquals(null, CqMeasureJob.nextRun());
        CqSiteScorecard.setNightly(true);
        System.assertEquals(1, [SELECT COUNT() FROM CronTrigger WHERE CronJobDetail.Name = :CqMeasureJob.JOB_NAME]);
        CqSiteScorecard.setNightly(false);
        System.assertEquals(0, [SELECT COUNT() FROM CronTrigger WHERE CronJobDetail.Name = :CqMeasureJob.JOB_NAME]);
        Test.stopTest();
    }

    // ---------------------------------------------------------------- an NC's site: its own Location, else its batch's (Lou, 26 Dec 2026)

    @IsTest
    static void siteFallsBackToTheNextPath() {
        Id here = sid('Here'), batchSite = sid('Batch site');
        String paths = 'compliancequest__SQX_Location__r.Quality_Site__c, compliancequest__SQX_Part__r.Name';
        System.assertEquals(new List<String>{ 'compliancequest__SQX_Location__r.Quality_Site__c', 'compliancequest__SQX_Part__r.Name' },
            CqMeasureEngine.sitePaths(paths));
        System.assertEquals(0, CqMeasureEngine.sitePaths(null).size());

        compliancequest__SQX_Nonconformance__c withLocation = new compliancequest__SQX_Nonconformance__c();
        withLocation.putSObject('compliancequest__SQX_Location__r', new compliancequest__SQX_Location__c(Quality_Site__c = here));
        System.assertEquals(here, CqMeasureEngine.siteOf(withLocation, paths), 'the first path wins');

        // a Location with no Site, and nothing on the next path: Unassigned
        compliancequest__SQX_Nonconformance__c noSite = new compliancequest__SQX_Nonconformance__c();
        noSite.putSObject('compliancequest__SQX_Location__r', new compliancequest__SQX_Location__c());
        System.assertEquals(null, CqMeasureEngine.siteOf(noSite, paths));
        // no Location: the next path is used
        compliancequest__SQX_Nonconformance__c viaSecond = new compliancequest__SQX_Nonconformance__c();
        viaSecond.putSObject('compliancequest__SQX_Location__r', new compliancequest__SQX_Location__c(Quality_Site__c = batchSite));
        System.assertEquals(batchSite, CqMeasureEngine.siteOf(viaSecond, 'compliancequest__SQX_Supplier__r.Id, compliancequest__SQX_Location__r.Quality_Site__c'));

        // the NC default: Location first, then the batch's location when the NC has a batch link
        System.assertEquals(CqMeasureSetup.ncHasBatch()
            ? 'compliancequest__SQX_Location__r.Quality_Site__c, cqext__CQEBR_Batch__r.cqext__CQEBR_Location__r.Quality_Site__c'
            : 'compliancequest__SQX_Location__r.Quality_Site__c', CqMeasureSetup.ncSite());
        System.assert(CqMeasureSetup.ncScoreSite().startsWith('Nonconformance__r.compliancequest__SQX_Location__r.Quality_Site__c'));
    }
}
