/**
 * CqDocAudit: the CQ.AI audit trail for Controlled Documents (Document_Audit__c), written the way CqNcAudit writes the NC's.
 * It keeps what CQ's own Controlled Document Record Activity does not: each CQ.AI Suggestion made while a document is created
 * (title, category, number, what it is for) with what it rests on, the decision a person made on it (Accepted, or Changed
 * with CQ.AI's value, the person's value and a reason), and a note for each thing CQ does not log: Created, Started From
 * Template, Replaced File, Revised. CQ's activity and signatures stay in CQ's record activity; reviewer comments stay in
 * CqDocComment__c; CqAuditTrail shows all of them in one timeline.
 *
 * Entries are written in system mode: people read the trail but can never create, edit or delete entries themselves
 * (CqDocAuditLock). Entries keep the document's id and name as text, so they outlive the document. Logging never blocks the
 * work: a failure to write an entry is swallowed, so a document is not lost because the trail could not be written.
 */
public without sharing class CqDocAudit {
    public static final String SUGGESTED = 'CQ.AI Suggested';
    public static final String ACCEPTED = 'Accepted';
    public static final String CHANGED = 'Changed';
    public static final String CQ_AI = 'CQ.AI';

    public static final String CREATED = 'Created';
    public static final String FROM_TEMPLATE = 'Started From Template';
    public static final String REPLACED = 'Replaced File';
    public static final String REVISED = 'Revised';
    public static final String SENT_FOR_REVIEW = 'Sent For Review';
    public static final String REVIEWER_FINISHED = 'Reviewer Finished';
    public static final String REVIEW_COMPLETED = 'Review Completed';
    public static final String SENT_FOR_APPROVAL = 'Sent For Approval';
    public static final String RELEASED = 'Released';

    /** The keys of what CQ.AI suggests in New Document, in the order the screen shows them. */
    public static final List<String> KEYS = new List<String>{ 'Title', 'Category', 'Number', 'Description' };

    @TestVisible static Boolean enabled = true;

    public static String who() { return UserInfo.getName() + ' (' + UserInfo.getUserName() + ')'; }
    static String request() {
        try { return Request.getCurrent().getRequestId(); } catch (Exception e) { return null; }
    }

    /**
     * Records a CQ.AI Suggestion, once: not again while the latest one for this key says the same. Returns the id of the
     * suggestion entry now standing for this key, or null if nothing could be written.
     */
    public static Id suggest(Id docId, String docName, String key, String value, List<String> facts) {
        if (!enabled || docId == null || String.isBlank(key) || String.isBlank(value)) { return null; }
        try {
            for (Document_Audit__c e : [SELECT Id, New_Value__c FROM Document_Audit__c WHERE Record_Id__c = :String.valueOf(docId)
                                        AND Action__c = :SUGGESTED AND Suggestion_Key__c = :key ORDER BY CreatedDate DESC, Name DESC LIMIT 1]) {
                if (e.New_Value__c == value) { return e.Id; }
            }
            Document_Audit__c row = new Document_Audit__c(Controlled_Document__c = docId, Record_Id__c = String.valueOf(docId), Record_Name__c = docName,
                Action__c = SUGGESTED, Suggestion_Key__c = key, Field_Label__c = key, Old_Value__c = value.left(32768), New_Value__c = value.left(32768),
                Facts__c = facts == null ? null : String.join(facts, '\n').left(32768),
                Changed_By__c = CQ_AI, Request_Id__c = request());
            insert row;
            return row.Id;
        } catch (Exception e) { return null; }
    }

    /** Records what a person decided on a suggestion: Accepted when they chose what CQ.AI suggested, otherwise Changed with their reason. */
    public static void decide(Id docId, String docName, String key, Id suggestionId, String cqValue, String chosenValue, String reason) {
        if (!enabled || docId == null || String.isBlank(key)) { return; }
        try {
            Boolean same = (cqValue == null ? '' : cqValue.trim()) == (chosenValue == null ? '' : chosenValue.trim());
            insert new Document_Audit__c(Controlled_Document__c = docId, Record_Id__c = String.valueOf(docId), Record_Name__c = docName,
                Action__c = same ? ACCEPTED : CHANGED, Suggestion_Key__c = key, Field_Label__c = key, Suggestion__c = suggestionId,
                Old_Value__c = cqValue, New_Value__c = chosenValue,
                Reason__c = same || String.isBlank(reason) ? null : reason.trim().left(32768),
                Changed_By__c = who().left(255), Request_Id__c = request());
        } catch (Exception e) { /* the trail could not be written; the decision itself is saved */ }
    }

    /** A note of something CQ does not log: Created, Started From Template, Replaced File, Revised. Never throws. */
    public static void note(Id docId, String docName, String action, String detail) {
        if (!enabled || docId == null || String.isBlank(action)) { return; }
        try {
            insert new Document_Audit__c(Controlled_Document__c = docId, Record_Id__c = String.valueOf(docId), Record_Name__c = docName,
                Action__c = action, New_Value__c = String.isBlank(detail) ? null : detail.left(32768),
                Changed_By__c = who().left(255), Request_Id__c = request());
        } catch (Exception e) { /* the trail could not be written; the work itself is saved */ }
    }

    /**
     * A new document was made (New Document). auditJson is what the screen was showing as CQ.AI's suggestions, as
     * {"Title": {"v": "...", "why": "..."}, "Category": {...}, "Number": {...}, "Description": {...}, "reasons": {"Title": "..."}}.
     * Each suggestion is recorded with its why, then the decision on it against what the person created the document with.
     * Without it (a template, or no file read), only the Created note is written.
     */
    public static void created(Id docId, String docName, String auditJson, Map<String, String> chosen, String templateName) {
        if (!enabled || docId == null) { return; }
        try {
            note(docId, docName, CREATED, 'Created as a Draft at revision ' + (chosen == null || chosen.get('Revision') == null ? '001' : chosen.get('Revision')));
            if (String.isNotBlank(templateName)) { note(docId, docName, FROM_TEMPLATE, 'Started from the template “' + templateName + '”'); }
            if (String.isBlank(auditJson)) { return; }
            Map<String, Object> all = (Map<String, Object>) JSON.deserializeUntyped(auditJson);
            Map<String, Object> reasons = all.get('reasons') instanceof Map<String, Object> ? (Map<String, Object>) all.get('reasons') : new Map<String, Object>();
            for (String key : KEYS) {
                if (!(all.get(key) instanceof Map<String, Object>)) { continue; }
                Map<String, Object> s = (Map<String, Object>) all.get(key);
                String v = s.get('v') == null ? null : String.valueOf(s.get('v'));
                if (String.isBlank(v)) { continue; }
                String why = s.get('why') == null ? null : String.valueOf(s.get('why'));
                Id sug = suggest(docId, docName, key, v, String.isBlank(why) ? null : new List<String>{ why });
                String mine = chosen == null ? null : chosen.get(key);
                decide(docId, docName, key, sug, v, mine, reasons.get(key) == null ? null : String.valueOf(reasons.get(key)));
            }
        } catch (Exception e) { /* never blocks making the document */ }
    }

    /** Before update or delete of an entry: never allowed, for anyone. */
    public static void refuseChange(List<Document_Audit__c> rows) {
        for (Document_Audit__c r : rows) { r.addError('An audit entry cannot be changed or deleted.'); }
    }
}
