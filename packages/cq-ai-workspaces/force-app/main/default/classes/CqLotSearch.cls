/**
 * The lots a person can pick from when adding a lot to an NC (Lou, 28 Nov 2026; board "Lots on an NC", + Add Lot).
 * The NC's part's lots from CQ's lot records, newest first, each with when it was made and its release status. Lots
 * already on the NC are left out; lots CQ.AI suggests checking are marked. The page filters as the person types, and
 * always lets them use a lot number that is not in CQ's lot records (reported lots often are not). Report an NC uses the
 * same list for the part chosen on the form (lotsForPart).
 */
public with sharing class CqLotSearch {
    public static final Integer MAX = 500;

    public class Option {
        @AuraEnabled public String lot;
        @AuraEnabled public Date made;
        @AuraEnabled public String status;
        @AuraEnabled public Boolean suggested = false;
    }

    @AuraEnabled
    public static List<Option> lotsFor(Id recordId) {
        CqTriageImpact.Impact x = CqTriageImpact.getImpact(recordId);
        List<Option> out = new List<Option>();
        if (x.partId == null) { return out; }
        Set<String> onNc = new Set<String>();
        for (CqTriageImpact.Lot l : x.lots) { if (l.lot != null) { onNc.add(key(l.lot)); } }
        Set<String> sug = new Set<String>();
        for (CqTriageImpact.Suggestion s : x.suggestions) { if (s.lot != null) { sug.add(key(s.lot)); } }
        return fromPart(x.partId, onNc, sug);
    }

    /** A part's lots with no NC yet (Report an NC: the part chosen on the form). */
    @AuraEnabled
    public static List<Option> lotsForPart(Id partId) {
        if (partId == null) { return new List<Option>(); }
        return fromPart(partId, new Set<String>(), new Set<String>());
    }

    static List<Option> fromPart(Id partId, Set<String> onNc, Set<String> sug) {
        List<Option> out = new List<Option>();
        Integer max = MAX;
        for (compliancequest__SQX_Lot_Info__c li : (List<compliancequest__SQX_Lot_Info__c>) Database.query(
                'SELECT Name, compliancequest__Manufacturing_Date__c, Release_Status__c FROM compliancequest__SQX_Lot_Info__c'
                + ' WHERE Part__c = :partId ORDER BY compliancequest__Manufacturing_Date__c DESC NULLS LAST, Name LIMIT :max', AccessLevel.USER_MODE)) {
            if (String.isBlank(li.Name) || onNc.contains(key(li.Name))) { continue; }
            Option o = new Option();
            o.lot = li.Name.trim(); o.made = li.compliancequest__Manufacturing_Date__c; o.status = li.Release_Status__c;
            o.suggested = sug.contains(key(li.Name));
            out.add(o);
        }
        return out;
    }

    static String key(String s) { return s == null ? '' : s.trim().toUpperCase(); }
}
