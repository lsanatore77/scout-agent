/**
 * CqScorecardSummary: the Site Scorecard at a glance, for the CQ.AI Workspaces Quality Home (Lou, 27 Dec 2026).
 *
 * The Quality Home asks for it by name while it runs (Callable), so neither package needs the other to install: without
 * the scorecard the Home shows no card, and without access to the scorecard (CQ.AI Scorecard Viewer or Manager) this
 * returns nothing, so the card shows only to the right people.
 *
 * What a manager needs at a glance, worst first:
 *   - each site's score and band for the year (across every area);
 *   - which way it is moving: this month so far against last month;
 *   - what is wrong, in words: the measures Off track or At risk, naming the worst;
 *   - records with no site this year, which never count for any site.
 * Each site opens the Site Scorecard with that site open (tab state c__site), in the area of its first warning (c__area).
 *
 * @NamespaceAccessible: Workspaces is another package in the same namespace, and a package's public Apex is hidden from
 * other packages without it (the Home would silently show no card).
 */
@NamespaceAccessible
public with sharing class CqScorecardSummary implements Callable {
    public static final String SUMMARY_ACTION = 'summary';
    public static final Integer MAX_SITES = 5;
    @TestVisible static Date todayD = Date.today();

    @NamespaceAccessible
    public CqScorecardSummary() { }

    @NamespaceAccessible
    public Object call(String action, Map<String, Object> args) {
        if (action != SUMMARY_ACTION) { return null; }
        return summary();
    }

    /** Null when the person cannot see the scorecard or nothing has been scored yet. */
    public static Map<String, Object> summary() {
        if (!Schema.sObjectType.Measure_Result__c.isAccessible() || !Schema.sObjectType.Quality_Measure__c.isAccessible()) { return null; }
        Integer year = todayD.year();
        CqSiteScorecard.Card card = CqSiteScorecard.getScorecard(year);
        if (card == null || !card.hasMeasures) { return null; }

        Map<String, String> areaOf = areasByKey();
        List<Map<String, Object>> rows = new List<Map<String, Object>>();
        Integer idx = todayD.month() - 1;
        for (CqSiteScorecard.Site s : card.sites) {
            if (s.key == CqMeasureEngine.UNASSIGNED || s.score == null) { continue; }
            List<String> off = new List<String>(), risk = new List<String>();
            String offArea, riskArea;
            Integer onTrack = 0;
            for (Integer i = 0; i < s.cells.size() && i < card.measures.size(); i++) {
                String st = s.cells[i].courseStatus;
                String mArea = areaOf.get(card.measures[i].key);
                if (st == CqSiteScorecard.OFF_TRACK) { off.add(phrase(card.measures[i])); if (offArea == null) { offArea = mArea; } }
                else if (st == CqSiteScorecard.AT_RISK) { risk.add(phrase(card.measures[i])); if (riskArea == null) { riskArea = mArea; } }
                else if (st == CqSiteScorecard.ON_TRACK) { onTrack++; }
            }
            Integer now = idx < s.trend.size() ? s.trend[idx].score : null;
            Integer before = idx > 0 && idx - 1 < s.trend.size() ? s.trend[idx - 1].score : null;
            String trend = now == null || before == null ? null : (now > before ? 'up' : (now < before ? 'down' : 'flat'));
            String issue = !off.isEmpty() ? 'Off track: ' + off[0] + (off.size() > 1 ? ' and ' + (off.size() - 1) + ' more' : '')
                : !risk.isEmpty() ? 'At risk: ' + risk[0] + (risk.size() > 1 ? ' and ' + (risk.size() - 1) + ' more' : '')
                : onTrack > 0 ? 'All measures on track' : 'No targets yet';
            rows.add(new Map<String, Object>{
                'key' => s.key, 'name' => s.name, 'score' => s.score, 'band' => s.band, 'color' => s.color,
                'trend' => trend, 'thisMonth' => now, 'lastMonth' => before,
                'offTrack' => off.size(), 'atRisk' => risk.size(), 'issue' => issue,
                'area' => !off.isEmpty() ? offArea : riskArea });
        }
        if (rows.isEmpty()) { return null; }
        rows = worstFirst(rows);
        List<Map<String, Object>> shown = new List<Map<String, Object>>();
        for (Integer i = 0; i < rows.size() && i < MAX_SITES; i++) { shown.add(rows[i]); }
        return new Map<String, Object>{
            'year' => year, 'sites' => shown, 'more' => rows.size() - shown.size(),
            'noSite' => noSiteLine(year), 'tab' => tabName(), 'dropBestWorst' => card.dropBestWorst };
    }

    /** What is wrong, in plain words (Lou, 27 Dec 2026: "Off track: too many NCs this year", not the measure's name). */
    static final Map<String, String> PHRASES = new Map<String, String>{
        'Complaint_Count' => 'too many complaints this year',
        'Complaint_Reportable_Rate' => 'too many reportable complaints',
        'Complaint_Cycle_Time' => 'complaints taking too long to close',
        'Complaint_Late_MDR' => 'too many late MDRs',
        'Complaint_Decision_Time' => 'reportability decisions taking too long',
        'Complaint_Record_Quality' => 'complaint record quality too low',
        'NC_Count' => 'too many NCs this year',
        'NC_Cycle_Time' => 'NCs taking too long to close',
        'NC_Late_Containment' => 'too many late containments',
        'NC_Repeat_Rate' => 'too many repeat NCs',
        'NC_Record_Quality' => 'NC record quality too low',
        'Audit_Finding_Count' => 'too many audit findings',
        'Audit_Major_Rate' => 'too many major findings',
        'Audit_Late' => 'too many late audits',
        'Audit_Finding_Closure_Time' => 'findings taking too long to close',
        'Audit_Late_Response' => 'too many overdue finding responses',
        'Audit_Score' => 'audit scores too low' };

    /** The measure's plain phrase; a measure added later says which way it is wrong, with its name. */
    @TestVisible
    static String phrase(CqSiteScorecard.Measure m) {
        if (m.key != null && PHRASES.containsKey(m.key)) { return PHRASES.get(m.key); }
        return (m.direction == 'Higher is better' ? 'too low: ' : 'too high: ') + m.name;
    }

    /** Each measure's area (Complaint Management, Nonconformance), so the site opens where its warning is (Lou, 27 Dec 2026). */
    @TestVisible
    static Map<String, String> areasByKey() {
        Map<String, String> out = new Map<String, String>();
        for (Quality_Measure__c m : [SELECT Measure_Key__c, Solution__c FROM Quality_Measure__c WHERE Active__c = true AND Measure_Key__c != null]) {
            out.put(m.Measure_Key__c, String.isBlank(m.Solution__c) ? CqMeasureSetup.SOLUTION_COMPLAINT : m.Solution__c);
        }
        return out;
    }

    /** Most Off track first, then most At risk, then the lowest score. */
    @TestVisible
    static List<Map<String, Object>> worstFirst(List<Map<String, Object>> rows) {
        List<String> keys = new List<String>();
        Map<String, Map<String, Object>> byKey = new Map<String, Map<String, Object>>();
        for (Map<String, Object> r : rows) {
            String k = String.valueOf(1000 - (Integer) r.get('offTrack')).leftPad(4, '0') + String.valueOf(1000 - (Integer) r.get('atRisk')).leftPad(4, '0')
                + String.valueOf((Integer) r.get('score')).leftPad(4, '0') + '|' + r.get('name') + '|' + r.get('key');
            keys.add(k); byKey.put(k, r);
        }
        keys.sort();
        List<Map<String, Object>> out = new List<Map<String, Object>>();
        for (String k : keys) { out.add(byKey.get(k)); }
        return out;
    }

    /** "4 complaints and 9 NCs have no site this year": the count measures' Unassigned months. */
    @TestVisible
    static String noSiteLine(Integer year) {
        Date y1 = Date.newInstance(year, 1, 1), y2 = Date.newInstance(year, 12, 1);
        Map<String, Decimal> byUnit = new Map<String, Decimal>();
        List<String> order = new List<String>();
        for (Measure_Result__c r : [SELECT Value__c, Measure__r.Unit__c FROM Measure_Result__c
                                    WHERE Quality_Site__c = null AND Measure__r.Kind__c = 'Count' AND Measure__r.Active__c = true
                                      AND Period_Start__c >= :y1 AND Period_Start__c <= :y2 ORDER BY Measure__r.Order__c]) {
            String u = r.Measure__r.Unit__c;
            if (!byUnit.containsKey(u)) { byUnit.put(u, 0); order.add(u); }
            byUnit.put(u, byUnit.get(u) + (r.Value__c == null ? 0 : r.Value__c));
        }
        List<String> parts = new List<String>();
        Decimal total = 0;
        for (String u : order) {
            if (byUnit.get(u) > 0) { parts.add(CqSiteScorecard.show(byUnit.get(u), u)); total += byUnit.get(u); }
        }
        if (parts.isEmpty()) { return null; }
        return String.join(parts, ' and ') + (total == 1 ? ' has' : ' have') + ' no site this year';
    }

    /** The Site Scorecard tab's API name, with the package namespace when there is one. */
    @TestVisible
    static String tabName() {
        List<String> parts = String.valueOf(CqScorecardSummary.class).split('\\.');
        return (parts.size() > 1 ? parts[0] + '__' : '') + 'Site_Scorecard';
    }
}
