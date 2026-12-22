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
    }
    public class Cell {
        @AuraEnabled public String key;
        @AuraEnabled public String target;        // shown target, or a dash
        @AuraEnabled public Decimal targetValue;
        @AuraEnabled public String status;        // Active, Baseline, Collecting, or none
        @AuraEnabled public String source;
        @AuraEnabled public String latest;        // latest month's value
        @AuraEnabled public String latestMonth;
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
    }

    /** Course correction for one measure at one site. */
    public class Course {
        @AuraEnabled public String status; @AuraEnabled public String needed; @AuraEnabled public String ytd; @AuraEnabled public String forecast;
        @AuraEnabled public Decimal neededValue; @AuraEnabled public Decimal forecastValue; @AuraEnabled public Boolean reachable = true;
    }

    public static final String ON_TRACK = 'On track', AT_RISK = 'At risk', OFF_TRACK = 'Off track';
    /** Worse than the year-end target by up to this share is At risk; more is Off track. */
    public static final Decimal AT_RISK_SHARE = 0.10;
    /** One month of the site's score calendar (Lou, 22 Dec 2026: all twelve months, January to December). */
    public class Point {
        @AuraEnabled public String label; @AuraEnabled public Integer score; @AuraEnabled public String color;
        @AuraEnabled public String state;   // Scored, In progress (scored so far), Not scored, Future
    }
    public class Site {
        @AuraEnabled public String name;
        @AuraEnabled public Integer score;
        @AuraEnabled public String band;
        @AuraEnabled public String color;
        @AuraEnabled public List<Cell> cells = new List<Cell>();
        @AuraEnabled public List<Point> trend = new List<Point>();
    }
    public class Card {
        @AuraEnabled public Integer year;
        @AuraEnabled public List<Measure> measures = new List<Measure>();
        @AuraEnabled public List<Site> sites = new List<Site>();
        @AuraEnabled public Boolean hasMeasures = false;
        @AuraEnabled public Boolean canManage = false;
        @AuraEnabled public Datetime lastRun;
    }

    @AuraEnabled
    public static Card getScorecard(Integer year) {
        Card c = new Card();
        c.year = year == null ? Date.today().year() : year;
        c.canManage = Schema.sObjectType.Quality_Measure__c.isCreateable();
        List<Quality_Measure__c> ms = CqMeasureEngine.activeMeasures();
        c.hasMeasures = !ms.isEmpty();
        Map<Id, Quality_Measure__c> byId = new Map<Id, Quality_Measure__c>(ms);
        for (Quality_Measure__c m : ms) {
            Measure x = new Measure();
            x.key = m.Measure_Key__c; x.name = m.Name; x.unit = m.Unit__c; x.direction = m.Direction__c; x.weight = m.Weight__c;
            x.description = m.Description__c; x.isCount = m.Kind__c == 'Count' || m.Kind__c == 'Late Count';
            c.measures.add(x);
        }
        Date yStart = Date.newInstance(c.year, 1, 1), yEnd = Date.newInstance(c.year, 12, 1);
        Map<String, Map<Id, Measure_Target__c>> targets = new Map<String, Map<Id, Measure_Target__c>>();
        for (Measure_Target__c t : [SELECT Id, Measure__c, Site__c, Target__c, Status__c, Source__c, Notes__c, Set_On__c, Target_Method__c, Manual_Target__c, Ready_For_Automatic__c, Data_Months__c
                                    FROM Measure_Target__c WHERE Year__c = :c.year AND Measure__c IN :byId.keySet()]) {
            if (!targets.containsKey(t.Site__c)) { targets.put(t.Site__c, new Map<Id, Measure_Target__c>()); }
            targets.get(t.Site__c).put(t.Measure__c, t);
            if (c.lastRun == null || t.Set_On__c > c.lastRun) { c.lastRun = t.Set_On__c; }
        }
        Map<String, Map<Id, List<Measure_Result__c>>> results = new Map<String, Map<Id, List<Measure_Result__c>>>();
        for (Measure_Result__c r : [SELECT Measure__c, Site__c, Period_Start__c, Value__c, Score__c, Weight__c, Color__c, Band__c
                                    FROM Measure_Result__c WHERE Measure__c IN :byId.keySet() AND Period_Start__c >= :yStart AND Period_Start__c <= :yEnd
                                    ORDER BY Period_Start__c]) {
            if (!results.containsKey(r.Site__c)) { results.put(r.Site__c, new Map<Id, List<Measure_Result__c>>()); }
            if (!results.get(r.Site__c).containsKey(r.Measure__c)) { results.get(r.Site__c).put(r.Measure__c, new List<Measure_Result__c>()); }
            results.get(r.Site__c).get(r.Measure__c).add(r);
        }
        Set<String> siteNames = new Set<String>(targets.keySet());
        siteNames.addAll(results.keySet());
        List<String> sorted = new List<String>(siteNames);
        sorted.sort();
        if (siteNames.contains(CqMeasureEngine.UNASSIGNED)) { sorted.remove(sorted.indexOf(CqMeasureEngine.UNASSIGNED)); sorted.add(CqMeasureEngine.UNASSIGNED); }

        for (String sn : sorted) {
            Site s = new Site();
            s.name = sn;
            Decimal earned = 0, possible = 0;
            Map<Date, Decimal[]> byMonth = new Map<Date, Decimal[]>();
            for (Quality_Measure__c m : ms) {
                Cell cell = new Cell();
                cell.key = m.Measure_Key__c; cell.weight = m.Weight__c;
                Measure_Target__c t = targets.containsKey(sn) ? targets.get(sn).get(m.Id) : null;
                if (t != null) {
                    cell.status = t.Status__c; cell.source = t.Source__c; cell.notes = t.Notes__c; cell.targetValue = t.Target__c;
                    cell.method = t.Target_Method__c == null ? CqMeasureEngine.METHOD_AUTO : t.Target_Method__c;
                    cell.manualValue = t.Manual_Target__c; cell.ready = t.Ready_For_Automatic__c == true; cell.dataMonths = t.Data_Months__c;
                    Boolean isCount = m.Kind__c == 'Count' || m.Kind__c == 'Late Count';
                    cell.target = t.Target__c == null ? '—' : show(t.Target__c, m.Unit__c) + (isCount ? ' / month' : '');
                } else { cell.target = '—'; cell.method = CqMeasureEngine.METHOD_AUTO; cell.ready = false; }
                List<Measure_Result__c> rs = results.containsKey(sn) && results.get(sn).containsKey(m.Id) ? results.get(sn).get(m.Id) : new List<Measure_Result__c>();
                Decimal sum = 0; Integer n = 0;
                for (Measure_Result__c r : rs) {
                    cell.latest = show(r.Value__c, m.Unit__c);
                    cell.latestMonth = Datetime.newInstance(r.Period_Start__c, Time.newInstance(12, 0, 0, 0)).format('MMM yyyy');
                    cell.color = r.Color__c; cell.band = r.Band__c;
                    if (r.Score__c != null) {
                        sum += r.Score__c; n++;
                        if (!byMonth.containsKey(r.Period_Start__c)) { byMonth.put(r.Period_Start__c, new Decimal[]{ 0, 0 }); }
                        byMonth.get(r.Period_Start__c)[0] += r.Score__c;
                        byMonth.get(r.Period_Start__c)[1] += (r.Weight__c == null ? 0 : r.Weight__c);
                    }
                }
                Course co = courseOf(m, cell.targetValue, rs);
                if (co != null) { cell.courseStatus = co.status; cell.courseNeeded = co.needed; cell.courseYtd = co.ytd; cell.courseForecast = co.forecast; }
                if (n > 0) {
                    cell.score = (sum / n).setScale(1);
                    earned += sum / n; possible += (m.Weight__c == null ? 0 : m.Weight__c);
                }
                s.cells.add(cell);
            }
            if (possible > 0) {
                s.score = Integer.valueOf((earned / possible * 100).round(System.RoundingMode.HALF_UP));
                s.band = bandOf(s.score);
                s.color = colorOfScore(s.score);
            }
            Date thisMonth = todayD.toStartOfMonth();
            for (Integer mo = 1; mo <= 12; mo++) {           // the whole year, so empty months show too
                Date d = Date.newInstance(c.year, mo, 1);
                Point p = new Point();
                p.label = monthName(mo);
                Decimal[] v = byMonth.get(d);
                if (v != null && v[1] != 0) {
                    p.score = Integer.valueOf((v[0] / v[1] * 100).round(System.RoundingMode.HALF_UP));
                    p.color = colorOfScore(p.score);
                    p.state = d == thisMonth ? 'In progress' : 'Scored';
                } else {
                    p.state = d > thisMonth ? 'Future' : 'Not scored';
                }
                s.trend.add(p);
            }
            c.sites.add(s);
        }
        return c;
    }

    /** Adds the six default Complaint measures (managers). */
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
        return getScorecard(y);
    }

    /** A manager's target for one measure at one site, for a site with no history yet (or to override it). Blank clears it. */
    @AuraEnabled
    public static Card setManualTarget(String measureKey, String site, Integer year, Decimal value) {
        requireManager();
        Quality_Measure__c m = [SELECT Id FROM Quality_Measure__c WHERE Measure_Key__c = :measureKey LIMIT 1];
        String key = measureKey + '|' + site + '|' + year;
        Measure_Target__c t = new Measure_Target__c(Unique_Key__c = key, Measure__c = m.Id, Site__c = site, Year__c = year, Manual_Target__c = value,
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
        Measure_Target__c t = new Measure_Target__c(Unique_Key__c = measureKey + '|' + site + '|' + year, Measure__c = m.Id, Site__c = site,
            Year__c = year, Target_Method__c = method);
        upsert t Measure_Target__c.Unique_Key__c;
        return recalculate(year);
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
    static Course courseOf(Quality_Measure__c m, Decimal target, List<Measure_Result__c> rs) {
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
            if (finished > 0) { pace = doneSum / finished * 12; }
            c.ytd = show(total, u) + ' so far' + (openSum > 0 ? ' (' + show(openSum, u) + ' this month)' : '')
                + (finished > 0 ? ', target through ' + monthName(finished) + ' ' + show(target * finished, u) : '');
            c.forecast = pace == null ? 'Forecast after the first full month' : 'On pace for ' + show(pace, u) + ', year target ' + show(kpi, u);
            if (left > 0) { c.neededValue = (kpi - total) / left; }
            else { c.reachable = better ? total >= kpi : total <= kpi; }
            if (!better && total > kpi) { c.reachable = false; }   // already over the year's KPI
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
            c.needed = 'Rest of year: ' + show(c.neededValue, u) + (isCount ? ' / month' : '') + (better ? ' or more' : (isCount ? ' or fewer' : ' or less'));
        }
        return c;
    }

    static String monthName(Integer month) { return Datetime.newInstance(Date.newInstance(2000, month, 1), Time.newInstance(12, 0, 0, 0)).format('MMM'); }

    @TestVisible
    static String show(Decimal v, String unit) {
        if (v == null) { return '—'; }
        Decimal r = v.setScale(v.abs() >= 100 || v.scale() == 0 || v == v.round() ? 0 : 1, System.RoundingMode.HALF_UP);
        String one = unit != null && r.abs() == 1 && unit.length() > 1 && unit.endsWith('s') ? unit.left(unit.length() - 1) : unit;   // 1 complaint, 1 day
        String u = String.isBlank(unit) ? '' : (unit == '%' ? '%' : ' ' + one);
        return r.format() + u;
    }
}
