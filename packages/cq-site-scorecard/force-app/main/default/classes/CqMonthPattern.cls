/**
 * CqMonthPattern: heavier and lighter months (Lou, 29 Dec 2026). A count measure's twelve months are percentages of a
 * normal month (120 heavier, 80 lighter) that average 100, so the year's target stays the same and only its spread changes.
 *
 * - One pattern per measure, the same for every site. Count measures only: a busy month does not make an average or a rate
 *   any worse, and late is late in any month.
 * - A pattern is for a year and the years after it, until a later year has its own. Past years never change.
 * - No pattern, or every month at 100, is a flat year: everything works as it did before.
 */
public with sharing class CqMonthPattern {

    public static final Integer MAX_PERCENT = 500;
    static final List<Schema.SObjectField> MONTHS = new List<Schema.SObjectField>{
        Measure_Month_Pattern__c.Jan__c, Measure_Month_Pattern__c.Feb__c, Measure_Month_Pattern__c.Mar__c, Measure_Month_Pattern__c.Apr__c,
        Measure_Month_Pattern__c.May__c, Measure_Month_Pattern__c.Jun__c, Measure_Month_Pattern__c.Jul__c, Measure_Month_Pattern__c.Aug__c,
        Measure_Month_Pattern__c.Sep__c, Measure_Month_Pattern__c.Oct__c, Measure_Month_Pattern__c.Nov__c, Measure_Month_Pattern__c.Dec__c };

    /** What the pop-up shows for one measure and year. */
    public class View {
        @AuraEnabled public List<Decimal> percents = new List<Decimal>();
        @AuraEnabled public Integer fromYear;    // the year whose pattern applies; empty when none is set
        @AuraEnabled public String setBy;        // "Set by Lou Sanatore, 29 Dec 2026"
    }

    /** The pattern each measure uses in a year: its own for that year, else the latest earlier one. */
    static Map<Id, Measure_Month_Pattern__c> forYear(Set<Id> measureIds, Integer year) {
        Map<Id, Measure_Month_Pattern__c> out = new Map<Id, Measure_Month_Pattern__c>();
        for (Measure_Month_Pattern__c p : [SELECT Id, Measure__c, Year__c, Jan__c, Feb__c, Mar__c, Apr__c, May__c, Jun__c, Jul__c, Aug__c, Sep__c, Oct__c,
                                                  Nov__c, Dec__c, LastModifiedDate, LastModifiedBy.Name
                                           FROM Measure_Month_Pattern__c WHERE Measure__c IN :measureIds AND Year__c <= :year ORDER BY Year__c DESC]) {
            if (!out.containsKey(p.Measure__c)) { out.put(p.Measure__c, p); }
        }
        return out;
    }

    static List<Decimal> percentsOf(Measure_Month_Pattern__c p) {
        List<Decimal> out = new List<Decimal>();
        for (Schema.SObjectField f : MONTHS) { Decimal v = p == null ? null : (Decimal) p.get(f); out.add(v == null ? 100 : v); }
        return out;
    }

    /** Each measure's twelve multipliers for the year (1.2 = 20% heavier). A measure with a flat year is not in the map. */
    public static Map<Id, List<Decimal>> factors(Set<Id> measureIds, Integer year) {
        Map<Id, List<Decimal>> out = new Map<Id, List<Decimal>>();
        Map<Id, Measure_Month_Pattern__c> ps = forYear(measureIds, year);
        for (Id mid : ps.keySet()) {
            List<Decimal> pct = percentsOf(ps.get(mid));
            Decimal sum = 0;
            Boolean flat = true;
            for (Decimal v : pct) { sum += v; if (v != 100) { flat = false; } }
            if (flat || sum <= 0) { continue; }
            // divided by their own average, so a rounded pattern (1,199.9) still adds up to exactly one year
            List<Decimal> f = new List<Decimal>();
            for (Decimal v : pct) { f.add((v * 12).divide(sum, 8)); }
            out.put(mid, f);
        }
        return out;
    }

    /** How many normal months' worth of target the year has used through a month: 3 for March in a flat year. */
    public static Decimal through(List<Decimal> factors, Integer month) {
        if (factors == null) { return month; }
        Decimal s = 0;
        for (Integer i = 0; i < month; i++) { s += factors[i]; }
        return s;
    }

    public static View viewOf(Quality_Measure__c m, Integer year) {
        Measure_Month_Pattern__c p = forYear(new Set<Id>{ m.Id }, year).get(m.Id);
        View v = new View();
        v.percents = percentsOf(p);
        if (p != null) {
            v.fromYear = Integer.valueOf(p.Year__c);
            v.setBy = 'Set by ' + p.LastModifiedBy.Name + ', ' + p.LastModifiedDate.format('d MMM yyyy');
        }
        return v;
    }

    /** Saves a measure's pattern from a year on. Refuses past years, and months that do not average 100. */
    public static void save(Quality_Measure__c m, Integer year, List<Decimal> percents, Integer thisYear) {
        if (m.Kind__c != 'Count') { throw new PatternException('Only count measures can have heavier and lighter months.'); }
        if (year == null || year < thisYear || year > thisYear + 1) { throw new PatternException('Choose this year or next year. Past years are not changed.'); }
        if (percents == null || percents.size() != 12) { throw new PatternException('Give all twelve months a percentage.'); }
        Decimal sum = 0;
        for (Decimal v : percents) {
            if (v == null || v < 0 || v > MAX_PERCENT) { throw new PatternException('Each month must be from 0 to ' + MAX_PERCENT + '%.'); }
            sum += v;
        }
        if (Math.abs(sum - 1200) > 0.6) { throw new PatternException('The twelve months must average 100%. They average ' + (sum / 12).setScale(1) + '%.'); }
        Measure_Month_Pattern__c p = new Measure_Month_Pattern__c(Unique_Key__c = m.Measure_Key__c + '|' + year, Measure__c = m.Id, Year__c = year);
        for (Integer i = 0; i < 12; i++) { p.put(MONTHS[i], percents[i].setScale(1)); }
        upsert p Measure_Month_Pattern__c.Unique_Key__c;
    }

    public class PatternException extends Exception {}
}
