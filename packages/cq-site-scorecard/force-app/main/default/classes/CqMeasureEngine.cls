/**
 * CqMeasureEngine: the Site Scorecard (Lou's Measures model, "Measures Spreadsheet - Updated.xlsx"; 21 Dec 2026).
 *
 *   Quality Measure (setup)  ->  Measure Target (measure + site + year)  ->  Measure Result (measure + site + month)
 *
 * - Each measure says what to count or average (Source Object, Date Field, Site Field, Filter ...), which way is better
 *   (Direction), the model (Standard Deviation or Percent Bucket), the weight, and the band shares and colours.
 * - A year's target is set from the lookback months just before the year (default 12): target = their average, SD with
 *   n - 1 (never below Minimum SD), bands target +/- 1, 2, 3 SD. History is the CQ records, or imported monthly totals
 *   (Measure Result rows with Source = Imported), which are never overwritten.
 * - Not enough history (Minimum History Months): Baseline when a manager typed a Manual Target (scored with Percent Bucket),
 *   otherwise Collecting (tracked, not scored). A Manual Target always wins over the calculated one.
 * - Each month is scored with the spreadsheet's formulas: Model - STDV (positive and negative) and Model - Bucketing.
 *   The tests check the spreadsheet's own example numbers.
 * Sites are Site records (Quality_Site__c), reached by lookups only (Lou, 22 Dec 2026): each measure's Site Field is a
 * path that ends at a Site lookup, e.g. a complaint's Manufacturing_Location__r.Quality_Site__c, or an NC's
 * compliancequest__SQX_Location__r.Quality_Site__c. A record with no site is Unassigned. Inside the engine a site is the
 * Site's Id as text, or Unassigned; targets and results store the Site lookup.
 * Runs without sharing: it counts every record so every manager sees the same scorecard.
 */
