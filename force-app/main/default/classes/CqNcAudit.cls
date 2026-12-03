/**
 * CqNcAudit: the CQ.AI audit trail for Nonconformances (NC_Audit__c, Lou 3 Dec). Version 1 keeps what CQ's own NC Record
 * Activity does not: each CQ.AI Suggestion with the facts and records it rests on, and the decision a person made on it
 * (Accepted, or Changed with CQ.AI's value, the person's value and a reason). CQ's activity and signatures stay in CQ's
 * NC Record Activity; CqAuditTrail shows both in one timeline.
 *
 * Entries are written in system mode: people read the trail but can never create, edit or delete entries themselves
 * (CqNcAuditLock). Entries keep the NC's id and number as text, so they outlive the NC. Logging never blocks the work:
 * a failure to write an entry is swallowed, so a triage or a decision is not lost because the trail could not be written.
 */
public without sharing class CqNcAudit {
    public static final String SUGGESTED = 'CQ.AI Suggested';
    public static final String ACCEPTED = 'Accepted';
    public static final String CHANGED = 'Changed';
    public static final String CQ_AI = 'CQ.AI';

    public static final String TRIAGE_RISK = 'Triage Risk';
    public static final String TRIAGE_PATH = 'Triage Path';
    public static final String FIELD_ACTION = 'Field Action Review';

    @TestVisible static Boolean enabled = true;

    public static String who() { return UserInfo.getName() + ' (' + UserInfo.getUserName() + ')'; }
    static String request() {
        try { return Request.getCurrent().getRequestId(); } catch (Exception e) { return null; }
    }

    /**
     * Records a CQ.AI Suggestion, once: not again while the latest one for this key says the same. Returns the id of the
     * suggestion entry now standing for this key (the new one, or the one already there), or null if nothing could be written.
     */
    public static Id suggest(Id ncId, String ncName, String key, String choice, String value, List<String> facts, List<CqFarSuggestions.Source> sources) {
        if (!enabled || ncId == null || String.isBlank(key) || String.isBlank(value)) { return null; }
        try {
            for (NC_Audit__c e : [SELECT Id, New_Value__c FROM NC_Audit__c WHERE Record_Id__c = :String.valueOf(ncId)
                                  AND Action__c = :SUGGESTED AND Suggestion_Key__c = :key ORDER BY CreatedDate DESC, Name DESC LIMIT 1]) {
                if (e.New_Value__c == value) { return e.Id; }
            }
            NC_Audit__c row = new NC_Audit__c(Nonconformance__c = ncId, Record_Id__c = String.valueOf(ncId), Record_Name__c = ncName,
                Action__c = SUGGESTED, Suggestion_Key__c = key, Field_Label__c = key, Old_Value__c = choice, New_Value__c = value.left(32768),
                Facts__c = facts == null ? null : String.join(facts, '\n').left(32768),
                Sources__c = sources == null ? null : JSON.serialize(sources).left(32768),
                Changed_By__c = CQ_AI, Request_Id__c = request());
            insert row;
            return row.Id;
        } catch (Exception e) { return null; }
    }

    /**
     * Records what a person decided on a suggestion: Accepted when they chose what CQ.AI suggested, otherwise Changed.
     * suggestionId is the entry from suggest(); cqValue and chosenValue are the two, worded as the trail shows them.
     */
    public static void decide(Id ncId, String ncName, String key, Id suggestionId, String cqValue, String chosenValue, String reason) {
        if (!enabled || ncId == null || String.isBlank(key)) { return; }
        try {
            Boolean same = cqValue == chosenValue;
            insert new NC_Audit__c(Nonconformance__c = ncId, Record_Id__c = String.valueOf(ncId), Record_Name__c = ncName,
                Action__c = same ? ACCEPTED : CHANGED, Suggestion_Key__c = key, Field_Label__c = key, Suggestion__c = suggestionId,
                Old_Value__c = cqValue, New_Value__c = chosenValue,
                Reason__c = same || String.isBlank(reason) ? null : reason.trim().left(32768),
                Changed_By__c = who().left(255), Request_Id__c = request());
        } catch (Exception e) { /* the trail could not be written; the decision itself is saved */ }
    }

    /** Before update or delete of an entry: never allowed, for anyone. */
    public static void refuseChange(List<NC_Audit__c> rows) {
        for (NC_Audit__c r : rows) { r.addError('An audit entry cannot be changed or deleted.'); }
    }

    /** The reason a person gave for choosing a risk or path other than CQ.AI's, passed to the audit job in the same transaction (see CqNcAuditTriage). */
    public static String pendingReason;

    /**
     * Whether the risk or the path chosen in triage differs from CQ.AI's suggestion, which needs a reason (Lou, 3 Dec).
     * Judged the same way the trail records it: the risk band, and Investigate against Log Only.
     */
    public static Boolean triageDiffers(Id ncId, String chosenRisk, Boolean investigate) {
        CqTriageRisk.Risk rr = CqTriageRisk.getRisk(ncId);
        String level = rr.escaped ? 'High' : CqTriageRisk.band(rr.severity * rr.likelihood);
        Boolean again = rr.repeat != null && rr.repeat.found == true;
        Integer repeats = rr.count == null ? 0 : rr.count;
        Boolean suggestInv = level != 'Low' || repeats > 0 || again;
        return level != chosenRisk || suggestInv != (investigate == true);
    }

    public static void triage(Id ncId, String chosenRisk, Boolean investigate) { triage(ncId, chosenRisk, investigate, null); }

    /** Triage completed: the risk and the path CQ.AI suggested, and what the person chose, with their reason when it differs. Never throws. */
    public static void triage(Id ncId, String chosenRisk, Boolean investigate, String reason) {
        if (!enabled) { return; }
        try {
            String name = [SELECT Name FROM compliancequest__SQX_Nonconformance__c WHERE Id = :ncId WITH SYSTEM_MODE].Name;
            CqTriageRisk.Risk rr = CqTriageRisk.getRisk(ncId);
            Integer score = rr.severity * rr.likelihood;
            String level = rr.escaped ? 'High' : CqTriageRisk.band(score);
            List<String> facts = new List<String>();
            facts.add('Severity: ' + CqTriageRisk.SEV[rr.severity - 1] + ' · ' + rr.severityWhy + (rr.severityAssumed ? ' (assumed)' : ''));
            facts.add('Likelihood: ' + CqTriageRisk.LIK[rr.likelihood - 1] + ' · ' + rr.likelihoodWhy);
            if (rr.escaped) { facts.add(rr.escapedWhy); }
            String riskValue = level + ' (score ' + score + ' of 25)';
            Id riskSug = suggest(ncId, name, TRIAGE_RISK, level, riskValue, facts, null);
            decide(ncId, name, TRIAGE_RISK, riskSug, level, chosenRisk, reason);

            Boolean again = rr.repeat != null && rr.repeat.found == true;
            Integer repeats = rr.count == null ? 0 : rr.count;
            Boolean suggestInv = level != 'Low' || repeats > 0 || again;
            List<String> why = new List<String>();
            if (level != 'Low') { why.add('Risk is ' + level + ' (score ' + score + ' of 25)'); }
            if (again) { why.add('The same problem happened before (' + rr.repeat.ncName + ')'); }
            if (repeats > 0) { why.add(repeats + ' other NC' + (repeats == 1 ? ' was' : 's were') + ' raised on this part in the last ' + CqTriageRisk.WINDOW_DAYS + ' days'); }
            if (why.isEmpty()) { why.add('Risk is Low (score ' + score + ' of 25) and no other NCs were raised on this part in the last ' + CqTriageRisk.WINDOW_DAYS + ' days'); }
            String sugPath = suggestInv ? 'Investigate' : 'Log Only';
            Id pathSug = suggest(ncId, name, TRIAGE_PATH, sugPath, sugPath, why, null);
            decide(ncId, name, TRIAGE_PATH, pathSug, sugPath, investigate == true ? 'Investigate' : 'Log Only', reason);
        } catch (Exception e) { /* never blocks triage */ }
    }

    /** The Field Action Review choice made in triage, against what CQ.AI suggested. Never throws. */
    public static void fieldAction(Id ncId, String suggestion, String why, String decision, String reason) {
        if (!enabled || String.isBlank(suggestion)) { return; }
        try {
            String name = [SELECT Name FROM compliancequest__SQX_Nonconformance__c WHERE Id = :ncId WITH SYSTEM_MODE].Name;
            Id sug = suggest(ncId, name, FIELD_ACTION, suggestion, suggestion, new List<String>{ why }, null);
            String chosen = decision == 'Sent for Review' ? 'Send for Review' : decision;
            if (String.isNotBlank(chosen)) { decide(ncId, name, FIELD_ACTION, sug, suggestion, chosen, reason); }
        } catch (Exception e) { /* never blocks triage */ }
    }
}
