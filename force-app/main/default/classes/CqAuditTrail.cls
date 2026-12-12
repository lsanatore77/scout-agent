/**
 * CqAuditTrail: what the Audit Trail pop-up (c-cq-audit-trail) shows for a record: one timeline, newest first, of every
 * change, every CQ.AI Suggestion with its facts and records, every decision on a suggestion, and every signature;
 * and the signatures on their own, with the committee seats still waiting.
 *
 * Field Action Reviews, Field Actions, Nonconformances and Complaints (version 1: suggestions, decisions, CQ activity, signatures); other workspaces add their record type here as they move to the workspace model.
 * Every electronic signature (CqEsign) shows here, in the timeline and in the Signatures list (docs/esignature.md).
 * The person must be able to read the record; the entries themselves are read in system mode, as they are written.
 */
public with sharing class CqAuditTrail {

    public class Src { @AuraEnabled public String label; @AuraEnabled public String id; }
    public class Entry implements Comparable {
        /** Newest first. */
        public Integer compareTo(Object o) {
            Datetime b = ((Entry) o).at;
            if (at == b) { return 0; }
            if (at == null) { return 1; }
            if (b == null) { return -1; }
            return at > b ? -1 : 1;
        }
        @AuraEnabled public String id; @AuraEnabled public Datetime at; @AuraEnabled public String who; @AuraEnabled public Boolean cq = false;
        @AuraEnabled public String kind;      // suggestion, decision, edit, signature, create, delete
        @AuraEnabled public String title; @AuraEnabled public String detail;
        @AuraEnabled public List<String> facts = new List<String>();
        @AuraEnabled public List<Src> sources = new List<Src>();
        @AuraEnabled public String result;    // for a suggestion: Accepted, Changed, Not Answered Yet, Replaced
        @AuraEnabled public String resultBy;
        @AuraEnabled public Boolean changed = false;   // a decision that went against CQ.AI, or a suggestion that was changed
        @AuraEnabled public String cqValue; @AuraEnabled public String personValue; @AuraEnabled public String reason;
        @AuraEnabled public String suggestionId; @AuraEnabled public Datetime suggestionAt;
    }
    public class Sign {
        @AuraEnabled public String key; @AuraEnabled public Datetime at; @AuraEnabled public String who; @AuraEnabled public String seat;
        @AuraEnabled public String meaning; @AuraEnabled public String comment; @AuraEnabled public String verified;
        @AuraEnabled public Boolean waiting = false;
    }
    public class Trail {
        @AuraEnabled public String name;
        @AuraEnabled public List<Entry> entries = new List<Entry>();
        @AuraEnabled public List<Sign> signatures = new List<Sign>();
        @AuraEnabled public String signLine;     // e.g. 2 of 3 committee seats signed, 1 waiting
    }

    @AuraEnabled
    public static Trail get(Id recordId) {
        if (recordId != null && recordId.getSObjectType() == Field_Action__c.SObjectType) { return fieldAction(recordId); }
        if (recordId != null && recordId.getSObjectType() == compliancequest__SQX_Nonconformance__c.SObjectType) { return nonconformance(recordId); }
        if (recordId != null && recordId.getSObjectType() == compliancequest__SQX_Complaint__c.SObjectType) { return complaint(recordId); }
        if (recordId != null && recordId.getSObjectType() == compliancequest__SQX_Controlled_Document__c.SObjectType) { return controlledDocument(recordId); }
        if (recordId == null || recordId.getSObjectType() != Field_Action_Review__c.SObjectType) {
            throw new AuraHandledException('The audit trail is not available for this record yet.');
        }
        Field_Action_Review__c r;
        try {
            r = [SELECT Id, Name, Status__c, Committee_Approval__c, Emergency__c, Emergency_Reason__c, Recommended_By__r.Name, Recommended_On__c
                 FROM Field_Action_Review__c WHERE Id = :recordId WITH USER_MODE];
        } catch (QueryException e) {
            throw new AuraHandledException('You do not have access to this record.');
        }
        Trail t = new Trail();
        t.name = r.Name;
        t.entries = entries(recordId);
        signatures(t, r);
        return t;
    }

    /**
     * A Field Action's trail: every scope change, newest first. Each lot added or removed, by whom (or Automatic, when a
     * Full scope widened itself), and the reason given. The Scope step no longer lists these itself.
     */
    private static Trail fieldAction(Id recordId) {
        Field_Action__c fa;
        try {
            fa = [SELECT Id, Name, Status__c, Closed_By__r.Name, Closed_On__c, Closure_Summary__c,
                         Strategy_Confirmed_By__r.Name, Strategy_Confirmed_On__c, Action_Type__c, Depth__c, Check_Level__c,
                         CQAI_Suggested_Action_Type__c, CQAI_Suggested_Depth__c, CQAI_Suggested_Check_Level__c, Strategy_Reason__c
                  FROM Field_Action__c WHERE Id = :recordId WITH USER_MODE];
        } catch (QueryException e) {
            throw new AuraHandledException('You do not have access to this record.');
        }
        Trail t = new Trail();
        t.name = fa.Name;
        for (Field_Action_Scope_Change__c c : [SELECT Id, Lot_Number__c, Change__c, How__c, Reason__c, CreatedBy.Name, CreatedDate
                                               FROM Field_Action_Scope_Change__c WHERE Field_Action__c = :recordId WITH USER_MODE
                                               ORDER BY CreatedDate DESC, Name DESC LIMIT 1000]) {
            Boolean removed = c.Change__c == 'Removed';
            Entry x = new Entry();
            x.id = c.Id; x.at = c.CreatedDate; x.kind = 'scope';
            x.who = c.How__c == 'Automatic' ? 'Automatic' : c.CreatedBy.Name;
            x.title = (removed ? 'Removed Lot ' : 'Added Lot ') + c.Lot_Number__c + (removed ? ' From Scope' : ' to Scope');
            List<String> bits = new List<String>();
            if (c.How__c == 'Review') { bits.add('With the review decision'); }
            if (String.isNotBlank(c.Reason__c)) { bits.add(c.Reason__c); }
            x.detail = bits.isEmpty() ? null : String.join(bits, ': ');
            t.entries.add(x);
        }
        // the confirmed strategy, set against CQ.AI's suggestion as a review's decisions are: what each was, and why they differ
        if (fa.Strategy_Confirmed_On__c != null) {
            String chosen = strategyText(fa.Action_Type__c, fa.Depth__c, fa.Check_Level__c);
            String ai = fa.CQAI_Suggested_Action_Type__c == null && fa.CQAI_Suggested_Depth__c == null && fa.CQAI_Suggested_Check_Level__c == null ? null
                : strategyText(fa.CQAI_Suggested_Action_Type__c, fa.CQAI_Suggested_Depth__c, fa.CQAI_Suggested_Check_Level__c);
            Entry x = new Entry();
            x.id = fa.Id + '-strategy'; x.at = fa.Strategy_Confirmed_On__c; x.kind = 'decision'; x.who = fa.Strategy_Confirmed_By__r?.Name;
            x.changed = ai != null && ai != chosen;
            x.title = x.changed ? 'Changed CQ.AI Suggestion: Strategy' : ai != null ? 'Accepted CQ.AI Suggestion: Strategy' : 'Confirmed the Strategy';
            if (x.changed) { x.cqValue = ai; x.personValue = chosen; x.reason = fa.Strategy_Reason__c; } else { x.detail = chosen; }
            t.entries.add(x);
        }
        // closing it, and the signatures: each in the timeline, and the signatures again in their own list
        if (fa.Closed_On__c != null) {
            Entry x = new Entry();
            x.id = fa.Id + '-closed'; x.at = fa.Closed_On__c; x.kind = 'decision'; x.who = fa.Closed_By__r?.Name;
            x.title = 'Closed the Field Action'; x.detail = cut(fa.Closure_Summary__c, 600);
            t.entries.add(x);
        }
        for (Field_Action_Record_Activity__c a : new Reader().faSignaturesOf(recordId)) {
            Sign s = new Sign();
            s.key = a.Id; s.at = a.CreatedDate; s.who = a.CreatedBy.Name; s.seat = 'Recall Coordinator';
            s.meaning = String.isNotBlank(a.Purpose_Of_Signature__c) ? a.Purpose_Of_Signature__c : 'Close Field Action';
            s.comment = String.isNotBlank(a.Comment_Long__c) ? a.Comment_Long__c : a.Comment__c;
            s.verified = a.Verified_By__c == CqEsigBridge.PASSWORD ? 'Password checked'
                : a.Verified_By__c == CqEsigBridge.PASSWORD + CqFaSignable.DEMO ? 'Password checked · signed in Demo Mode'
                : String.isBlank(a.Verified_By__c) ? 'Recorded by CQ' : a.Verified_By__c;
            t.signatures.add(s);
            Entry x = new Entry();
            x.id = a.Id; x.at = a.CreatedDate; x.kind = 'signature'; x.who = a.CreatedBy.Name;
            x.title = 'Signed: ' + s.meaning + (a.Verified_By__c == CqEsigBridge.PASSWORD + CqFaSignable.DEMO ? ' (Demo Mode)' : ''); x.detail = s.comment;
            t.entries.add(x);
        }
        t.entries.sort();
        t.signLine = t.signatures.isEmpty() ? (fa.Status__c == 'Closed' ? 'Closed without a signature' : 'Waiting for the recall coordinator')
            : t.signatures.size() == 1 ? '1 signature' : t.signatures.size() + ' signatures';
        return t;
    }

    /**
     * A Nonconformance's trail (version 1): CQ.AI Suggestions and the decisions on them (NC_Audit__c), and everything CQ
     * keeps in the NC's Record Activity: its activity, and its electronic signatures (also listed on their own).
     */
    private static Trail nonconformance(Id recordId) {
        compliancequest__SQX_Nonconformance__c nc;
        try {
            nc = [SELECT Id, Name FROM compliancequest__SQX_Nonconformance__c WHERE Id = :recordId WITH USER_MODE];
        } catch (QueryException e) {
            throw new AuraHandledException('You do not have access to this record.');
        }
        Trail t = new Trail();
        t.name = nc.Name;
        Reader rd = new Reader();
        t.entries = auditEntries(rd.ncRowsOf(String.valueOf(recordId)));
        for (compliancequest__SQX_NC_Record_Activity__c a : rd.ncActivityOf(recordId)) {
            cqActivity(t, a.Id, a.CreatedDate, a.CreatedBy.Name, a.compliancequest__Modified_By__c, a.compliancequest__Type_of_Activity__c,
                a.compliancequest__Purpose_Of_Signature__c, a.compliancequest__Activity_Code2__c, a.compliancequest__Comment_Long__c);
        }
        t.entries.sort();
        t.signLine = t.signatures.isEmpty() ? 'No signatures yet' : t.signatures.size() == 1 ? '1 signature' : t.signatures.size() + ' signatures';
        return t;
    }

    /** A Complaint's trail (version 1): the same as a Nonconformance's, from Complaint_Audit__c and CQ's Complaint Record Activity. */
    private static Trail complaint(Id recordId) {
        compliancequest__SQX_Complaint__c c;
        try {
            c = [SELECT Id, Name FROM compliancequest__SQX_Complaint__c WHERE Id = :recordId WITH USER_MODE];
        } catch (QueryException e) {
            throw new AuraHandledException('You do not have access to this record.');
        }
        Trail t = new Trail();
        t.name = c.Name;
        Reader rd = new Reader();
        t.entries = auditEntries(rd.complaintRowsOf(String.valueOf(recordId)));
        for (compliancequest__SQX_Complaint_Record_Activity__c a : rd.complaintActivityOf(recordId)) {
            cqActivity(t, a.Id, a.CreatedDate, a.CreatedBy.Name, a.compliancequest__Modified_By__c, a.compliancequest__Type_of_Activity__c,
                a.compliancequest__Purpose_Of_Signature__c, a.compliancequest__Activity_Code__c, a.compliancequest__Comment_Long__c);
        }
        t.entries.sort();
        t.signLine = t.signatures.isEmpty() ? 'No signatures yet' : t.signatures.size() == 1 ? '1 signature' : t.signatures.size() + ' signatures';
        return t;
    }

    /**
     * A Controlled Document's trail (version 1): CQ.AI Suggestions and the decisions on them, and notes of what CQ does not log
     * (Document_Audit__c); everything CQ keeps in the document's Record Activity: its activity and electronic signatures (also
     * listed on their own); and the reviewers' comments with the author's decision on each (CqDocComment__c).
     */
    private static Trail controlledDocument(Id recordId) {
        compliancequest__SQX_Controlled_Document__c d;
        try {
            d = [SELECT Id, Name FROM compliancequest__SQX_Controlled_Document__c WHERE Id = :recordId WITH USER_MODE];
        } catch (QueryException e) {
            throw new AuraHandledException('You do not have access to this record.');
        }
        Trail t = new Trail();
        t.name = d.Name;
        Reader rd = new Reader();
        t.entries = auditEntries(rd.docRowsOf(String.valueOf(recordId)));
        for (compliancequest__SQX_Controlled_Doc_Record_Activity__c a : rd.docActivityOf(recordId)) {
            cqActivity(t, a.Id, a.CreatedDate, a.CreatedBy.Name, a.compliancequest__Modified_By__c, a.compliancequest__Type_of_Activity__c,
                a.compliancequest__Purpose_Of_Signature__c, a.compliancequest__Activity_Code2__c, a.compliancequest__Comment_Long__c);
        }
        for (CqDocComment__c c : rd.docCommentsOf(recordId)) {
            Entry x = new Entry();
            x.id = c.Id; x.at = c.CreatedDate; x.who = c.CreatedBy.Name; x.kind = 'edit';
            x.title = 'Reviewer comment' + (c.Page__c == null ? '' : ' on page ' + Integer.valueOf(c.Page__c));
            x.detail = cut(c.Comment__c, 600);
            t.entries.add(x);
            if (String.isNotBlank(c.Decision__c)) {
                Entry y = new Entry();
                y.id = c.Id + '-decision'; y.at = c.LastModifiedDate; y.who = c.DecidedBy__r.Name; y.kind = 'decision';
                y.changed = !c.Decision__c.startsWith('Merged');
                y.title = (y.changed ? 'Did not accept comment: ' : 'Merged comment: ') + cut(c.Comment__c, 80);
                y.detail = cut(c.Decision__c, 600);
                t.entries.add(y);
            }
        }
        t.entries.sort();
        t.signLine = t.signatures.isEmpty() ? 'No signatures yet' : t.signatures.size() == 1 ? '1 signature' : t.signatures.size() + ' signatures';
        return t;
    }

    /** The CQ.AI entries of an NC, a complaint or a document (same fields on all audit objects): suggestions, with their answer, decisions, and notes. */
    private static List<Entry> auditEntries(List<SObject> rows) {
        Map<Id, SObject> lastDecision = new Map<Id, SObject>();
        Map<Id, SObject> byId = new Map<Id, SObject>(rows);
        Set<String> newerSuggestion = new Set<String>();
        Set<Id> replaced = new Set<Id>();
        for (SObject e : rows) {
            Id sug = (Id) e.get('Suggestion__c');
            if (sug != null && !lastDecision.containsKey(sug)) { lastDecision.put(sug, e); }
            if ((String) e.get('Action__c') == CqNcAudit.SUGGESTED) {
                String key = (String) e.get('Suggestion_Key__c');
                if (newerSuggestion.contains(key)) { replaced.add(e.Id); } else { newerSuggestion.add(key); }
            }
        }
        List<Entry> out = new List<Entry>();
        for (SObject e : rows) {
            String action = (String) e.get('Action__c');
            Entry x = new Entry();
            x.id = e.Id; x.at = (Datetime) e.get('CreatedDate'); x.who = person((String) e.get('Changed_By__c'));
            if (action == CqNcAudit.SUGGESTED) {
                x.kind = 'suggestion'; x.cq = true; x.who = 'CQ';
                x.title = 'Suggested ' + e.get('Suggestion_Key__c') + ': ' + e.get('New_Value__c');
                String facts = (String) e.get('Facts__c'), sources = (String) e.get('Sources__c');
                if (String.isNotBlank(facts)) { x.facts = facts.split('\n'); }
                if (String.isNotBlank(sources)) {
                    try { x.sources = (List<Src>) JSON.deserialize(sources, List<Src>.class); } catch (Exception ex) { x.sources = new List<Src>(); }
                }
                SObject d = lastDecision.get(e.Id);
                if (d != null) {
                    x.changed = (String) d.get('Action__c') == CqNcAudit.CHANGED;
                    x.result = x.changed ? 'Changed' : 'Accepted';
                    x.resultBy = person((String) d.get('Changed_By__c'));
                } else {
                    x.result = replaced.contains(e.Id) ? 'Replaced' : 'Not Answered Yet';
                }
            } else if (action != CqNcAudit.ACCEPTED && action != CqNcAudit.CHANGED) {
                // a note of something CQ does not log (documents: Created, Started From Template, Replaced File, Revised)
                x.kind = action == CqDocAudit.REPLACED ? 'edit' : 'create';
                x.title = action; x.detail = (String) e.get('New_Value__c');
            } else {
                x.kind = 'decision';
                x.changed = action == CqNcAudit.CHANGED;
                x.title = (x.changed ? 'Changed CQ.AI Suggestion: ' : 'Accepted CQ.AI Suggestion: ') + e.get('Suggestion_Key__c');
                x.cqValue = (String) e.get('Old_Value__c'); x.personValue = (String) e.get('New_Value__c');
                x.detail = x.changed ? null : x.personValue;
                x.reason = (String) e.get('Reason__c');
                Id sug = (Id) e.get('Suggestion__c');
                SObject s = sug == null ? null : byId.get(sug);
                if (s != null) { x.suggestionId = s.Id; x.suggestionAt = (Datetime) s.get('CreatedDate'); }
            }
            out.add(x);
        }
        return out;
    }

    /** One row of CQ's own record activity: an e-signature (also listed on its own), or a line of CQ activity. */
    private static void cqActivity(Trail t, Id id, Datetime at, String createdBy, String modifiedBy, String typeOfActivity,
                                   String purpose, String code, String comment) {
        Boolean signed = typeOfActivity == 'E-Signature' || String.isNotBlank(purpose);
        String who = cqPerson(modifiedBy);
        if (who == 'Unknown') { who = createdBy; }
        Entry x = new Entry();
        x.id = id; x.at = at; x.who = who;
        if (signed) {
            Sign s = new Sign();
            s.key = id; s.at = at; s.who = who;
            s.meaning = String.isNotBlank(purpose) ? purpose : code;
            s.comment = comment;
            s.verified = modifiedBy != null && modifiedBy.contains('Password') ? 'Password checked' : 'Recorded by CQ';
            t.signatures.add(s);
            x.kind = 'signature'; x.title = 'Signed: ' + s.meaning; x.detail = cut(comment, 600);
        } else {
            x.kind = 'edit';
            x.title = String.isBlank(code) ? 'CQ activity' : 'CQ activity: ' + code;
            x.detail = cut(comment, 600);
        }
        t.entries.add(x);
    }

    /** CQ writes who as "username/ Name/ Profile"; our signatures write "Name (username)". The trail shows the name. */
    private static String cqPerson(String modifiedBy) {
        if (String.isBlank(modifiedBy)) { return 'Unknown'; }
        if (modifiedBy.contains('/ ')) {
            List<String> parts = modifiedBy.split('/');
            if (parts.size() > 1 && String.isNotBlank(parts[1])) { return parts[1].trim(); }
        }
        return person(modifiedBy);
    }

    private static String person(String changedBy) {
        if (String.isBlank(changedBy)) { return 'Unknown'; }
        Integer p = changedBy.lastIndexOf(' (');
        return p > 0 ? changedBy.left(p) : changedBy;
    }
    private static String cut(String s, Integer n) { return s == null ? null : s.abbreviate(n); }
    private static String strategyText(String action, String depth, String level) {
        return (action == null ? '—' : action) + ', to ' + (depth == null ? '—' : depth) + ' Level, ' + (level == null ? 'no check level' : level);
    }

    private static List<Entry> entries(Id recordId) {
        List<Field_Action_Review_Audit__c> rows = new Reader().rowsOf(String.valueOf(recordId));
        Map<String, String> named = names(rows);
        // the decisions on each suggestion, newest first (rows are newest first)
        Map<Id, Field_Action_Review_Audit__c> lastDecision = new Map<Id, Field_Action_Review_Audit__c>();
        Map<Id, Field_Action_Review_Audit__c> byId = new Map<Id, Field_Action_Review_Audit__c>(rows);
        Set<String> newerSuggestion = new Set<String>();     // keys whose latest suggestion has been seen (walking newest first)
        Set<Id> replaced = new Set<Id>();
        for (Field_Action_Review_Audit__c e : rows) {
            if (e.Suggestion__c != null && !lastDecision.containsKey(e.Suggestion__c)) { lastDecision.put(e.Suggestion__c, e); }
            if (e.Action__c == CqFarSuggestions.SUGGESTED) {
                if (newerSuggestion.contains(e.Suggestion_Key__c)) { replaced.add(e.Id); } else { newerSuggestion.add(e.Suggestion_Key__c); }
            }
        }

        List<Entry> out = new List<Entry>();
        for (Field_Action_Review_Audit__c e : rows) {
            Entry x = new Entry();
            x.id = e.Id; x.at = e.CreatedDate; x.who = person(e.Changed_By__c);
            if (e.Action__c == CqFarSuggestions.SUGGESTED) {
                x.kind = 'suggestion'; x.cq = true; x.who = 'CQ';
                x.title = 'Suggested ' + e.Suggestion_Key__c + ': ' + e.New_Value__c;
                if (String.isNotBlank(e.Facts__c)) { x.facts = e.Facts__c.split('\n'); }
                if (String.isNotBlank(e.Sources__c)) {
                    try { x.sources = (List<Src>) JSON.deserialize(e.Sources__c, List<Src>.class); } catch (Exception ex) { x.sources = new List<Src>(); }
                }
                Field_Action_Review_Audit__c d = lastDecision.get(e.Id);
                if (d != null) {
                    x.result = d.Action__c == CqFarSuggestions.CHANGED ? 'Changed' : 'Accepted';
                    x.changed = d.Action__c == CqFarSuggestions.CHANGED;
                    x.resultBy = person(d.Changed_By__c);
                } else {
                    x.result = replaced.contains(e.Id) ? 'Replaced' : 'Not Answered Yet';
                }
            } else if (e.Action__c == CqFarSuggestions.ACCEPTED || e.Action__c == CqFarSuggestions.CHANGED) {
                x.kind = 'decision';
                x.changed = e.Action__c == CqFarSuggestions.CHANGED;
                x.title = (x.changed ? 'Changed CQ.AI Suggestion: ' : 'Accepted CQ.AI Suggestion: ') + e.Suggestion_Key__c;
                x.cqValue = e.Old_Value__c; x.personValue = e.New_Value__c;
                x.detail = x.changed ? null : e.New_Value__c;
                x.reason = e.Reason__c;
                if (x.changed && String.isBlank(x.reason)) { x.reason = 'No reason recorded: submitted from the earlier Field Action Workspace.'; }
                Field_Action_Review_Audit__c s = e.Suggestion__c == null ? null : byId.get(e.Suggestion__c);
                if (s != null) { x.suggestionId = s.Id; x.suggestionAt = s.CreatedDate; }
            } else if (e.Action__c == CqFarAudit.SIGNED) {
                x.kind = 'signature';
                x.title = 'Signed';
                x.detail = 'Signature meaning: ' + e.New_Value__c;
            } else if (e.Action__c == CqFarAudit.CREATED) {
                x.kind = 'create'; x.title = 'Created ' + e.Record_Name__c;
            } else if (e.Action__c == CqFarAudit.DELETED) {
                x.kind = 'delete'; x.title = 'Deleted ' + e.Record_Name__c;
            } else {
                x.kind = 'edit';
                x.title = 'Edited ' + (e.Field_Label__c == null ? e.Field_Name__c : e.Field_Label__c);
                x.detail = 'Old: ' + (String.isBlank(e.Old_Value__c) ? '(blank)' : cut(shown(e.Old_Value__c, named), 300))
                    + ' · New: ' + (String.isBlank(e.New_Value__c) ? '(blank)' : cut(shown(e.New_Value__c, named), 300));
            }
            out.add(x);
        }
        return out;
    }

    // ---- lookups: an edit of a lookup field records the record id; the trail shows that record's name ----

    private static Id asId(String v) {
        if (String.isBlank(v) || (v.length() != 15 && v.length() != 18)) { return null; }
        try { return Id.valueOf(v); } catch (Exception e) { return null; }
    }
    private static String shown(String v, Map<String, String> named) {
        Id i = asId(v);
        return (i != null && named.containsKey(String.valueOf(i))) ? named.get(String.valueOf(i)) : v;
    }
    private static String nameFieldOf(Schema.SObjectType t) {
        for (Schema.SObjectField f : t.getDescribe().fields.getMap().values()) {
            Schema.DescribeFieldResult d = f.getDescribe();
            if (d.isNameField()) { return d.getName(); }
        }
        return null;
    }

    /**
     * The names of the records that lookup edits point to, by id. Read as the person (user mode): a record they cannot
     * see keeps showing its id. The entry itself still holds the id, which never changes, so the record stays traceable.
     */
    private static Map<String, String> names(List<Field_Action_Review_Audit__c> rows) {
        // by local name (no namespace), the way CqFarAudit stores Field_Name__c
        Map<String, Schema.SObjectField> fieldMap = new Map<String, Schema.SObjectField>();
        for (Schema.SObjectField sf : Schema.SObjectType.Field_Action_Review__c.fields.getMap().values()) {
            fieldMap.put(sf.getDescribe().getLocalName().toLowerCase(), sf);
        }
        Map<Schema.SObjectType, Set<Id>> byType = new Map<Schema.SObjectType, Set<Id>>();
        for (Field_Action_Review_Audit__c e : rows) {
            if (e.Action__c != CqFarAudit.EDITED || String.isBlank(e.Field_Name__c)) { continue; }
            Schema.SObjectField f = fieldMap.get(e.Field_Name__c.toLowerCase());
            if (f == null || f.getDescribe().getType() != Schema.DisplayType.REFERENCE) { continue; }
            for (String v : new List<String>{ e.Old_Value__c, e.New_Value__c }) {
                Id i = asId(v);
                if (i == null) { continue; }
                Schema.SObjectType t = i.getSObjectType();
                if (!byType.containsKey(t)) { byType.put(t, new Set<Id>()); }
                byType.get(t).add(i);
            }
        }
        Map<String, String> out = new Map<String, String>();
        for (Schema.SObjectType t : byType.keySet()) {
            try {
                String nameField = nameFieldOf(t);
                if (nameField == null) { continue; }
                Set<Id> ids = byType.get(t);
                String q = 'SELECT Id, ' + nameField + ' FROM ' + t.getDescribe().getName() + ' WHERE Id IN :ids';
                for (SObject r : Database.query(q, AccessLevel.USER_MODE)) {
                    Object n = r.get(nameField);
                    if (n != null) { out.put(String.valueOf(r.Id), String.valueOf(n)); }
                }
            } catch (Exception ex) { /* not readable: the id shows */ }
        }
        return out;
    }

    /** Every signature on the review, with its committee seat, and the seats still waiting on an open approval. */
    private static void signatures(Trail t, Field_Action_Review__c r) {
        // only the approval and its steps: the seat lists a coordinator chooses from (every active user) are not needed here
        CqFarCommittee.Info c;
        try {
            c = new CqFarCommittee.Info();
            if (r.Committee_Approval__c != null) { CqFarCommittee.loadApproval(c, r.Committee_Approval__c, false); }
        } catch (Exception e) { c = null; }
        Map<String, String> seatOf = new Map<String, String>();
        if (c != null) { for (CqFarCommittee.Step s : c.steps) { if (s.person != null) { seatOf.put(s.person, s.seat); } } }

        for (Field_Action_Review_Record_Activity__c a : new Reader().signaturesOf(r.Id)) {
            Sign s = new Sign();
            s.key = a.Id; s.at = a.CreatedDate; s.who = a.CreatedBy.Name; s.seat = seatOf.get(a.CreatedBy.Name);
            s.meaning = String.isNotBlank(a.Purpose_Of_Signature__c) ? a.Purpose_Of_Signature__c : a.Activity_Code__c;
            s.comment = String.isNotBlank(a.Comment_Long__c) ? a.Comment_Long__c : a.Comment__c;
            s.verified = a.Verified_By__c == CqEsigBridge.PASSWORD ? 'Password checked' : String.isBlank(a.Verified_By__c) ? 'Recorded by CQ' : a.Verified_By__c;
            t.signatures.add(s);
        }
        Integer seats = 0; Integer waiting = 0;
        if (c != null && CqFarChecklist.AWAITING.contains(r.Status__c)) {
            for (CqFarCommittee.Step s : c.steps) {
                seats++;
                if (s.status == 'Approved' || s.status == 'Rejected') { continue; }
                waiting++;
                Sign w = new Sign();
                w.key = s.id; w.who = s.person; w.seat = s.seat; w.meaning = 'Waiting'; w.waiting = true;
                t.signatures.add(w);
            }
            t.signLine = (seats - waiting) + ' of ' + seats + ' committee seats signed' + (waiting > 0 ? ' · ' + waiting + ' waiting' : '');
        } else {
            t.signLine = t.signatures.size() == 1 ? '1 signature' : t.signatures.size() + ' signatures';
        }
    }

    /** The entries and signature rows, read in system mode as they are written: the person's access is checked on the record. */
    private without sharing class Reader {
        List<Field_Action_Review_Audit__c> rowsOf(String recordId) {
            return [SELECT Id, Name, CreatedDate, Action__c, Changed_By__c, Field_Name__c, Field_Label__c, Old_Value__c, New_Value__c,
                           Record_Name__c, Suggestion_Key__c, Suggestion__c, Facts__c, Sources__c, Reason__c, Signature__c
                    FROM Field_Action_Review_Audit__c WHERE Record_Id__c = :recordId ORDER BY CreatedDate DESC, Name DESC LIMIT 1000];
        }
        List<SObject> ncRowsOf(String recordId) {
            return [SELECT Id, Name, CreatedDate, Action__c, Changed_By__c, Old_Value__c, New_Value__c, Suggestion_Key__c, Suggestion__c,
                           Facts__c, Sources__c, Reason__c
                    FROM NC_Audit__c WHERE Record_Id__c = :recordId ORDER BY CreatedDate DESC, Name DESC LIMIT 1000];
        }
        List<SObject> docRowsOf(String recordId) {
            return [SELECT Id, Name, CreatedDate, Action__c, Changed_By__c, Old_Value__c, New_Value__c, Suggestion_Key__c, Suggestion__c,
                           Facts__c, Sources__c, Reason__c
                    FROM Document_Audit__c WHERE Record_Id__c = :recordId ORDER BY CreatedDate DESC, Name DESC LIMIT 1000];
        }
        List<compliancequest__SQX_Controlled_Doc_Record_Activity__c> docActivityOf(Id recordId) {
            return [SELECT Id, CreatedDate, CreatedBy.Name, compliancequest__Activity_Code2__c, compliancequest__Type_of_Activity__c,
                           compliancequest__Purpose_Of_Signature__c, compliancequest__Comment_Long__c, compliancequest__Modified_By__c
                    FROM compliancequest__SQX_Controlled_Doc_Record_Activity__c WHERE compliancequest__SQX_Controlled_Document__c = :recordId
                    ORDER BY CreatedDate DESC LIMIT 500];
        }
        List<CqDocComment__c> docCommentsOf(Id recordId) {
            return [SELECT Id, CreatedDate, LastModifiedDate, CreatedBy.Name, Comment__c, Page__c, Decision__c, DecidedBy__r.Name
                    FROM CqDocComment__c WHERE Document__c = :recordId ORDER BY CreatedDate DESC LIMIT 500];
        }
        List<SObject> complaintRowsOf(String recordId) {
            return [SELECT Id, Name, CreatedDate, Action__c, Changed_By__c, Old_Value__c, New_Value__c, Suggestion_Key__c, Suggestion__c,
                           Facts__c, Sources__c, Reason__c
                    FROM Complaint_Audit__c WHERE Record_Id__c = :recordId ORDER BY CreatedDate DESC, Name DESC LIMIT 1000];
        }
        List<compliancequest__SQX_Complaint_Record_Activity__c> complaintActivityOf(Id recordId) {
            return [SELECT Id, CreatedDate, CreatedBy.Name, compliancequest__Activity_Code__c, compliancequest__Type_of_Activity__c,
                           compliancequest__Purpose_Of_Signature__c, compliancequest__Comment_Long__c, compliancequest__Modified_By__c
                    FROM compliancequest__SQX_Complaint_Record_Activity__c WHERE compliancequest__SQX_Complaint__c = :recordId
                    ORDER BY CreatedDate DESC LIMIT 500];
        }
        List<compliancequest__SQX_NC_Record_Activity__c> ncActivityOf(Id recordId) {
            return [SELECT Id, CreatedDate, CreatedBy.Name, compliancequest__Activity_Code2__c, compliancequest__Type_of_Activity__c,
                           compliancequest__Purpose_Of_Signature__c, compliancequest__Comment_Long__c, compliancequest__Modified_By__c
                    FROM compliancequest__SQX_NC_Record_Activity__c WHERE compliancequest__SQX_Nonconformance__c = :recordId
                    ORDER BY CreatedDate DESC LIMIT 500];
        }
        List<Field_Action_Record_Activity__c> faSignaturesOf(Id recordId) {
            return [SELECT Id, CreatedDate, CreatedBy.Name, Activity_Code__c, Purpose_Of_Signature__c, Comment__c, Comment_Long__c, Verified_By__c
                    FROM Field_Action_Record_Activity__c WHERE Field_Action__c = :recordId ORDER BY CreatedDate DESC LIMIT 200];
        }
        List<Field_Action_Review_Record_Activity__c> signaturesOf(Id recordId) {
            return [SELECT Id, CreatedDate, CreatedBy.Name, Activity_Code__c, Purpose_Of_Signature__c, Comment__c, Comment_Long__c, Verified_By__c
                    FROM Field_Action_Review_Record_Activity__c
                    WHERE Field_Action_Review__c = :recordId AND (Type_of_Activity__c = 'E-Signature' OR Purpose_Of_Signature__c != null)
                    ORDER BY CreatedDate DESC LIMIT 200];
        }
    }
}
