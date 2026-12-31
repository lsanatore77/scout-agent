/**
 * CqSiteScorecard: what the Site Scorecard screen shows (Lou, 21 Dec 2026). One row per manufacturing site: its score for
 * the year (the weighted measure scores, out of 100), each measure's target, latest month and colour, and the monthly trend.
 * Managers can set up the default measures, set a manual target for a site that has no history yet, and recalculate.
 */
public with sharing class CqSiteScorecard {

    public class Measure {
        @AuraEnabled public String key; @AuraEnabled public String name; @AuraEnabled public String unit;
        @AuraEnabled public String direction; @AuraEnabled public Decimal weight; @AuraEnabled public String description;
        @AuraEnabled public Boolean isCount;      // counts take a manual target per year
        @AuraEnabled public Boolean canPattern;   // may have heavier and lighter months (Lou, 29 Dec 2026)
        @AuraEnabled public Boolean hasPattern;   // has them in the To year
    }
    public class Cell {
        public Id targetId;                       // the Measure Target the course is saved on
        @AuraEnabled public String key;
        @AuraEnabled public String target;        // shown target, or a dash
        @AuraEnabled public Decimal targetValue;
        @AuraEnabled public String status;        // Active, Baseline, Collecting, or none
        @AuraEnabled public String source;
        @AuraEnabled public String latest;        // latest month's value
        @AuraEnabled public String latestMonth;
        @AuraEnabled public Decimal yearTotal;    // count measures: the To year so far (Lou, 27 Dec 2026)
        @AuraEnabled public String yearTotalText; // e.g. 20 NCs this year
        @AuraEnabled public String color;         // latest month's colour
        @AuraEnabled public String band;
        @AuraEnabled public Decimal score;        // average monthly score so far this year
        @AuraEnabled public Decimal weight;
        @AuraEnabled public String notes;
        @AuraEnabled public String method;        // Automatic or Manual
        @AuraEnabled public Decimal manualValue;  // as typed (per year for counts)
        @AuraEnabled public Boolean ready;        // Manual, with enough history for Automatic
        @AuraEnabled public Decimal dataMonths;
        // course correction (Lou, 22 Dec 2026): the fixed target never changes; these show the way to the year-end KPI
        @AuraEnabled public String courseStatus;  // On track, At risk, Off track, or none
        @AuraEnabled public String courseNeeded;  // what the rest of the year needs, e.g. 7.8 complaints / month or fewer
        @AuraEnabled public String courseYtd;     // year to date against the target so far
        @AuraEnabled public String courseForecast;// where the year ends at this pace
        @AuraEnabled public Boolean courseReachable;  // false: the year's target can no longer be met
        @AuraEnabled public String courseNote;        // the year's allowance: used up, or how much is left
    }

    /** Course correction for one measure at one site. */
    public class Course {
        @AuraEnabled public String status; @AuraEnabled public String needed; @AuraEnabled public String ytd; @AuraEnabled public String forecast;
        @AuraEnabled public Decimal neededValue; @AuraEnabled public Decimal forecastValue; @AuraEnabled public Boolean reachable = true;
        @AuraEnabled public String note;   // "22 of 5 allowed this year", "1 NC left this year" (Lou, 27 Dec 2026)
    }

    public static final String ON_TRACK = 'On track', AT_RISK = 'At risk', OFF_TRACK = 'Off track';
    /** Worse than the year-end target by up to this share is At risk; more is Off track. */
    public static final Decimal AT_RISK_SHARE = 0.10;
    /** One month of the site's score calendar (Lou, 22 Dec 2026: all twelve months, January to December). */
    public class Point {
        @AuraEnabled public String label; @AuraEnabled public Integer score; @AuraEnabled public String color;
        @AuraEnabled public String state;   // Scored, In progress (scored so far), Not scored, Future
        @AuraEnabled public List<Part> parts = new List<Part>();   // what made the month's score (Lou, 27 Dec 2026)
    }
    /** One measure's result in one month: its value and the points it earned out of its weight. */
    public class Part {
        @AuraEnabled public String name; @AuraEnabled public String value;
        @AuraEnabled public Decimal points; @AuraEnabled public Decimal weight; @AuraEnabled public String color;
        @AuraEnabled public String target;    // what the month was scored against
        @AuraEnabled public String dropped;   // Best month or Worst month: left out of the year score (the option is on)
    }
    public class Site {
        @AuraEnabled public String key;          // the Site's Id, or Unassigned: what the buttons send back
        @AuraEnabled public Id siteId;           // the Site record (empty for Unassigned)
        @AuraEnabled public String name;
        @AuraEnabled public Integer score;
        @AuraEnabled public Integer plainScore;  // with every month counted, when the best and worst are dropped from score
        @AuraEnabled public String band;
        @AuraEnabled public String color;
        @AuraEnabled public List<Cell> cells = new List<Cell>();
        @AuraEnabled public List<Point> trend = new List<Point>();          // the To year's twelve months
        @AuraEnabled public List<CalendarYear> calendar = new List<CalendarYear>();   // every year in the range, oldest first
        @AuraEnabled public List<YearScore> yearScores = new List<YearScore>();
    }
    /** One year of a site's score calendar. */
    public class CalendarYear { @AuraEnabled public Integer year; @AuraEnabled public List<Point> months = new List<Point>(); }
    /** A site's score for one year of the range. */
    public class YearScore { @AuraEnabled public Integer year; @AuraEnabled public Integer score; @AuraEnabled public String band; @AuraEnabled public String color; }
    public class Card {
        @AuraEnabled public Integer year;              // the To year: targets, course correction and manual targets are for it
        @AuraEnabled public Integer fromYear;
        @AuraEnabled public Integer toYear;
        @AuraEnabled public Boolean isRange = false;
        @AuraEnabled public List<Integer> calculatedYears = new List<Integer>();   // years in the range with targets set
        @AuraEnabled public List<Measure> measures = new List<Measure>();
        @AuraEnabled public List<Site> sites = new List<Site>();
        @AuraEnabled public Boolean hasMeasures = false;
        @AuraEnabled public Boolean canManage = false;
        @AuraEnabled public Datetime lastRun;
        @AuraEnabled public String area;                // the solution shown, e.g. Complaint Management; blank = every measure
        @AuraEnabled public List<String> areas = new List<String>();   // the solutions with active measures, in measure order
        @AuraEnabled public Boolean dropBestWorst = false;   // each measure's best and worst finished month left out (Lou, 27 Dec 2026)
        @AuraEnabled public String dropChange;               // who last turned it on or off, and when
        @AuraEnabled public Datetime nextNightly;            // when the nightly scoring runs next; null when it is off (managers only)
        @AuraEnabled public Integer missingDefaults = 0; // default measures not in the org yet (e.g. the NC measures after an upgrade)
    }

    @AuraEnabled
    public static Card getScorecard(Integer year) { return getScorecardRange(year, year); }

    /**
     * The scorecard for a range of years (Lou, 22 Dec 2026), e.g. 2024 to 2026, or one year when From and To are the same.
     * The site score for the range averages every scored month, each against its own year's target, then weights the
     * measures as for one year. Each year's own score is also given. Targets and course correction are for the To year.
     */
    @AuraEnabled
    public static Card getScorecardRange(Integer fromYear, Integer toYear) { return getScorecardArea(fromYear, toYear, null); }

    /**
     * The scorecard for one area (Lou, 26 Dec 2026): Complaint Management or Nonconformance, each with its own site scores.
     * Blank shows every active measure. The Site record's summary (refreshSites) is always the score across every area.
     */
    @AuraEnabled
    public static Card getScorecardArea(Integer fromYear, Integer toYear, String area) {
        Card c = new Card();
        Integer thisYear = todayD.year();
        Integer y2 = toYear == null ? thisYear : toYear;
        Integer y1 = fromYear == null ? y2 : fromYear;
        if (y1 > y2) { Integer t = y1; y1 = y2; y2 = t; }
        if (y2 - y1 > 9) { throw new AuraHandledException('Pick a range of ten years or fewer.'); }
        c.fromYear = y1; c.toYear = y2; c.year = y2; c.isRange = y1 != y2;
        c.canManage = Schema.sObjectType.Quality_Measure__c.isCreateable();
        c.dropBestWorst = dropBestWorst();
        c.dropChange = dropChange();
        if (c.canManage) { c.nextNightly = CqMeasureJob.nextRun(); }
        List<Quality_Measure__c> ms = new List<Quality_Measure__c>();
        for (Quality_Measure__c m : CqMeasureEngine.activeMeasures()) {
            String sol = String.isBlank(m.Solution__c) ? CqMeasureSetup.SOLUTION_COMPLAINT : m.Solution__c;
            if (!c.areas.contains(sol)) { c.areas.add(sol); }
            if (String.isBlank(area) || sol == area) { ms.add(m); }
        }
        c.area = area;
        if (c.canManage) { c.missingDefaults = CqMeasureSetup.missingDefaults(); }
        c.hasMeasures = !ms.isEmpty();
        Map<Id, Quality_Measure__c> byId = new Map<Id, Quality_Measure__c>(ms);
        Map<Id, List<Decimal>> patterns = CqMonthPattern.factors(byId.keySet(), y2);
        for (Quality_Measure__c m : ms) {
            Measure x = new Measure();
            x.key = m.Measure_Key__c; x.name = m.Name; x.unit = m.Unit__c; x.direction = m.Direction__c; x.weight = m.Weight__c;
            x.description = m.Description__c; x.isCount = m.Kind__c == 'Count' || m.Kind__c == 'Late Count';
            x.canPattern = m.Kind__c == 'Count'; x.hasPattern = x.canPattern && patterns.containsKey(m.Id);
            c.measures.add(x);
        }
        Set<Integer> calc = new Set<Integer>();
        Map<String, Map<Id, Measure_Target__c>> targets = new Map<String, Map<Id, Measure_Target__c>>();
        Set<String> siteNames = new Set<String>();
        for (Measure_Target__c t : [SELECT Id, Measure__c, Quality_Site__c, Target__c, Status__c, Source__c, Notes__c, Set_On__c, Target_Method__c, Manual_Target__c, Ready_For_Automatic__c, Data_Months__c, Year__c
                                    FROM Measure_Target__c WHERE Year__c >= :y1 AND Year__c <= :y2 AND Measure__c IN :byId.keySet()]) {
            calc.add(Integer.valueOf(t.Year__c));   // Year is a number field, which SOQL cannot group by
            String sk = CqMeasureEngine.siteKeyOf(t.Quality_Site__c);
            siteNames.add(sk);
            if (t.Year__c != y2) { continue; }   // the cells show the To year's targets
            if (!targets.containsKey(sk)) { targets.put(sk, new Map<Id, Measure_Target__c>()); }
            targets.get(sk).put(t.Measure__c, t);
            if (c.lastRun == null || t.Set_On__c > c.lastRun) { c.lastRun = t.Set_On__c; }
        }
        c.calculatedYears = new List<Integer>(calc);
        c.calculatedYears.sort();
        Date rStart = Date.newInstance(y1, 1, 1), rEnd = Date.newInstance(y2, 12, 1);
        Map<String, Map<Id, List<Measure_Result__c>>> results = new Map<String, Map<Id, List<Measure_Result__c>>>();
        for (Measure_Result__c r : [SELECT Measure__c, Quality_Site__c, Period_Start__c, Value__c, Score__c, Weight__c, Color__c, Band__c, Month_Target__c
                                    FROM Measure_Result__c WHERE Measure__c IN :byId.keySet() AND Period_Start__c >= :rStart AND Period_Start__c <= :rEnd
                                    ORDER BY Period_Start__c]) {
            String sk = CqMeasureEngine.siteKeyOf(r.Quality_Site__c);
            if (!results.containsKey(sk)) { results.put(sk, new Map<Id, List<Measure_Result__c>>()); }
            if (!results.get(sk).containsKey(r.Measure__c)) { results.get(sk).put(r.Measure__c, new List<Measure_Result__c>()); }
            results.get(sk).get(r.Measure__c).add(r);
        }
        siteNames.addAll(results.keySet());
        // site keys are Site Ids (or Unassigned): show the Site names, in name order, Unassigned last
        Set<Id> siteIds = new Set<Id>();
        for (String sk : siteNames) { Id sid = CqMeasureEngine.siteIdOf(sk); if (sid != null) { siteIds.add(sid); } }
        Map<Id, Quality_Site__c> siteRecs = new Map<Id, Quality_Site__c>([SELECT Id, Name FROM Quality_Site__c WHERE Id IN :siteIds]);
        Map<String, String> nameOf = new Map<String, String>();
        List<String> order = new List<String>();
        for (String sk : siteNames) {
            if (sk == CqMeasureEngine.UNASSIGNED) { continue; }
            Quality_Site__c rec = siteRecs.get(CqMeasureEngine.siteIdOf(sk));
            nameOf.put(sk, rec == null ? 'Site not found' : rec.Name);
            order.add(nameOf.get(sk) + '\n' + sk);
        }
        order.sort();
        List<String> sorted = new List<String>();
        for (String o : order) { sorted.add(o.substringAfter('\n')); }
        if (siteNames.contains(CqMeasureEngine.UNASSIGNED)) { sorted.add(CqMeasureEngine.UNASSIGNED); nameOf.put(CqMeasureEngine.UNASSIGNED, CqMeasureEngine.UNASSIGNED); }

        Date thisMonth = todayD.toStartOfMonth();
        for (String sn : sorted) {
            Site s = new Site();
            s.key = sn; s.siteId = CqMeasureEngine.siteIdOf(sn); s.name = nameOf.get(sn);
            Decimal earned = 0, possible = 0, plainEarned = 0;
            Map<Integer, Decimal[]> byYear = new Map<Integer, Decimal[]>();   // year -> earned, possible
            Map<Date, Decimal[]> byMonth = new Map<Date, Decimal[]>();
            Map<Date, Map<Id, Part>> partsByMonth = new Map<Date, Map<Id, Part>>();
            for (Quality_Measure__c m : ms) {
                Cell cell = new Cell();
                cell.key = m.Measure_Key__c; cell.weight = m.Weight__c;
                Measure_Target__c t = targets.containsKey(sn) ? targets.get(sn).get(m.Id) : null;
                if (t != null) {
                    cell.targetId = t.Id; cell.status = t.Status__c; cell.source = t.Source__c; cell.notes = t.Notes__c; cell.targetValue = t.Target__c;
                    cell.method = t.Target_Method__c == null ? CqMeasureEngine.METHOD_AUTO : t.Target_Method__c;
                    cell.manualValue = t.Manual_Target__c; cell.ready = t.Ready_For_Automatic__c == true; cell.dataMonths = t.Data_Months__c;
                    Boolean isCount = m.Kind__c == 'Count' || m.Kind__c == 'Late Count';
                    cell.target = t.Target__c == null ? '—' : show(t.Target__c, m.Unit__c) + (isCount ? ' / month' + (m.Kind__c == 'Count' && patterns.containsKey(m.Id) ? ' on average' : '') : '');
                } else { cell.target = '—'; cell.method = CqMeasureEngine.METHOD_AUTO; cell.ready = false; }
                List<Measure_Result__c> rs = results.containsKey(sn) && results.get(sn).containsKey(m.Id) ? results.get(sn).get(m.Id) : new List<Measure_Result__c>();
                List<Measure_Result__c> toYearRows = new List<Measure_Result__c>();
                Decimal sum = 0; Integer n = 0;                   // the whole range
                Decimal plainSum = 0; Integer plainN = 0;         // the whole range, every month counted
                Decimal ySum = 0; Integer yN = 0;                 // the To year: Score so far
                Map<Integer, Decimal[]> perYear = new Map<Integer, Decimal[]>();
                Map<Integer, String> dropped = c.dropBestWorst ? bestAndWorst(rs, thisMonth) : new Map<Integer, String>();
                for (Integer ri = 0; ri < rs.size(); ri++) {
                    Measure_Result__c r = rs[ri];
                    Integer ry = r.Period_Start__c.year();
                    Part part = new Part();
                    part.name = m.Name; part.value = show(r.Value__c, m.Unit__c); part.color = r.Color__c;
                    part.points = r.Score__c == null ? null : r.Score__c.setScale(1); part.weight = r.Weight__c;
                    part.target = r.Month_Target__c == null ? null : m.Kind__c == 'Late Count' ? 'None late' : show(r.Month_Target__c, m.Unit__c);
                    part.dropped = dropped.get(ri);
                    if (!partsByMonth.containsKey(r.Period_Start__c)) { partsByMonth.put(r.Period_Start__c, new Map<Id, Part>()); }
                    partsByMonth.get(r.Period_Start__c).put(m.Id, part);
                    if (ry == y2) {
                        toYearRows.add(r);
                        cell.latest = show(r.Value__c, m.Unit__c);
                        cell.latestMonth = Datetime.newInstance(r.Period_Start__c, Time.newInstance(12, 0, 0, 0)).format('MMM yyyy');
                        cell.color = r.Color__c; cell.band = r.Band__c;
                    }
                    if (r.Score__c == null) { continue; }
                    plainSum += r.Score__c; plainN++;
                    if (!byMonth.containsKey(r.Period_Start__c)) { byMonth.put(r.Period_Start__c, new Decimal[]{ 0, 0 }); }
                    byMonth.get(r.Period_Start__c)[0] += r.Score__c;     // each month on its own: always every measure
                    byMonth.get(r.Period_Start__c)[1] += (r.Weight__c == null ? 0 : r.Weight__c);
                    if (part.dropped != null) { continue; }               // left out of the year score only
                    sum += r.Score__c; n++;
                    if (ry == y2) { ySum += r.Score__c; yN++; }
                    if (!perYear.containsKey(ry)) { perYear.put(ry, new Decimal[]{ 0, 0 }); }
                    perYear.get(ry)[0] += r.Score__c; perYear.get(ry)[1] += 1;
                }
                if (m.Kind__c == 'Count') {   // a late count says its year total in the course note instead
                    Decimal tot = 0;
                    for (Measure_Result__c r : toYearRows) { tot += r.Value__c == null ? 0 : r.Value__c; }
                    if (!toYearRows.isEmpty()) { cell.yearTotal = tot; cell.yearTotalText = show(tot, m.Unit__c) + (y2 == todayD.year() ? ' this year' : ' in ' + y2); }
                }
                Course co = courseOf(m, cell.targetValue, toYearRows, m.Kind__c == 'Count' ? patterns.get(m.Id) : null);
                if (co != null) { cell.courseStatus = co.status; cell.courseNeeded = co.needed; cell.courseYtd = co.ytd; cell.courseForecast = co.forecast;
                                  cell.courseReachable = co.reachable; cell.courseNote = co.note; }
                if (yN > 0) { cell.score = (ySum / yN).setScale(1); }
                Decimal w = m.Weight__c == null ? 0 : m.Weight__c;
                if (n > 0) { earned += sum / n; possible += w; }
                if (plainN > 0) { plainEarned += plainSum / plainN; }
                for (Integer ry : perYear.keySet()) {
                    if (!byYear.containsKey(ry)) { byYear.put(ry, new Decimal[]{ 0, 0 }); }
                    byYear.get(ry)[0] += perYear.get(ry)[0] / perYear.get(ry)[1];
                    byYear.get(ry)[1] += w;
                }
                s.cells.add(cell);
            }
            if (possible > 0) {
                s.score = Integer.valueOf((earned / possible * 100).round(System.RoundingMode.HALF_UP));
                s.band = bandOf(s.score);
                s.color = colorOfScore(s.score);
                if (c.dropBestWorst) { s.plainScore = Integer.valueOf((plainEarned / possible * 100).round(System.RoundingMode.HALF_UP)); }
            }
            for (Integer yr = y1; yr <= y2; yr++) {
                YearScore ys = new YearScore();
                ys.year = yr;
                Decimal[] v = byYear.get(yr);
                if (v != null && v[1] > 0) {
                    ys.score = Integer.valueOf((v[0] / v[1] * 100).round(System.RoundingMode.HALF_UP));
                    ys.band = bandOf(ys.score); ys.color = colorOfScore(ys.score);
                }
                s.yearScores.add(ys);
                CalendarYear cy = new CalendarYear();
                cy.year = yr;
                for (Integer mo = 1; mo <= 12; mo++) {           // the whole year, so empty months show too
                    Date d = Date.newInstance(yr, mo, 1);
                    Point p = new Point();
                    p.label = monthName(mo);
                    Decimal[] mv = byMonth.get(d);
                    // every measure, every month up to now: "No data" where it has nothing, so nothing looks forgotten (Lou, 27 Dec 2026)
                    if (d <= thisMonth) {
                        Map<Id, Part> got = partsByMonth.containsKey(d) ? partsByMonth.get(d) : new Map<Id, Part>();
                        for (Quality_Measure__c m : ms) {
                            if (got.containsKey(m.Id)) { p.parts.add(got.get(m.Id)); continue; }
                            Part none = new Part();
                            none.name = m.Name; none.value = 'No data'; none.weight = m.Weight__c;
                            p.parts.add(none);
                        }
                    }
                    if (mv != null && mv[1] != 0) {
                        p.score = Integer.valueOf((mv[0] / mv[1] * 100).round(System.RoundingMode.HALF_UP));
                        p.color = colorOfScore(p.score);
                        p.state = d == thisMonth ? 'In progress' : 'Scored';
                    } else {
                        p.state = d > thisMonth ? 'Future' : 'Not scored';
                    }
                    cy.months.add(p);
                }
                s.calendar.add(cy);
                if (yr == y2) { s.trend = cy.months; }
            }
            c.sites.add(s);
        }
        return c;
    }

    /** Adds the default measures that are not there yet (managers): the six Complaint and four NC measures. */
    @AuraEnabled
    public static Integer setupMeasures() {
        requireManager();
        return CqMeasureSetup.loadDefaults();
    }

    /** Sets the year's targets and scores the months so far (managers). */
    @AuraEnabled
    public static Card recalculate(Integer year) {
        requireManager();
        Integer y = year == null ? Date.today().year() : year;
        Date through = y == Date.today().year() ? Date.today() : Date.newInstance(y, 12, 1);
        CqMeasureEngine.run(y, through);
        return saveSummary(y);
    }

    /** Months a year needs, finished, before its best and worst are dropped: fewer would leave too little to judge. */
    public static final Integer DROP_MIN_MONTHS = 6;

    /** Whether the best and worst months are dropped from the year score (Scorecard Settings, off unless a manager turns it on). */
    public static Boolean dropBestWorst() {
        Scorecard_Settings__c st = Scorecard_Settings__c.getOrgDefaults();
        return st != null && st.Drop_Best_And_Worst__c == true;
    }

    /** "Turned on by Lou Sanatore, 27 Dec 2026": the last change to the option, for the auditor (Lou, 27 Dec 2026). */
    public static String dropChange() {
        Scorecard_Settings__c st = Scorecard_Settings__c.getOrgDefaults();
        if (st == null || st.Drop_Changed_On__c == null) { return null; }
        return (st.Drop_Best_And_Worst__c == true ? 'Turned on' : 'Turned off')
            + (String.isBlank(st.Drop_Changed_By__c) ? '' : ' by ' + st.Drop_Changed_By__c)
            + ', ' + st.Drop_Changed_On__c.format('d MMM yyyy');
    }

    /**
     * One measure's results at one site: for each year with at least DROP_MIN_MONTHS finished, scored months, its best and
     * its worst month (index -> Best month / Worst month). The month in progress is never dropped. Ties: the earliest.
     */
    @TestVisible
    static Map<Integer, String> bestAndWorst(List<Measure_Result__c> rs, Date thisMonth) {
        Map<Integer, List<Integer>> byYr = new Map<Integer, List<Integer>>();
        for (Integer i = 0; i < rs.size(); i++) {
            Measure_Result__c r = rs[i];
            if (r.Score__c == null || r.Period_Start__c >= thisMonth) { continue; }
            Integer yr = r.Period_Start__c.year();
            if (!byYr.containsKey(yr)) { byYr.put(yr, new List<Integer>()); }
            byYr.get(yr).add(i);
        }
        Map<Integer, String> out = new Map<Integer, String>();
        for (List<Integer> idx : byYr.values()) {
            if (idx.size() < DROP_MIN_MONTHS) { continue; }
            Integer hi = idx[0];
            for (Integer i : idx) { if (rs[i].Score__c > rs[hi].Score__c) { hi = i; } }
            Integer lo;
            for (Integer i : idx) { if (i != hi && (lo == null || rs[i].Score__c < rs[lo].Score__c)) { lo = i; } }
            out.put(hi, 'Best month');
            out.put(lo, 'Worst month');
        }
        return out;
    }

    /** Turns dropping the best and worst month on or off for everyone (managers), and puts the new scores on the Sites. */
    @AuraEnabled
    public static Card setDropBestWorst(Boolean value, Integer fromYear, Integer toYear, String area) {
        requireManager();
        Scorecard_Settings__c st = Scorecard_Settings__c.getOrgDefaults();
        if (st == null) { st = new Scorecard_Settings__c(); }
        if (st.Id == null) { st.SetupOwnerId = UserInfo.getOrganizationId(); }
        st.Drop_Best_And_Worst__c = value == true;
        st.Drop_Changed_By__c = UserInfo.getName();
        st.Drop_Changed_On__c = Datetime.now();
        upsert st;
        refreshSites(getScorecard(todayD.year()));
        return getScorecardArea(fromYear, toYear, area);
    }

    /** Turns the nightly scoring on or off (managers). Returns when it runs next, or null when it is off. */
    @AuraEnabled
    public static Datetime setNightly(Boolean value) {
        requireManager();
        try {
            if (value == true) { CqMeasureJob.scheduleNightly(); } else { CqMeasureJob.stopNightly(); }
        } catch (Exception e) {
            AuraHandledException a = new AuraHandledException('The nightly scoring was not changed: ' + e.getMessage());
            a.setMessage('The nightly scoring was not changed: ' + e.getMessage());
            throw a;
        }
        return CqMeasureJob.nextRun();
    }

    /**
     * After a year is scored: saves each measure's course (On track, At risk, Off track) on its Measure Target, for reports
     * and the CRM Analytics dashboard (Lou, 29 Dec 2026), and this year's scores on the Site records.
     */
    public static Card saveSummary(Integer year) {
        Card c = getScorecard(year);
        List<Measure_Target__c> ups = new List<Measure_Target__c>();
        for (Site s : c.sites) {
            for (Cell cell : s.cells) {
                if (cell.targetId != null) { ups.add(new Measure_Target__c(Id = cell.targetId, Course_Status__c = cell.courseStatus)); }
            }
        }
        if (!ups.isEmpty()) { update ups; }
        if (year == todayD.year()) { refreshSites(c); }
        return c;
    }

    /** Puts this year's scores on each Site record (score, band, colour, on track / at risk / off track, when). */
    @TestVisible
    static void refreshSites(Card c) {
        List<Quality_Site__c> ups = new List<Quality_Site__c>();
        for (Site s : c.sites) {
            if (s.siteId == null) { continue; }
            Integer onT = 0, risk = 0, off = 0;
            for (Cell cell : s.cells) {
                if (cell.courseStatus == ON_TRACK) { onT++; } else if (cell.courseStatus == AT_RISK) { risk++; } else if (cell.courseStatus == OFF_TRACK) { off++; }
            }
            ups.add(new Quality_Site__c(Id = s.siteId, Score__c = s.score, Band__c = s.band, Color__c = s.color, Score_Year__c = c.toYear,
                On_Track__c = onT, At_Risk__c = risk, Off_Track__c = off, Last_Calculated__c = Datetime.now()));
        }
        if (!ups.isEmpty()) { update ups; }
    }

    /** A manager's target for one measure at one site, for a site with no history yet (or to override it). Blank clears it. */
    @AuraEnabled
    public static Card setManualTarget(String measureKey, String site, Integer year, Decimal value) {
        requireManager();
        Quality_Measure__c m = [SELECT Id FROM Quality_Measure__c WHERE Measure_Key__c = :measureKey LIMIT 1];
        String key = measureKey + '|' + site + '|' + year;
        Measure_Target__c t = new Measure_Target__c(Unique_Key__c = key, Measure__c = m.Id, Quality_Site__c = siteOf(site), Year__c = year, Manual_Target__c = value,
            Target_Method__c = CqMeasureEngine.METHOD_MANUAL);
        upsert t Measure_Target__c.Unique_Key__c;
        return recalculate(year);
    }

    /** Automatic (calculated from history) or Manual (the manager's target), for one measure at one site for the year. */
    @AuraEnabled
    public static Card setTargetMethod(String measureKey, String site, Integer year, String method) {
        requireManager();
        if (method != CqMeasureEngine.METHOD_AUTO && method != CqMeasureEngine.METHOD_MANUAL) { throw new AuraHandledException('Choose Automatic or Manual.'); }
        Quality_Measure__c m = [SELECT Id FROM Quality_Measure__c WHERE Measure_Key__c = :measureKey LIMIT 1];
        Measure_Target__c t = new Measure_Target__c(Unique_Key__c = measureKey + '|' + site + '|' + year, Measure__c = m.Id, Quality_Site__c = siteOf(site),
            Year__c = year, Target_Method__c = method);
        upsert t Measure_Target__c.Unique_Key__c;
        return recalculate(year);
    }

    /** A count measure's heavier and lighter months for a year (Lou, 29 Dec 2026). */
    @AuraEnabled
    public static CqMonthPattern.View getMonthPattern(String measureKey, Integer year) {
        return CqMonthPattern.viewOf(measureOf(measureKey), year);
    }

    /**
     * Saves a count measure's heavier and lighter months, from the year given on, for every site (managers). This year is
     * scored again at once; next year is used when its months are scored. percents: the twelve numbers as a JSON list.
     */
    @AuraEnabled
    public static void saveMonthPattern(String measureKey, Integer year, String percents) {
        requireManager();
        try { CqMonthPattern.save(measureOf(measureKey), year, (List<Decimal>) JSON.deserialize(percents, List<Decimal>.class), todayD.year()); }
        catch (CqMonthPattern.PatternException e) {
            AuraHandledException a = new AuraHandledException(e.getMessage());
            a.setMessage(e.getMessage());
            throw a;
        }
        if (year == todayD.year()) { recalculate(year); }
    }

    static Quality_Measure__c measureOf(String key) {
        List<Quality_Measure__c> ms = [SELECT Id, Measure_Key__c, Kind__c FROM Quality_Measure__c WHERE Measure_Key__c = :key LIMIT 1];
        if (ms.isEmpty()) { throw new AuraHandledException('That measure was not found.'); }
        return ms[0];
    }

    /** The Site lookup for a site key sent by the screen (a Site Id, or Unassigned). */
    static Id siteOf(String site) {
        try { return CqMeasureEngine.siteIdOf(site); }
        catch (Exception e) { throw new AuraHandledException('That site was not found.'); }
    }

    static void requireManager() {
        if (!Schema.sObjectType.Quality_Measure__c.isCreateable()) {
            throw new AuraHandledException('Only a quality manager can change the scorecard.');
        }
    }

    /** The site score's bands (Strong 85+, Good 70-84, Needs work under 70). Kept here so the scorecard stands on its own. */
    @TestVisible
    static String bandOf(Integer score) { return score >= 85 ? 'Strong' : (score >= 70 ? 'Good' : 'Needs work'); }

    static String colorOfScore(Integer score) { return score >= 85 ? 'Green' : (score >= 70 ? 'Yellow' : 'Red'); }

    /** Today, for the course correction; tests set it. */
    @TestVisible static Date todayD = Date.today();

    /**
     * The way to the year-end KPI, worked out from this year's months. The fixed monthly target is never changed.
     * Finished months set the pace. The month in progress is still open: it counts as one of the months left, and for
     * counts what has happened in it so far is already in the year's total.
     *  - Counts: year KPI = 12 x the monthly target. Forecast = total of the finished months, at the same pace, for 12 months.
     *    Needed = (year KPI - total so far) / months left.
     *  - Averages and rates: every finished month counts the same. Forecast = their average.
     *    Needed = (target x (finished months with data + months left) - their sum) / months left.
     * On track: the forecast is at or better than the KPI. At risk: worse by up to 10%. Off track: worse by more, or the
     * KPI can no longer be reached. Months run from January.
     */
    @TestVisible
    static Course courseOf(Quality_Measure__c m, Decimal target, List<Measure_Result__c> rs) { return courseOf(m, target, rs, null); }

    /** With heavier and lighter months, the finished months are judged on the share of the year they were expected to take. */
    @TestVisible
    static Course courseOf(Quality_Measure__c m, Decimal target, List<Measure_Result__c> rs, List<Decimal> pattern) {
        if (target == null || rs == null) { return null; }
        Boolean isCount = m.Kind__c == 'Count' || m.Kind__c == 'Late Count';
        Boolean better = m.Direction__c == CqMeasureEngine.HIGHER_BETTER;
        Decimal doneSum = 0, openSum = 0; Integer doneData = 0, finished = 0;
        Boolean hasData = false;
        for (Measure_Result__c r : rs) {
            if (r.Value__c == null || r.Period_Start__c == null) { continue; }
            hasData = true;
            Boolean open = r.Period_Start__c.year() == todayD.year() && r.Period_Start__c.month() == todayD.month();
            if (open) { openSum += r.Value__c; continue; }
            doneSum += r.Value__c; doneData++;
            finished = Math.max(finished, r.Period_Start__c.month());
        }
        if (!hasData) { return null; }
        Integer left = 12 - finished;               // includes the month in progress
        String u = m.Unit__c;
        Course c = new Course();
        Decimal kpi = isCount ? target * 12 : target;
        Decimal pace;
        if (isCount) {
            Decimal total = doneSum + openSum;
            Decimal used = CqMonthPattern.through(pattern, finished);   // finished months, or their share of the year with a pattern
            if (used > 0) { pace = doneSum / used * 12; }
            c.ytd = show(total, u) + ' so far' + (openSum > 0 ? ' (' + show(openSum, u) + ' this month)' : '')
                + (finished > 0 ? ', target through ' + monthName(finished) + ' ' + show(target * used, u) : '');
            c.forecast = pace == null ? 'Forecast after the first full month' : 'On pace for ' + show(pace, u) + ', year target ' + show(kpi, u);
            if (left > 0) { c.neededValue = (kpi - total) / left; }
            else { c.reachable = better ? total >= kpi : total <= kpi; }
            if (!better && total > kpi) { c.reachable = false; }   // already over the year's KPI
            // the year's allowance (Lou, 27 Dec 2026): used up, or what is left, in whole records
            if (m.Kind__c == 'Late Count') {
                // late is never an allowance (Lou, 27 Dec 2026): say how many were late, not how many are "left"
                c.note = show(total, u) + ' late this year';
            } else if (!better) {
                Decimal allowed = kpi.round(System.RoundingMode.HALF_UP);   // the year target as shown, e.g. 0.4 a month is 5 a year
                c.note = total > kpi ? show(total, u).substringBefore(' ') + ' of ' + show(allowed, u) + ' allowed this year'
                    : (left > 0 ? show(allowed - total, u) + ' left this year' : null);
            } else if (total >= kpi) { c.note = 'Year target already reached'; }
        } else {
            if (doneData > 0) { pace = doneSum / doneData; }
            c.ytd = pace == null ? 'No finished month yet' : 'Average so far ' + show(pace, u) + ', target ' + show(target, u);
            c.forecast = pace == null ? 'Forecast after the first full month' : 'Year average at this pace: ' + show(pace, u);
            if (left > 0) { c.neededValue = (target * (doneData + left) - doneSum) / left; }
            else { c.reachable = better ? pace >= kpi : pace <= kpi; }
            Boolean bounded = u == '%' || u == 'points';
            if (c.neededValue != null && (!better && c.neededValue < 0 || better && bounded && c.neededValue > 100)) { c.reachable = false; }
        }
        c.forecastValue = pace;
        if (c.reachable && pace != null) {
            Decimal worse = better ? kpi - pace : pace - kpi;
            Decimal share = kpi == 0 ? (worse > 0 ? 1 : 0) : worse / kpi.abs();
            c.status = share > AT_RISK_SHARE ? OFF_TRACK : (share > 0 ? AT_RISK : ON_TRACK);
        } else if (!c.reachable) {
            c.status = OFF_TRACK;
        }
        if (left == 0) {
            c.needed = c.reachable ? 'Year complete: target met' : 'Year complete: target missed';
        } else if (!c.reachable) {
            c.needed = 'Year-end target can\'t be reached';
        } else if (better && c.neededValue <= 0) {
            c.needed = 'Year target already reached';
        } else {
            String limitWord = better ? ' or more' : (isCount ? ' or fewer' : ' or less');
            c.needed = left == 1
                ? monthName(12) + ': ' + show(c.neededValue, u) + limitWord          // only December left: no "per month" (Lou, 26 Dec 2026)
                : 'Rest of year: ' + (pattern == null ? '' : 'average ') + show(c.neededValue, u) + (isCount ? ' / month' : '') + limitWord;
        }
        return c;
    }

    static String monthName(Integer month) { return Datetime.newInstance(Date.newInstance(2000, month, 1), Time.newInstance(12, 0, 0, 0)).format('MMM'); }

    public static String show(Decimal v, String unit) {
        if (v == null) { return '—'; }
        Decimal r = v.setScale(v.abs() >= 100 || v.scale() == 0 || v == v.round() ? 0 : 1, System.RoundingMode.HALF_UP);
        String one = unit != null && r.abs() == 1 && unit.length() > 1 && unit.endsWith('s') ? unit.left(unit.length() - 1) : unit;   // 1 complaint, 1 day
        String u = String.isBlank(unit) ? '' : (unit == '%' ? '%' : ' ' + one);
        return r.format() + u;
    }
}
