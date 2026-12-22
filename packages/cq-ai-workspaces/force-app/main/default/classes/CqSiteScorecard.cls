/**
 * CqSiteScorecard: what the Site Scorecard screen shows (Lou, 21 Dec 2026). One row per manufacturing site: its score for
 * the year (the weighted measure scores, out of 100), each measure's target, latest month and colour, and the monthly trend.
 * Managers can set up the default measures, set a manual target for a site that has no history yet, and recalculate.
 */
public with sharing class CqSiteScorecard {

    public class Measure {
        @AuraEnabled public String key; @AuraEnabled public String name; @AuraEnabled public String unit;
        @AuraEnabled public String direction; @AuraEnabled public Decimal weight; @AuraEnabled public String description;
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
    }
    public class Point { @AuraEnabled public String label; @AuraEnabled public Integer score; @AuraEnabled public String color; }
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
            c.measures.add(x);
        }
        Date yStart = Date.newInstance(c.year, 1, 1), yEnd = Date.newInstance(c.year, 12, 1);
        Map<String, Map<Id, Measure_Target__c>> targets = new Map<String, Map<Id, Measure_Target__c>>();
        for (Measure_Target__c t : [SELECT Id, Measure__c, Site__c, Target__c, Status__c, Source__c, Notes__c, Set_On__c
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
                    cell.target = t.Target__c == null ? '—' : show(t.Target__c, m.Unit__c);
                } else { cell.target = '—'; }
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
                if (n > 0) {
                    cell.score = (sum / n).setScale(1);
                    earned += sum / n; possible += (m.Weight__c == null ? 0 : m.Weight__c);
                }
                s.cells.add(cell);
            }
            if (possible > 0) {
                s.score = Integer.valueOf((earned / possible * 100).round(System.RoundingMode.HALF_UP));
                s.band = CqQualityScore.bandOf(s.score);
                s.color = colorOfScore(s.score);
            }
            List<Date> months = new List<Date>(byMonth.keySet());
            months.sort();
            for (Date d : months) {
                Decimal[] v = byMonth.get(d);
                if (v[1] == 0) { continue; }
                Point p = new Point();
                p.label = Datetime.newInstance(d, Time.newInstance(12, 0, 0, 0)).format('MMM');
                p.score = Integer.valueOf((v[0] / v[1] * 100).round(System.RoundingMode.HALF_UP));
                p.color = colorOfScore(p.score);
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
        Measure_Target__c t = new Measure_Target__c(Unique_Key__c = key, Measure__c = m.Id, Site__c = site, Year__c = year, Manual_Target__c = value);
        upsert t Measure_Target__c.Unique_Key__c;
        return recalculate(year);
    }

    static void requireManager() {
        if (!Schema.sObjectType.Quality_Measure__c.isCreateable()) {
            throw new AuraHandledException('Only a quality manager can change the scorecard.');
        }
    }

    static String colorOfScore(Integer score) { return score >= 85 ? 'Green' : (score >= 70 ? 'Yellow' : 'Red'); }

    @TestVisible
    static String show(Decimal v, String unit) {
        if (v == null) { return '—'; }
        Decimal r = v.setScale(v.abs() >= 100 || v.scale() == 0 || v == v.round() ? 0 : 1, System.RoundingMode.HALF_UP);
        String u = String.isBlank(unit) ? '' : (unit == '%' ? '%' : ' ' + unit);
        return r.format() + u;
    }
}