public without sharing class CqMeasureEngine {

    public static final String UNASSIGNED = 'Unassigned';

    /** A site as the engine keys it: the Site's Id, or Unassigned. */
    public static String siteKeyOf(Id siteId) { return siteId == null ? UNASSIGNED : String.valueOf(siteId); }
    /** The Site lookup for a key: null for Unassigned. */
    public static Id siteIdOf(String key) { return String.isBlank(key) || key == UNASSIGNED ? null : Id.valueOf(key); }
    public static final String HIGHER_BETTER = 'Higher is better';
    public static final String MODEL_SD = 'Standard Deviation';
    public static final String SRC_CQ = 'CQ history', SRC_IMPORTED = 'Imported history', SRC_MANUAL = 'Manual';
    public static final String ST_ACTIVE = 'Active', ST_BASELINE = 'Baseline', ST_COLLECTING = 'Collecting';
    public static final String METHOD_AUTO = 'Automatic', METHOD_MANUAL = 'Manual';

    // ================================================================ scoring (the spreadsheet's formulas)

    public class Scored {
        public String band; public String color; public Decimal share = 0; public Decimal deduction = 0; public Decimal score;
    }

    /** Model - STDV. Higher is worse: bands go up from the target. Higher is better: bands go down. */
    public static Scored scoreSD(Decimal v, Decimal target, Decimal sd, Boolean higherBetter, Decimal weight, Quality_Measure__c m) {
        Scored r = new Scored();
        Decimal w = weight == null ? 0 : weight;
        Decimal sign = higherBetter ? -1 : 1;
        Decimal[] lims = new Decimal[]{ target + sign * sd, target + sign * 2 * sd, target + sign * 3 * sd };
        Boolean onTarget = higherBetter ? v >= target : v <= target;
        if (onTarget) { r.band = 'On target'; r.color = 'Green'; r.score = w; return r; }
        Integer band = 4;
        for (Integer i = 0; i < 3; i++) {
            if (higherBetter ? v >= lims[i] : v <= lims[i]) { band = i + 1; break; }
        }
        r.band = band == 4 ? 'Beyond 3 SD' : band + ' SD';
        r.color = colorOf(m, band);
        r.share = shareOf(m, band);
        if (band == 4) {
            r.deduction = w * r.share / 100;                         // past 3 SD: the full share
        } else {
            Decimal limitUsed = lims[band - 1];
            // how far into the band: value / limit going up (STDV B31), limit / value going down (STDV B45)
            Decimal pct = higherBetter ? (v == 0 ? 1 : limitUsed / v) : (limitUsed == 0 ? 1 : v / limitUsed);
            pct = Math.max(0.0, Math.min(1.0, pct));
            r.deduction = w * r.share / 100 * pct;
        }
        r.score = w - r.deduction;
        return r;
    }

    /**
     * Late is never green (Lou, 27 Dec 2026): a Late Count month (late MDRs, late containments, late audits, overdue
     * finding responses) scores 0 late as on target, 1 late as Yellow with half the points, 2 or more as Red with none,
     * whatever the target. The year's course correction still uses the target.
     */
    public static Scored scoreLate(Decimal v, Decimal weight) {
        Scored r = new Scored();
        Decimal w = weight == null ? 0 : weight;
        Decimal n = v == null ? 0 : v;
        if (n <= 0) { r.band = 'On target'; r.color = 'Green'; r.score = w; return r; }
        if (n < 2) { r.band = '1 late'; r.color = 'Yellow'; r.share = 50; }
        else { r.band = '2 or more late'; r.color = 'Red'; r.share = 100; }
        r.deduction = w * r.share / 100;
        r.score = w - r.deduction;
        return r;
    }

    /** Model - Bucketing: how far over (or under, when higher is better) the target, then that bucket's share. */
    public static Scored scoreBucket(Decimal v, Decimal target, Boolean higherBetter, Decimal weight, Quality_Measure__c m) {
        Scored r = new Scored();
        Decimal w = weight == null ? 0 : weight;
        Decimal pct;
        if (target == null || target == 0) { pct = (higherBetter ? v < 0 : v > 0) ? 1 : 0; }
        else { pct = higherBetter ? (target - v) / target : (v - target) / target; }
        if (pct <= 0) { r.band = 'On target'; r.color = 'Green'; r.score = w; return r; }
        // the spreadsheet's buckets: under 26%, under 51%, under 76%, under 100%, 100% and over
        Integer b = pct < 0.26 ? 1 : (pct < 0.51 ? 2 : (pct < 0.76 ? 3 : (pct < 1 ? 4 : 5)));
        List<String> labels = new List<String>{ '0-25%', '26-50%', '51-75%', '76-100%', 'Over 100%' };
        List<Integer> colorBand = new List<Integer>{ 1, 2, 3, 3, 4 };
        r.band = labels[b - 1] + (higherBetter ? ' under' : ' over');
        r.share = bucketShare(m, b);
        r.color = colorOf(m, colorBand[b - 1]);
        r.deduction = w * r.share / 100;
        r.score = w - r.deduction;
        return r;
    }

    static Decimal shareOf(Quality_Measure__c m, Integer band) {
        Decimal v = band == 1 ? m.Band1_Share__c : band == 2 ? m.Band2_Share__c : band == 3 ? m.Band3_Share__c : m.Band4_Share__c;
        List<Decimal> d = new List<Decimal>{ 5, 20, 60, 100 };
        return v != null ? v : d[band - 1];
    }
    static Decimal bucketShare(Quality_Measure__c m, Integer b) {
        Decimal v = b == 1 ? m.Bucket1_Share__c : b == 2 ? m.Bucket2_Share__c : b == 3 ? m.Bucket3_Share__c : b == 4 ? m.Bucket4_Share__c : m.Bucket5_Share__c;
        List<Decimal> d = new List<Decimal>{ 10, 20, 40, 80, 100 };
        return v != null ? v : d[b - 1];
    }
    static String colorOf(Quality_Measure__c m, Integer band) {
        String v = band == 1 ? m.Band1_Color__c : band == 2 ? m.Band2_Color__c : band == 3 ? m.Band3_Color__c : m.Band4_Color__c;
        List<String> d = new List<String>{ 'Green', 'Yellow', 'Red', 'Red' };
        return v != null ? v : d[band - 1];
    }

    public static Decimal mean(List<Decimal> xs) {
        if (xs.isEmpty()) { return null; }
        Decimal s = 0; for (Decimal x : xs) { s += x; }
        return s / xs.size();
    }
    /** Sample standard deviation (n - 1), as in the spreadsheet. */
    public static Decimal stdev(List<Decimal> xs) {
        if (xs.size() < 2) { return 0; }
        Decimal avg = mean(xs), sq = 0;
        for (Decimal x : xs) { sq += (x - avg) * (x - avg); }
        return Decimal.valueOf(Math.sqrt((sq / (xs.size() - 1)).doubleValue()));
    }

    // ================================================================ collecting the monthly values

    public class Agg {
        public Decimal sum = 0; public Integer n = 0; public Integer numer = 0;
        public Decimal value(String kind) {
            if (kind == 'Count' || kind == 'Late Count') { return kind == 'Count' ? n : numer; }
            if (kind == 'Rate') { return n == 0 ? null : Decimal.valueOf(numer) * 100 / n; }
            return n == 0 ? null : sum / n;
        }
    }

    /** site -> month start -> the month's figures, for records whose Date Field falls between fromD and toD. */
    public static Map<String, Map<Date, Agg>> collect(Quality_Measure__c m, Date fromD, Date toD) {
        Map<String, Map<Date, Agg>> out = new Map<String, Map<Date, Agg>>();
        List<SObject> rows = query(m, fromD, toD, null);
        Set<Id> numerIds = new Set<Id>();
        if (m.Kind__c == 'Rate' && String.isNotBlank(m.Numerator_Filter__c)) {
            for (SObject s : query(m, fromD, toD, m.Numerator_Filter__c)) { numerIds.add(s.Id); }
        }
        rows = onePer(m, rows);
        Date todayD = Date.today();
        for (SObject s : rows) {
            Date d = asDate(valueAt(s, m.Date_Field__c));
            if (d == null) { continue; }
            Id siteId = siteOf(s, m.Site_Field__c);
            String site = siteId != null ? siteKeyOf(siteId) : UNASSIGNED;   // a Site lookup, never a text value
            Agg a = bucket(out, site, d.toStartOfMonth());
            String kind = m.Kind__c;
            if (kind == 'Count') { a.n++; }
            else if (kind == 'Rate') { a.n++; if (numerIds.contains(s.Id)) { a.numer++; } }
            else if (kind == 'Late Count') {
                Date due = asDate(valueAt(s, m.Due_Field__c)), done = asDate(valueAt(s, m.Done_Field__c));
                a.n++;
                if (due != null && ((done != null && done > due) || (done == null && due < todayD))) { a.numer++; }
            } else if (kind == 'Average Time') {
                Date st = asDate(valueAt(s, m.Start_Field__c)), en = asDate(valueAt(s, m.End_Field__c));
                if (st != null && en != null) { a.sum += st.daysBetween(en); a.n++; }
            } else if (kind == 'Average Value') {
                Object v = valueAt(s, m.Value_Field__c);
                if (v != null) { a.sum += Decimal.valueOf(String.valueOf(v)); a.n++; }
            }
        }
        return out;
    }

    static Agg bucket(Map<String, Map<Date, Agg>> out, String site, Date month) {
        if (!out.containsKey(site)) { out.put(site, new Map<Date, Agg>()); }
        if (!out.get(site).containsKey(month)) { out.get(site).put(month, new Agg()); }
        return out.get(site).get(month);
    }

    /** The records, by Date Field between the dates. Tries the Date Field as a date first, then as a date/time. */
    static List<SObject> query(Quality_Measure__c m, Date fromD, Date toD, String extraFilter) {
        Set<String> fields = new Set<String>{ 'Id', m.Date_Field__c };
        for (String f : new List<String>{ m.Value_Field__c, m.Start_Field__c, m.End_Field__c, m.Due_Field__c, m.Done_Field__c, m.One_Per_Field__c }) {
            if (String.isNotBlank(f)) { fields.add(f); }
        }
        fields.addAll(sitePaths(m.Site_Field__c));
        String cond = '';
        if (String.isNotBlank(m.Filter__c)) { cond += ' AND (' + m.Filter__c + ')'; }
        if (String.isNotBlank(extraFilter)) { cond += ' AND (' + extraFilter + ')'; }
        String base = 'SELECT ' + String.join(new List<String>(fields), ', ') + ' FROM ' + m.Source_Object__c + ' WHERE ';
        String asDates = m.Date_Field__c + ' >= ' + fmt(fromD) + ' AND ' + m.Date_Field__c + ' <= ' + fmt(toD);
        String asTimes = m.Date_Field__c + ' >= ' + fmt(fromD) + 'T00:00:00Z AND ' + m.Date_Field__c + ' < ' + fmt(toD.addDays(1)) + 'T00:00:00Z';
        Boolean timeField = isDateTime(m.Source_Object__c, m.Date_Field__c);
        if (timeField == true) { return Database.query(base + asTimes + cond + ' LIMIT 50000'); }
        if (timeField == false) { return Database.query(base + asDates + cond + ' LIMIT 50000'); }
        try {   // a related field (a path) whose type is not looked up: try it as a date first
            return Database.query(base + asDates + cond + ' LIMIT 50000');
        } catch (QueryException e) {
            return Database.query(base + asTimes + cond + ' LIMIT 50000');
        }
    }

    /** True for a date/time field, false for a date, null when it cannot tell (a path, or an unknown field). No query. */
    @TestVisible
    static Boolean isDateTime(String objectName, String fieldName) {
        if (String.isBlank(objectName) || String.isBlank(fieldName) || fieldName.contains('.')) { return null; }
        Schema.SObjectType t = Schema.getGlobalDescribe().get(objectName.toLowerCase());
        if (t == null) { return null; }
        Schema.SObjectField f = t.getDescribe().fields.getMap().get(fieldName.toLowerCase());
        if (f == null) { return null; }
        Schema.DisplayType dt = f.getDescribe().getType();
        return dt == Schema.DisplayType.DATETIME ? true : (dt == Schema.DisplayType.DATE ? false : null);
    }

    /** One Per: keep one record per value of a field, the first or the latest by Date Field. */
    static List<SObject> onePer(Quality_Measure__c m, List<SObject> rows) {
        if (String.isBlank(m.One_Per_Field__c)) { return rows; }
        Boolean latest = m.One_Per_Keep__c == 'Latest';
        Map<String, SObject> keep = new Map<String, SObject>();
        for (SObject s : rows) {
            String k = String.valueOf(valueAt(s, m.One_Per_Field__c));
            Date d = asDate(valueAt(s, m.Date_Field__c));
            SObject cur = keep.get(k);
            if (cur == null) { keep.put(k, s); continue; }
            Date cd = asDate(valueAt(cur, m.Date_Field__c));
            if (d != null && (cd == null || (latest ? d > cd : d < cd))) { keep.put(k, s); }
        }
        return keep.values();
    }

    /**
     * The Site paths of a measure, in order. A Site Field can name a fallback after a comma (Lou, 26 Dec 2026), e.g. an NC's
     * own Location, else its batch's location: "compliancequest__SQX_Location__r.Quality_Site__c, cqext__CQEBR_Batch__r...".
     */
    public static List<String> sitePaths(String siteField) {
        List<String> out = new List<String>();
        if (String.isBlank(siteField)) { return out; }
        for (String p : siteField.split(',')) { if (String.isNotBlank(p)) { out.add(p.trim()); } }
        return out;
    }

    /** The record's Site: the first path that leads to one. Lookups only, never a text value. */
    public static Id siteOf(SObject s, String siteField) {
        for (String p : sitePaths(siteField)) {
            Object v = valueAt(s, p);
            if (v instanceof Id) { return (Id) v; }
        }
        return null;
    }

    /** A field's value, following lookups (a.b.c). */
    public static Object valueAt(SObject s, String path) {
        if (s == null || String.isBlank(path)) { return null; }
        List<String> parts = path.split('\\.');
        SObject cur = s;
        for (Integer i = 0; i < parts.size() - 1; i++) {
            cur = cur.getSObject(parts[i]);
            if (cur == null) { return null; }
        }
        return cur.get(parts[parts.size() - 1]);
    }

    static Date asDate(Object o) {
        if (o == null) { return null; }
        if (o instanceof Datetime) { return ((Datetime) o).date(); }
        if (o instanceof Date) { return (Date) o; }
        return null;
    }
    static String fmt(Date d) { return Datetime.newInstanceGmt(d, Time.newInstance(12, 0, 0, 0)).formatGmt('yyyy-MM-dd'); }

    // ================================================================ targets and scores for a year

    /** Sets the year's targets and scores its months up to throughMonth, for every active measure. Safe to run again. */
    public static void run(Integer year, Date throughMonth) {
        List<Quality_Measure__c> measures = activeMeasures();
        if (measures.isEmpty()) { return; }
        // Every measure's stored months and targets in two queries, not two per measure, so 17 measures (Complaints, NCs
        // and Audits) stay well inside the 100 queries a recalculation may use (Lou, 27 Dec 2026).
        Integer maxBack = 0;
        Map<Id, Quality_Measure__c> byId = new Map<Id, Quality_Measure__c>(measures);
        for (Quality_Measure__c m : measures) { maxBack = Math.max(maxBack, m.Lookback_Months__c == null ? 12 : m.Lookback_Months__c.intValue()); }
        Date earliest = Date.newInstance(year, 1, 1).addMonths(-maxBack), latest = Date.newInstance(year, 12, 1);
        Map<Id, List<Measure_Result__c>> results = new Map<Id, List<Measure_Result__c>>();
        Map<Id, List<Measure_Target__c>> targets = new Map<Id, List<Measure_Target__c>>();
        for (Id mid : byId.keySet()) { results.put(mid, new List<Measure_Result__c>()); targets.put(mid, new List<Measure_Target__c>()); }
        for (Measure_Result__c r : [SELECT Id, Measure__c, Unique_Key__c, Quality_Site__c, Period_Start__c, Value__c, Source__c FROM Measure_Result__c
                                    WHERE Measure__c IN :byId.keySet() AND Period_Start__c >= :earliest AND Period_Start__c <= :latest]) {
            results.get(r.Measure__c).add(r);
        }
        for (Measure_Target__c t : [SELECT Id, Measure__c, Unique_Key__c, Quality_Site__c, Manual_Target__c, Target_Method__c FROM Measure_Target__c
                                    WHERE Measure__c IN :byId.keySet() AND Year__c = :year]) {
            targets.get(t.Measure__c).add(t);
        }
        Map<Id, List<Decimal>> patterns = CqMonthPattern.factors(byId.keySet(), year);   // heavier and lighter months (Lou, 29 Dec 2026)
        for (Quality_Measure__c m : measures) { runMeasure(m, year, throughMonth, results.get(m.Id), targets.get(m.Id), patterns.get(m.Id)); }
    }

    public static List<Quality_Measure__c> activeMeasures() {
        return [SELECT Id, Name, Measure_Key__c, Kind__c, Direction__c, Model__c, Weight__c, Lookback_Months__c, Min_History_Months__c, Min_SD__c,
                       Band1_Share__c, Band2_Share__c, Band3_Share__c, Band4_Share__c, Band1_Color__c, Band2_Color__c, Band3_Color__c, Band4_Color__c,
                       Bucket1_Share__c, Bucket2_Share__c, Bucket3_Share__c, Bucket4_Share__c, Bucket5_Share__c,
                       Source_Object__c, Date_Field__c, Site_Field__c, Filter__c, Numerator_Filter__c, Value_Field__c, Start_Field__c, End_Field__c,
                       Due_Field__c, Done_Field__c, One_Per_Field__c, One_Per_Keep__c, Unit__c, Order__c, Description__c, Solution__c
                FROM Quality_Measure__c WHERE Active__c = true ORDER BY Order__c, Name];
    }

    static void runMeasure(Quality_Measure__c m, Integer year, Date throughMonth, List<Measure_Result__c> storedRows, List<Measure_Target__c> storedTargets,
                           List<Decimal> pattern) {
        Integer lookback = m.Lookback_Months__c == null ? 12 : m.Lookback_Months__c.intValue();
        Integer minHist = m.Min_History_Months__c == null ? 6 : m.Min_History_Months__c.intValue();
        Date yearStart = Date.newInstance(year, 1, 1);
        Date lookStart = yearStart.addMonths(-lookback);
        Date lastMonth = throughMonth.toStartOfMonth();
        if (lastMonth > Date.newInstance(year, 12, 1)) { lastMonth = Date.newInstance(year, 12, 1); }
        Boolean isCount = m.Kind__c == 'Count' || m.Kind__c == 'Late Count';
        Boolean higherBetter = m.Direction__c == HIGHER_BETTER;
        if (m.Kind__c != 'Count') { pattern = null; }   // averages, rates and late counts keep a flat year

        Map<String, Map<Date, Agg>> data = collect(m, lookStart, lastMonth.addMonths(1).addDays(-1));
        Set<String> hadAudit = (isCount && m.Solution__c == CqMeasureSetup.SOLUTION_AUDIT) ? auditMonths(lookStart, lastMonth) : null;

        Map<String, Measure_Result__c> existing = new Map<String, Measure_Result__c>();
        for (Measure_Result__c r : storedRows) {
            if (r.Period_Start__c >= lookStart && r.Period_Start__c <= lastMonth) { existing.put(r.Unique_Key__c, r); }
        }
        Map<String, Measure_Target__c> targets = new Map<String, Measure_Target__c>();
        for (Measure_Target__c t : storedTargets) { targets.put(t.Unique_Key__c, t); }
        Set<String> sites = new Set<String>(data.keySet());
        for (Measure_Result__c r : existing.values()) { sites.add(siteKeyOf(r.Quality_Site__c)); }
        for (Measure_Target__c t : targets.values()) { sites.add(siteKeyOf(t.Quality_Site__c)); }

        List<Measure_Target__c> targetRows = new List<Measure_Target__c>();
        Map<String, List<Measure_Result__c>> resultsBySite = new Map<String, List<Measure_Result__c>>();
        for (String site : sites) {
            Map<Date, Agg> months = data.containsKey(site) ? data.get(site) : new Map<Date, Agg>();
            Date first = firstMonth(months, existing, m, site, lookStart, lastMonth);
            List<Measure_Result__c> rows = new List<Measure_Result__c>();
            List<Decimal> history = new List<Decimal>();
            Boolean usedImported = false;
            Integer dataMonths = 0;   // months with real data (not a filled 0), history and this year
            for (Date mo = lookStart; mo <= lastMonth; mo = mo.addMonths(1)) {
                String key = m.Measure_Key__c + '|' + site + '|' + String.valueOf(mo).left(7);
                Measure_Result__c ex = existing.get(key);
                Decimal v;
                Boolean imported = ex != null && ex.Source__c == 'Imported';
                if (imported) { v = ex.Value__c; }
                else {
                    Agg a = months.get(mo);
                    // a count month with nothing is 0, except an audit measure in a month the site had no audit (Lou, 27 Dec 2026)
                    Boolean fill = isCount && first != null && mo >= first && (hadAudit == null || hadAudit.contains(site + '|' + String.valueOf(mo)));
                    v = a != null ? a.value(m.Kind__c) : (fill ? 0 : null);
                }
                if (v == null) { continue; }
                if (imported || months.containsKey(mo)) { dataMonths++; }
                if (mo < yearStart) {
                    history.add(v);
                    if (imported) { usedImported = true; continue; }   // imported history stays as it is
                }
                Agg a2 = months.get(mo);
                rows.add(new Measure_Result__c(Unique_Key__c = key, Measure__c = m.Id, Quality_Site__c = siteIdOf(site), Period_Start__c = mo, Value__c = v,
                    Items__c = a2 == null ? 0 : a2.n, Source__c = imported ? 'Imported' : 'Calculated', Weight__c = m.Weight__c));
            }
            String tKey = m.Measure_Key__c + '|' + site + '|' + year;
            Measure_Target__c t = new Measure_Target__c(Unique_Key__c = tKey, Measure__c = m.Id, Quality_Site__c = siteIdOf(site), Year__c = year,
                Months_Used__c = history.size(), Set_On__c = Datetime.now());
            Measure_Target__c old = targets.get(tKey);
            Decimal manual = old == null ? null : old.Manual_Target__c;
            // Automatic or Manual, chosen per measure, site and year (Lou, 22 Dec 2026). Older rows with only a manual figure are Manual.
            String method = old != null && old.Target_Method__c != null ? old.Target_Method__c : (manual != null ? METHOD_MANUAL : METHOD_AUTO);
            t.Target_Method__c = method;
            t.Data_Months__c = dataMonths;
            t.Ready_For_Automatic__c = false;
            if (!history.isEmpty()) { t.Average__c = mean(history).setScale(4); }
            if (method == METHOD_MANUAL) {
                t.SD__c = null; t.Band1__c = null; t.Band2__c = null; t.Band3__c = null; t.Source__c = SRC_MANUAL;
                t.Ready_For_Automatic__c = dataMonths >= minHist;
                if (manual == null) {
                    t.Target__c = null; t.Status__c = ST_COLLECTING;
                    t.Notes__c = 'Manual chosen, but no target typed yet.';
                } else {
                    // counts are typed per year and spread over the months; averages and rates are the monthly figure
                    t.Target__c = isCount ? (manual / 12).setScale(4) : manual;
                    t.Status__c = history.size() < minHist ? ST_BASELINE : ST_ACTIVE;
                    t.Notes__c = 'Manual target ' + manual.stripTrailingZeros().toPlainString() + (isCount ? ' per year (' + t.Target__c.setScale(1) + ' per month)' : '')
                        + ', scored with Percent Bucket.' + (t.Ready_For_Automatic__c ? ' Enough history for an automatic target (' + dataMonths + ' months).' : '');
                }
            } else if (history.size() >= minHist) {
                Decimal minSd = m.Min_SD__c == null ? 0 : m.Min_SD__c;
                Decimal sd = Math.max(stdev(history), minSd).setScale(4);
                Decimal sign = higherBetter ? -1 : 1;
                t.Target__c = t.Average__c; t.SD__c = sd;
                t.Band1__c = t.Target__c + sign * sd; t.Band2__c = t.Target__c + sign * 2 * sd; t.Band3__c = t.Target__c + sign * 3 * sd;
                t.Source__c = usedImported ? SRC_IMPORTED : SRC_CQ; t.Status__c = ST_ACTIVE;
                t.Notes__c = 'Average of ' + history.size() + ' month(s) from ' + String.valueOf(lookStart).left(7) + ' to '
                           + String.valueOf(yearStart.addMonths(-1)).left(7) + '; SD ' + sd + '.';
            } else {
                t.Target__c = null; t.Source__c = usedImported ? SRC_IMPORTED : SRC_CQ; t.Status__c = ST_COLLECTING;
                t.SD__c = null; t.Band1__c = null; t.Band2__c = null; t.Band3__c = null;
                t.Notes__c = 'Only ' + history.size() + ' of ' + minHist + ' months of history before ' + year + '. Switch to Manual to start scoring now.';
            }
            if (pattern != null && t.Target__c != null) { t.Notes__c += ' Heavier and lighter months applied.'; }
            targetRows.add(t);
            // score this year's months
            for (Measure_Result__c r : rows) {
                if (r.Period_Start__c < yearStart) { continue; }
                if (t.Status__c == ST_COLLECTING || t.Target__c == null) { r.Score__c = null; r.Band__c = 'Not scored'; r.Color__c = null; r.Month_Target__c = null; r.Target_To_Date__c = null; continue; }
                Integer moNo = r.Period_Start__c.month();
                Decimal monthTarget = pattern == null ? t.Target__c : t.Target__c * pattern[moNo - 1];
                r.Month_Target__c = monthTarget.setScale(4);
                r.Target_To_Date__c = isCount ? (t.Target__c * CqMonthPattern.through(pattern, moNo)).setScale(4) : r.Month_Target__c;
                Scored sc = m.Kind__c == 'Late Count' ? scoreLate(r.Value__c, m.Weight__c)
                    : (t.Source__c == SRC_MANUAL || m.Model__c != MODEL_SD)
                    ? scoreBucket(r.Value__c, monthTarget, higherBetter, m.Weight__c, m)
                    : scoreSD(r.Value__c, monthTarget, t.SD__c, higherBetter, m.Weight__c, m);
                r.Band__c = sc.band; r.Color__c = sc.color; r.Share__c = sc.share;
                r.Deduction__c = sc.deduction.setScale(4); r.Score__c = sc.score.setScale(4); r.Scored_On__c = Datetime.now();
            }
            resultsBySite.put(site, rows);
        }
        upsert targetRows Measure_Target__c.Unique_Key__c;
        Map<String, Id> targetIds = new Map<String, Id>();
        for (Measure_Target__c t : targetRows) { targetIds.put(siteKeyOf(t.Quality_Site__c), t.Id); }
        List<Measure_Result__c> all = new List<Measure_Result__c>();
        for (String site : resultsBySite.keySet()) {
            for (Measure_Result__c r : resultsBySite.get(site)) {
                if (r.Period_Start__c >= yearStart) { r.Measure_Target__c = targetIds.get(site); }
                all.add(r);
            }
        }
        upsert all Measure_Result__c.Unique_Key__c;
        // Months a site no longer has figures for (a record moved to another site, say): calculated rows only, never imported ones
        Set<String> made = new Set<String>();
        for (Measure_Result__c r : all) { made.add(r.Unique_Key__c); }
        List<Measure_Result__c> stale = new List<Measure_Result__c>();
        for (Measure_Result__c r : existing.values()) {
            if (r.Source__c != 'Imported' && !made.contains(r.Unique_Key__c)) { stale.add(r); }
        }
        if (!stale.isEmpty()) { delete stale; }
    }

    /** site key | month start for each month a site had an internal audit (by its end date), so an audit count measure
     *  scores only months that had an audit: no audit is not a clean audit (Lou, 27 Dec 2026). One query per range. */
    static Map<String, Set<String>> auditMonthCache = new Map<String, Set<String>>();
    @TestVisible
    static Set<String> auditMonths(Date fromD, Date toMonth) {
        Date toD = toMonth.addMonths(1).addDays(-1);
        String ck = String.valueOf(fromD) + '|' + String.valueOf(toD);
        if (auditMonthCache.containsKey(ck)) { return auditMonthCache.get(ck); }
        Set<String> out = new Set<String>();
        for (compliancequest__SQX_Audit__c a : [SELECT compliancequest__End_Date__c, compliancequest__SQX_Location__r.Quality_Site__c FROM compliancequest__SQX_Audit__c
                                               WHERE compliancequest__Audit_Type__c = 'Internal' AND compliancequest__Status__c != 'Void'
                                                 AND compliancequest__End_Date__c >= :fromD AND compliancequest__End_Date__c <= :toD]) {
            out.add(siteKeyOf(a.compliancequest__SQX_Location__r.Quality_Site__c) + '|' + String.valueOf(a.compliancequest__End_Date__c.toStartOfMonth()));
        }
        auditMonthCache.put(ck, out);
        return out;
    }

    /** The first month the site has any figures, so a count measure fills 0 only from then on. */
    static Date firstMonth(Map<Date, Agg> months, Map<String, Measure_Result__c> existing, Quality_Measure__c m, String site, Date fromD, Date toD) {
        Date first;
        for (Date d : months.keySet()) { if (first == null || d < first) { first = d; } }
        for (Measure_Result__c r : existing.values()) {
            if (siteKeyOf(r.Quality_Site__c) == site && r.Source__c == 'Imported' && (first == null || r.Period_Start__c < first)) { first = r.Period_Start__c; }
        }
        return first;
    }
}
