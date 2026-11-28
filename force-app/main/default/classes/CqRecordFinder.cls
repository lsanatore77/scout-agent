/**
 * All Quality Records (Lou, 28 Nov 2026; board "All Quality Records"): the Inbox's Find view. One list for finding any
 * quality record, with a visible type picker instead of a list view (or a tab) per type.
 *
 * Starts on All: every type together, newest first, with shared columns and one search (number, title, part, lot).
 * Picking a type adds its own Stage filter (that type's stages, Closed included). Each type shows how many records match,
 * so an empty one is plain to see. Owner and Opened filters apply to all.
 *
 * A type whose object or fields this org (or this person) cannot read is left out quietly: it shows 0, never an error.
 * with sharing and user mode: people only find what they can see.
 */
public with sharing class CqRecordFinder {
    public static final Integer MAX_ROWS = 100;

    /** One searchable type: its object and the fields that fill the shared columns (null when it has none). */
    public class Kind {
        public String key; public String label; public String obj; public String numberField; public String titleField;
        public String stageField; public String partField; public String lotField;
        Kind(String key, String label, String obj, String numberField, String titleField, String stageField, String partField, String lotField) {
            this.key = key; this.label = label; this.obj = obj; this.numberField = numberField; this.titleField = titleField;
            this.stageField = stageField; this.partField = partField; this.lotField = lotField;
        }
    }
    public static final List<Kind> KINDS = new List<Kind>{
        new Kind('nc', 'Nonconformances', 'compliancequest__SQX_Nonconformance__c', 'Name', 'compliancequest__NC_Title__c',
            'compliancequest__Record_Stage__c', 'compliancequest__SQX_Part__c', 'compliancequest__Lot_Number__c'),
        new Kind('complaint', 'Complaints', 'compliancequest__SQX_Complaint__c', 'Name', 'compliancequest__Complaint_Title__c',
            'compliancequest__Status__c', 'compliancequest__SQX_Part__c', 'compliancequest__Lot_Number__c'),
        new Kind('capa', 'CAPAs', 'compliancequest__SQX_CAPA__c', 'Name', 'compliancequest__Title__c',
            'compliancequest__Status__c', 'compliancequest__SQX_Part__c', null),
        new Kind('audit', 'Audits', 'compliancequest__SQX_Audit__c', 'Name', 'compliancequest__Title__c',
            'compliancequest__Status__c', null, null),
        new Kind('document', 'Documents', 'compliancequest__SQX_Controlled_Document__c', 'compliancequest__Document_Number__c', 'compliancequest__Title__c',
            'compliancequest__Document_Status__c', 'compliancequest__SQX_Part__c', null),
        new Kind('training', 'Training', 'compliancequest__SQX_Training_Session__c', 'Name', 'compliancequest__Title__c',
            'compliancequest__Status__c', null, null)
    };

    public class Row {
        @AuraEnabled public String kind; @AuraEnabled public String kindLabel; @AuraEnabled public Id id;
        @AuraEnabled public String num; @AuraEnabled public String title; @AuraEnabled public String part; @AuraEnabled public String lot;
        @AuraEnabled public String stage; @AuraEnabled public String owner; @AuraEnabled public Datetime opened;
    }
    public class Choice { @AuraEnabled public String value; @AuraEnabled public String label; @AuraEnabled public Integer count; }
    public class Result {
        @AuraEnabled public List<Choice> kinds = new List<Choice>();    // the picker: All first, then each type, with its count
        @AuraEnabled public List<Choice> stages = new List<Choice>();   // the picked type's stages; none on All
        @AuraEnabled public List<Row> rows = new List<Row>();
        @AuraEnabled public Integer total = 0;                          // matches in the view (rows stop at MAX_ROWS)
    }

    /**
     * kind: blank or 'all', or a type key. term: searched in number, title, part number and lot. owner: 'me' or blank.
     * days: opened in the last n days, blank for any time. stage: the picked type's stage value, blank for any.
     */
    @AuraEnabled
    public static Result find(String kind, String term, String owner, Integer days, String stage) {
        Result res = new Result();
        String k = String.isBlank(kind) ? 'all' : kind;
        String t = String.isBlank(term) ? null : term.trim();
        Integer allCount = 0;
        List<Row> rows = new List<Row>();
        for (Kind kd : KINDS) {
            Integer n = 0;
            try {
                String filter = whereFor(kd, t, owner, days, k == kd.key ? stage : null);
                Map<String, Object> binds = binds(t);
                n = Database.countQueryWithBinds('SELECT COUNT() FROM ' + kd.obj + filter, binds, AccessLevel.USER_MODE);
                if (k == 'all' || k == kd.key) { rows.addAll(rowsFor(kd, filter, binds)); }
            } catch (Exception e) {
                n = 0;   // this org or person cannot read this type: it just has nothing to show
            }
            Choice c = new Choice(); c.value = kd.key; c.label = kd.label; c.count = n;
            res.kinds.add(c);
            if (k == 'all' || k == kd.key) { res.total += n; }
            allCount += n;
            if (k == kd.key) { res.stages = stagesFor(kd); }
        }
        Choice all = new Choice(); all.value = 'all'; all.label = 'All'; all.count = allCount;
        res.kinds.add(0, all);
        rows.sort(new Newest());
        for (Row r : rows) { if (res.rows.size() < MAX_ROWS) { res.rows.add(r); } }
        return res;
    }

    static String whereFor(Kind kd, String t, String owner, Integer days, String stage) {
        List<String> w = new List<String>();
        if (t != null) {
            List<String> ors = new List<String>{ kd.numberField + ' LIKE :term', kd.titleField + ' LIKE :term' };
            if (kd.lotField != null) { ors.add(kd.lotField + ' LIKE :term'); }
            if (kd.partField != null) { ors.add(kd.partField.replace('__c', '__r') + '.compliancequest__Part_Number__c LIKE :term'); }
            w.add('(' + String.join(ors, ' OR ') + ')');
        }
        if (owner == 'me') { w.add('OwnerId = \'' + UserInfo.getUserId() + '\''); }
        if (days != null && days > 0) { w.add('CreatedDate = LAST_N_DAYS:' + days); }
        if (String.isNotBlank(stage) && kd.stageField != null) { w.add(kd.stageField + ' = \'' + String.escapeSingleQuotes(stage) + '\''); }
        return w.isEmpty() ? '' : ' WHERE ' + String.join(w, ' AND ');
    }
    static Map<String, Object> binds(String t) {
        Map<String, Object> b = new Map<String, Object>();
        if (t != null) { b.put('term', '%' + t.replace('%', '\\%').replace('_', '\\_') + '%'); }
        return b;
    }

    static List<Row> rowsFor(Kind kd, String filter, Map<String, Object> binds) {
        List<String> f = new List<String>{ 'Id', 'CreatedDate', 'Owner.Name', kd.numberField, kd.titleField };
        if (kd.numberField != 'Name') { f.add('Name'); }
        if (kd.stageField != null) { f.add('toLabel(' + kd.stageField + ')'); }
        if (kd.partField != null) { f.add(kd.partField.replace('__c', '__r') + '.compliancequest__Part_Number__c'); }
        if (kd.lotField != null) { f.add(kd.lotField); }
        String q = 'SELECT ' + String.join(f, ', ') + ' FROM ' + kd.obj + filter + ' ORDER BY CreatedDate DESC LIMIT ' + MAX_ROWS;
        List<Row> out = new List<Row>();
        for (SObject s : Database.queryWithBinds(q, binds, AccessLevel.USER_MODE)) {
            Row r = new Row();
            r.kind = kd.key; r.kindLabel = kd.label; r.id = s.Id; r.opened = (Datetime) s.get('CreatedDate');
            r.num = (String) s.get(kd.numberField); r.title = (String) s.get(kd.titleField);
            if (String.isBlank(r.num)) { r.num = (String) s.get('Name'); }
            r.stage = kd.stageField == null ? null : (String) s.get(kd.stageField);
            SObject o = s.getSObject('Owner'); r.owner = o == null ? null : (String) o.get('Name');
            if (kd.partField != null) {
                SObject p = s.getSObject(kd.partField.replace('__c', '__r'));
                r.part = p == null ? null : (String) p.get('compliancequest__Part_Number__c');
            }
            if (kd.lotField != null) { r.lot = (String) s.get(kd.lotField); }
            out.add(r);
        }
        return out;
    }

    /** The type's stages, in CQ's order. */
    static List<Choice> stagesFor(Kind kd) {
        List<Choice> out = new List<Choice>();
        try {
            Schema.DescribeFieldResult d = Schema.getGlobalDescribe().get(kd.obj).getDescribe().fields.getMap().get(kd.stageField).getDescribe();
            for (Schema.PicklistEntry p : d.getPicklistValues()) {
                if (!p.isActive()) { continue; }
                Choice c = new Choice(); c.value = p.getValue(); c.label = p.getLabel(); out.add(c);
            }
        } catch (Exception e) { /* no stages to filter by */ }
        return out;
    }

    class Newest implements Comparator<Row> {
        public Integer compare(Row a, Row b) {
            if (a.opened == b.opened) { return 0; }
            if (a.opened == null) { return 1; }
            if (b.opened == null) { return -1; }
            return a.opened > b.opened ? -1 : 1;
        }
    }
}
