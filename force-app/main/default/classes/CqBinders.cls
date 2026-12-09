/**
 * CqBinders: CQ's document binders on Quality Home (Lou, 7 Dec 2026; mockup "Create a Complaint Mockup", boards Binders 1-2).
 *
 * A binder (compliancequest__SQX_Binder__c) files controlled documents into folders. CQ keeps them as JSON: the binder's
 * own filter in Filter__c and its folders in SubFolders__c, each folder {id, name, folders, filters}. A filter's document
 * part ("df") is a condition {field, operator, s_value} or a group {filters: [...], logic: AND | OR}; a folder's documents
 * meet the binder's filter, every parent folder's filter and its own. Binders and their folders are set up in CQ.
 *
 * Everything runs as the person (with sharing, user mode), so they see the binders and documents they are allowed to.
 * Nothing here changes a record.
 */
public with sharing class CqBinders {
    static final String DOC = 'compliancequest__SQX_Controlled_Document__c';
    static final Integer MAX_FOLDERS = 60;        // counts are one query each
    static final String NOTHING = 'Id = null';    // a filter we can't read matches no document, never every one

    public class Folder {
        @AuraEnabled public String id; @AuraEnabled public String name; @AuraEnabled public Integer count;
    }
    public class Binder {
        @AuraEnabled public Id id; @AuraEnabled public String name;
        @AuraEnabled public List<Folder> folders = new List<Folder>();
    }
    public class Doc {
        @AuraEnabled public Id id; @AuraEnabled public String num; @AuraEnabled public String title;
        @AuraEnabled public String revision; @AuraEnabled public Date effective;
        @AuraEnabled public Id versionId;   // the file's latest version, for its thumbnail; null when the document has no file
        @AuraEnabled public Id fileId;      // the file (ContentDocument), opened in the file viewer
    }
    public class Opened {
        @AuraEnabled public String binder; @AuraEnabled public String folder;
        @AuraEnabled public List<Doc> docs = new List<Doc>();
    }

    /** The binders the person can see, each folder with how many documents it holds. Nested folders read "Parent › Child". */
    @AuraEnabled
    public static List<Binder> binders() {
        List<Binder> out = new List<Binder>();
        Integer budget = MAX_FOLDERS;
        for (compliancequest__SQX_Binder__c b : rows(null)) {
            Binder x = new Binder();
            x.id = b.Id; x.name = b.Name;
            for (Flat f : flatten(b)) {
                if (budget-- <= 0) { break; }
                Folder y = new Folder(); y.id = f.id; y.name = f.name;
                try {
                    y.count = Database.countQuery('SELECT COUNT() FROM ' + DOC + ' WHERE ' + f.clause, AccessLevel.USER_MODE);
                } catch (Exception e) {
                    y.count = 0;
                }
                x.folders.add(y);
            }
            if (!x.folders.isEmpty()) { out.add(x); }
        }
        return out;
    }

    /** One folder's documents, by number. */
    @AuraEnabled
    public static Opened folder(Id binderId, String folderId) {
        List<compliancequest__SQX_Binder__c> bs = rows(binderId);
        if (bs.isEmpty()) { throw new AuraHandledException('That binder is not available to you.'); }
        Opened o = new Opened();
        o.binder = bs[0].Name;
        for (Flat f : flatten(bs[0])) {
            if (f.id != folderId) { continue; }
            o.folder = f.name;
            List<SObject> docs;
            try {
                docs = Database.query('SELECT Id, compliancequest__Document_Number__c, compliancequest__Title__c, compliancequest__Revision__c,'
                    + ' compliancequest__Effective_Date__c, compliancequest__Valid_Content_Reference__c FROM ' + DOC + ' WHERE ' + f.clause
                    + ' ORDER BY compliancequest__Document_Number__c LIMIT 500', AccessLevel.USER_MODE);
            } catch (Exception e) {
                throw new AuraHandledException('This folder\'s filter could not be read: ' + e.getMessage());
            }
            for (SObject s : docs) {
                Doc d = new Doc();
                d.id = s.Id; d.num = (String) s.get('compliancequest__Document_Number__c'); d.title = (String) s.get('compliancequest__Title__c');
                d.revision = (String) s.get('compliancequest__Revision__c'); d.effective = (Date) s.get('compliancequest__Effective_Date__c');
                o.docs.add(d);
            }
            thumbnails(o.docs, docs);
            return o;
        }
        throw new AuraHandledException('That folder is no longer in ' + o.binder + '.');
    }

    /**
     * Each document's file, for its thumbnail (Lou, 7 Dec 2026). CQ keeps the file to show in Valid_Content_Reference__c,
     * a ContentDocument id (or a ContentVersion id); the thumbnail is drawn from that file's latest version.
     */
    @TestVisible
    static void thumbnails(List<Doc> out, List<SObject> docs) {
        Map<Id, Id> docToFile = new Map<Id, Id>();
        Set<Id> files = new Set<Id>(), versions = new Set<Id>();
        for (SObject s : docs) {
            String ref = (String) s.get('compliancequest__Valid_Content_Reference__c');
            if (String.isBlank(ref)) { continue; }
            try {
                Id f = Id.valueOf(ref);
                docToFile.put(s.Id, f);
                if (ref.startsWith('069')) { files.add(f); } else if (ref.startsWith('068')) { versions.add(f); }
            } catch (Exception e) { /* not an id: no thumbnail */ }
        }
        Map<Id, Id> latest = new Map<Id, Id>();     // file -> its latest version
        Map<Id, Id> fileOf = new Map<Id, Id>();     // version -> its file
        if (!files.isEmpty()) {
            for (ContentDocument cd : [SELECT Id, LatestPublishedVersionId FROM ContentDocument WHERE Id IN :files WITH USER_MODE]) {
                latest.put(cd.Id, cd.LatestPublishedVersionId);
            }
        }
        if (!versions.isEmpty()) {
            for (ContentVersion cv : [SELECT Id, ContentDocumentId FROM ContentVersion WHERE Id IN :versions WITH USER_MODE]) {
                fileOf.put(cv.Id, cv.ContentDocumentId);
            }
        }
        for (Doc d : out) {
            Id f = docToFile.get(d.id);
            if (f == null) { continue; }
            Boolean isVersion = String.valueOf(f).startsWith('068');
            d.versionId = isVersion ? (fileOf.containsKey(f) ? f : null) : latest.get(f);
            d.fileId = isVersion ? fileOf.get(f) : (latest.containsKey(f) ? f : null);
        }
    }

    // ------------------------------------------------------------ reading CQ's binder JSON

    static List<compliancequest__SQX_Binder__c> rows(Id one) {
        String q = 'SELECT Id, Name, compliancequest__Filter__c, compliancequest__SubFolders__c FROM compliancequest__SQX_Binder__c'
            + (one == null ? '' : ' WHERE Id = :one') + ' ORDER BY Name LIMIT 20';
        return (List<compliancequest__SQX_Binder__c>) Database.queryWithBinds(q, new Map<String, Object>{ 'one' => one }, AccessLevel.USER_MODE);
    }

    class Flat { String id; String name; String clause; }

    @TestVisible
    static List<Flat> flatten(compliancequest__SQX_Binder__c b) {
        List<Flat> out = new List<Flat>();
        String root = filterOf(parse(b.compliancequest__Filter__c));
        Object folders = parse(b.compliancequest__SubFolders__c);
        if (folders instanceof List<Object>) { walk((List<Object>) folders, '', new List<String>{ root }, out); }
        return out;
    }
    static void walk(List<Object> folders, String prefix, List<String> parents, List<Flat> out) {
        for (Object o : folders) {
            if (!(o instanceof Map<String, Object>)) { continue; }
            Map<String, Object> f = (Map<String, Object>) o;
            List<String> conds = new List<String>(parents);
            conds.add(filterOf(f.get('filters')));
            Flat x = new Flat();
            x.id = String.valueOf(f.get('uuid') != null ? f.get('uuid') : f.get('id'));
            x.name = prefix + String.valueOf(f.get('name'));
            x.clause = joinAnd(conds);
            out.add(x);
            if (f.get('folders') instanceof List<Object>) { walk((List<Object>) f.get('folders'), x.name + ' › ', conds, out); }
        }
    }
    static Object parse(String s) {
        if (String.isBlank(s)) { return null; }
        try { return JSON.deserializeUntyped(s); } catch (Exception e) { return null; }
    }
    /** The document part of a filter ({df, ff, tf}) as a SOQL condition; null when it has none. */
    static String filterOf(Object filters) {
        if (!(filters instanceof Map<String, Object>)) { return null; }
        return cond(((Map<String, Object>) filters).get('df'));
    }
    static String joinAnd(List<String> conds) {
        List<String> parts = new List<String>();
        for (String c : conds) { if (String.isNotBlank(c)) { parts.add('(' + c + ')'); } }
        return parts.isEmpty() ? 'Id != null' : String.join(parts, ' AND ');
    }

    @TestVisible
    static String cond(Object node) {
        if (!(node instanceof Map<String, Object>)) { return null; }
        Map<String, Object> m = (Map<String, Object>) node;
        if (m.get('filters') instanceof List<Object>) {
            List<String> parts = new List<String>();
            for (Object c : (List<Object>) m.get('filters')) {
                String s = cond(c);
                if (String.isNotBlank(s)) { parts.add('(' + s + ')'); }
            }
            if (parts.isEmpty()) { return null; }
            return String.join(parts, 'OR'.equalsIgnoreCase(String.valueOf(m.get('logic'))) ? ' OR ' : ' AND ');
        }
        if (m.get('field') == null) { return null; }
        return leaf(String.valueOf(m.get('field')), String.valueOf(m.get('operator')), m);
    }

    static Map<String, Schema.SObjectField> docFields;
    static String leaf(String field, String op, Map<String, Object> m) {
        if (docFields == null) { docFields = Schema.getGlobalDescribe().get(DOC).getDescribe().fields.getMap(); }
        Schema.SObjectField f = docFields.get(field.toLowerCase());
        if (f == null) { return NOTHING; }
        Schema.DescribeFieldResult d = f.getDescribe();
        String name = d.getName();
        Object raw = m.get('s_value');
        if (m.get('usv_function') != null) {
            // CQ's user-specific values: only "addDays" can be worked out here (a person's own department and the like can't)
            if (String.valueOf(m.get('usv_function')) != 'addDays') { return NOTHING; }
            try { raw = String.valueOf(Date.today().addDays(Integer.valueOf(String.valueOf(m.get('usv_param'))))); } catch (Exception e) { return NOTHING; }
        }
        String v = raw == null ? '' : String.valueOf(raw);
        Schema.DisplayType t = d.getType();
        if (op == 'contains' || op == 'startswith' || op == 'doesnotcontain') {
            String pat = String.escapeSingleQuotes(v).replace('%', '\\%').replace('_', '\\_');
            String lk = name + ' LIKE \'' + (op == 'startswith' ? '' : '%') + pat + '%\'';
            return op == 'doesnotcontain' ? '(NOT ' + lk + ')' : lk;
        }
        Map<String, String> ops = new Map<String, String>{ 'eq' => '=', 'neq' => '!=', 'ne' => '!=', 'gt' => '>', 'gte' => '>=', 'lt' => '<', 'lte' => '<=' };
        if (!ops.containsKey(op)) { return NOTHING; }
        String lit;
        try {
            if (t == Schema.DisplayType.DATE) { lit = String.isBlank(v) ? 'null' : String.valueOf(Date.valueOf(v.left(10))); }
            else if (t == Schema.DisplayType.DATETIME) { lit = String.isBlank(v) ? 'null' : Datetime.valueOfGmt(v.replace('T', ' ').left(19)).formatGmt('yyyy-MM-dd\'T\'HH:mm:ss\'Z\''); }
            else if (t == Schema.DisplayType.BOOLEAN) { lit = String.valueOf(Boolean.valueOf(v)); }
            else if (t == Schema.DisplayType.DOUBLE || t == Schema.DisplayType.INTEGER || t == Schema.DisplayType.CURRENCY
                     || t == Schema.DisplayType.PERCENT || t == Schema.DisplayType.LONG) { lit = String.isBlank(v) ? 'null' : String.valueOf(Decimal.valueOf(v)); }
            else { lit = String.isBlank(v) ? 'null' : '\'' + String.escapeSingleQuotes(v) + '\''; }
        } catch (Exception e) {
            return NOTHING;
        }
        if (lit == 'null' && op != 'eq' && op != 'neq' && op != 'ne') { return NOTHING; }
        return name + ' ' + ops.get(op) + ' ' + lit;
    }
}
