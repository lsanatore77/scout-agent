/**
 * CqComplaintAudit: the CQ.AI audit trail for Complaints (Complaint_Audit__c, Lou 3 Dec), the same as CqNcAudit is for
 * Nonconformances. Each CQ.AI Suggestion (Resolution, Complaint Type, Field Action Review) with the facts it rests on, and the
 * decision a person made on it: Accepted, or Changed with CQ.AI's value, the person's value and the reason (always required
 * when the choice differs, checked by the workspace before anything is saved). CQ's activity and signatures stay in CQ's
 * Complaint Record Activity; CqAuditTrail shows both in one timeline.
 *
 * Written in system mode and locked (CqComplaintAuditLock). Entries keep the complaint's id and number as text, so they
 * outlive it. Logging never blocks the work: a failure to write an entry is swallowed.
 */
public without sharing class CqComplaintAudit {
    public static final String SUGGESTED = 'CQ.AI Suggested';
    public static final String ACCEPTED = 'Accepted';
    public static final String CHANGED = 'Changed';
    public static final String CQ_AI = 'CQ.AI';

    public static final String KEY_RESOLUTION = 'Resolution';
    public static final String KEY_TYPE = 'Complaint Type';
    public static final String FIELD_ACTION = 'Field Action Review';

    @TestVisible static Boolean enabled = true;

    static String who() { return UserInfo.getName() + ' (' + UserInfo.getUserName() + ')'; }
    static String request() {
        try { return Request.getCurrent().getRequestId(); } catch (Exception e) { return null; }
    }

    /** Records a CQ.AI Suggestion once: not again while the latest one for this key says the same. Returns the entry standing for it. */
    public static Id suggest(Id complaintId, String name, String key, String choice, String value, List<String> facts) {
        if (!enabled || complaintId == null || String.isBlank(key) || String.isBlank(value)) { return null; }
        try {
            for (Complaint_Audit__c e : [SELECT Id, New_Value__c FROM Complaint_Audit__c WHERE Record_Id__c = :String.valueOf(complaintId)
                                         AND Action__c = :SUGGESTED AND Suggestion_Key__c = :key ORDER BY CreatedDate DESC, Name DESC LIMIT 1]) {
                if (e.New_Value__c == value) { return e.Id; }
            }
            Complaint_Audit__c row = new Complaint_Audit__c(Complaint__c = complaintId, Record_Id__c = String.valueOf(complaintId), Record_Name__c = name,
                Action__c = SUGGESTED, Suggestion_Key__c = key, Field_Label__c = key, Old_Value__c = choice, New_Value__c = value.left(32768),
                Facts__c = facts == null ? null : String.join(facts, '\n').left(32768), Changed_By__c = CQ_AI, Request_Id__c = request());
            insert row;
            return row.Id;
        } catch (Exception e) { return null; }
    }

    /** What a person decided on a suggestion: Accepted when it is CQ.AI's choice, otherwise Changed with the reason. */
    public static void decide(Id complaintId, String name, String key, Id suggestionId, String cqValue, String chosenValue, String reason) {
        if (!enabled || complaintId == null || String.isBlank(key)) { return; }
        try {
            Boolean same = cqValue == chosenValue;
            insert new Complaint_Audit__c(Complaint__c = complaintId, Record_Id__c = String.valueOf(complaintId), Record_Name__c = name,
                Action__c = same ? ACCEPTED : CHANGED, Suggestion_Key__c = key, Field_Label__c = key, Suggestion__c = suggestionId,
                Old_Value__c = cqValue, New_Value__c = chosenValue,
                Reason__c = same || String.isBlank(reason) ? null : reason.trim().left(32768),
                Changed_By__c = who().left(255), Request_Id__c = request());
        } catch (Exception e) { /* the trail could not be written; the decision itself is saved */ }
    }

    public static void refuseChange(List<Complaint_Audit__c> rows) {
        for (Complaint_Audit__c r : rows) { r.addError('An audit entry cannot be changed or deleted.'); }
    }

    /** Step 1 saved: what CQ.AI suggested (the record, and the kind of problem) against what was chosen. Never throws. */
    public static void resolution(Id complaintId, String name, String sugResolution, String sugType, String why, String resolution, String type, String reason) {
        if (!enabled || sugResolution == null) { return; }
        try {
            List<String> facts = String.isBlank(why) ? null : new List<String>{ why };
            Id r = suggest(complaintId, name, KEY_RESOLUTION, sugResolution, sugResolution, facts);
            decide(complaintId, name, KEY_RESOLUTION, r, sugResolution, resolution, reason);
            if (sugResolution == 'Complaint' && sugType != null && resolution == 'Complaint') {
                Id t = suggest(complaintId, name, KEY_TYPE, sugType, sugType, facts);
                decide(complaintId, name, KEY_TYPE, t, sugType, type, reason);
            }
        } catch (Exception e) { /* never blocks the work */ }
    }

    /** The Field Action Review choice, against what CQ.AI suggested. Never throws. */
    public static void fieldAction(Id complaintId, String name, String suggestion, String why, String decision, String reason) {
        if (!enabled || String.isBlank(suggestion) || String.isBlank(decision)) { return; }
        try {
            Id s = suggest(complaintId, name, FIELD_ACTION, suggestion, suggestion, String.isBlank(why) ? null : new List<String>{ why });
            decide(complaintId, name, FIELD_ACTION, s, suggestion, decision == 'Sent for Review' ? 'Send for Review' : decision, reason);
        } catch (Exception e) { /* never blocks the work */ }
    }
}
