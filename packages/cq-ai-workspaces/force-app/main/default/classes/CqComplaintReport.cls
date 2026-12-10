/**
 * Report a Complaint: the two-step popup behind the + on the Complaints card on Quality Home (Lou, 7 Dec 2026; mockup
 * "Create a Complaint Mockup"). It works like Report a Nonconformance (CqNcReport):
 *
 * Step 1: what happened, with @ to pick a lot or part (CqNcReport.mentions), files, and a possible duplicate (open
 * complaints on a lot written in the text, no AI) with Merge or Create.
 * Step 2: the duplicate again, CQ.AI's suggested description (Use This / Keep Mine, CqNcReport.suggestDescription), the
 * fields CQ.AI filled in (one list with one Edit), and the up-front questions. The questions come from the setup list
 * Complaint Question (custom metadata), so their wording and order change without code; each answer is saved on the
 * complaint's Reportability Questions related list (Complaint_Question_Answer__c) with the wording as it was asked.
 *
 * Create saves the complaint as a Complaint (it came from the Complaints card, Lou 7 Dec 2026) and submits it with CQ's
 * own Submit (activity code 'submit'), so it lands in Triage and CQ adds its Complaint Steps and hands it to its complaint
 * queue. The popup is our Draft. If CQ refuses the Submit (something it needs is missing), the complaint stays in Draft and
 * the person is told what to fill in. Merge adds the report to the existing complaint instead: a post on its feed and a
 * task for its owner.
 */
public with sharing class CqComplaintReport {
    static final List<String> OPEN_EXCLUDED = new List<String>{ 'Closed', 'Void' };
    public static final List<String> ANSWERS = new List<String>{ 'Yes', 'No', 'Unknown' };

    @TestVisible static String mockFill;

    // The fields CQ.AI is asked for, in CQ's Entity Extraction prompt.
    @TestVisible static final String ENTITIES = String.join(new List<String>{
        'TITLE (one line naming the product, what is wrong with it, and how the customer found it, for example: Cracked luer connectors on infusion sets at receipt. Under 80 characters, sentence case, no full stop. Leave out lot numbers, quantities, dates, part numbers and names of people)',
        'PART (the part number if one is written, otherwise the product or part name)',
        'LOT (the lot, batch or serial number, only if one is written)',
        'UNITS AFFECTED (how many units the complaint is about, as a number)',
        'CUSTOMER (the customer, hospital or company that complained)',
        'CONTACT (the name of the person who complained, only if written)',
        'OCCURRENCE DATE (when the problem happened, as yyyy-mm-dd)',
        'AWARE DATE (when the company was told, as yyyy-mm-dd)',
        'REQUESTED ACTION (what the customer asked for, a few words)',
        'COUNTRY (the country where it happened, only if written)'
    }, ', ');

    public class Option {
        @AuraEnabled public String value; @AuraEnabled public String label;
        Option(String value, String label) { this.value = value; this.label = label; }
    }
    public class Question {
        @AuraEnabled public String key; @AuraEnabled public String text; @AuraEnabled public Integer order;
    }
    public class Options {
        @AuraEnabled public List<Question> questions = new List<Question>();
        @AuraEnabled public List<Option> actions = new List<Option>();
        @AuraEnabled public List<Option> countries = new List<Option>();
        @AuraEnabled public Date today = Date.today();
    }
    public class Dup {
        @AuraEnabled public Id id; @AuraEnabled public String name; @AuraEnabled public String title;
        @AuraEnabled public String lot; @AuraEnabled public String account; @AuraEnabled public Date aware;
    }
    public class Fill {
        @AuraEnabled public Boolean cqai = false;
        @AuraEnabled public String title;
        @AuraEnabled public Id partId; @AuraEnabled public String partNumber; @AuraEnabled public String partName; @AuraEnabled public String partTerm;
        @AuraEnabled public String lot;
        @AuraEnabled public Integer quantity;
        @AuraEnabled public Id accountId; @AuraEnabled public String accountName; @AuraEnabled public String customerTerm;
        @AuraEnabled public Id contactId; @AuraEnabled public String contactName;
        @AuraEnabled public Date occurrence; @AuraEnabled public Date aware; @AuraEnabled public Date reported;
        @AuraEnabled public String action;
        @AuraEnabled public String country;
    }
    public class Created {
        @AuraEnabled public Id id; @AuraEnabled public String name; @AuraEnabled public String title;
        @AuraEnabled public String stage;
        @AuraEnabled public List<String> warnings = new List<String>();
    }
    public class Answer { public String key; public String text; public Integer order; public String answer; }
    public class Report {
        public String description; public String asReported; public Boolean usedSuggestion;
        public String title; public Id partId; public String lot; public Integer quantity;
        public Id accountId; public Id contactId;
        public Date occurrence; public Date aware; public Date reported;
        public String action; public String country;
        public List<Answer> answers;
    }

    // ---------------------------------------------------------------- the popup's lists

    @AuraEnabled(cacheable=true)
    public static Options options() {
        Options o = new Options();
        o.questions = questions();
        o.actions = picklist(compliancequest__SQX_Complaint__c.compliancequest__Requested_Action__c);
        o.countries = picklist(compliancequest__SQX_Complaint__c.compliancequest__Country_of_Origin__c);
        return o;
    }

    /** The active questions from the setup list Complaint Question, in their order. */
    public static List<Question> questions() {
        List<Question> out = new List<Question>();
        for (Complaint_Question__mdt q : [SELECT DeveloperName, Question__c, Order__c, Active__c FROM Complaint_Question__mdt ORDER BY Order__c, DeveloperName]) {
            if (q.Active__c != true || String.isBlank(q.Question__c)) { continue; }
            Question x = new Question();
            x.key = q.DeveloperName; x.text = q.Question__c; x.order = q.Order__c == null ? null : q.Order__c.intValue();
            out.add(x);
        }
        return out;
    }

    /** The account's contacts, for the Contact box (CQ needs the contact to belong to the account). */
    @AuraEnabled(cacheable=true)
    public static List<Option> contacts(Id accountId) {
        List<Option> out = new List<Option>();
        if (accountId == null) { return out; }
        for (Contact c : [SELECT Id, Name FROM Contact WHERE AccountId = :accountId WITH USER_MODE ORDER BY Name LIMIT 200]) {
            out.add(new Option(c.Id, c.Name));
        }
        return out;
    }

    static List<Option> picklist(Schema.SObjectField f) {
        List<Option> out = new List<Option>();
        for (Schema.PicklistEntry e : f.getDescribe().getPicklistValues()) {
            if (e.isActive()) { out.add(new Option(e.getValue(), e.getLabel())); }
        }
        return out;
    }

    // ---------------------------------------------------------------- possible duplicates

    /** Open complaints whose lot is written in the text (or is the lot CQ.AI found). Up to three, newest first. */
    @AuraEnabled(cacheable=true)
    public static List<Dup> duplicates(String text, String lot) {
        Set<String> tokens = lotTokens(text);
        if (String.isNotBlank(lot)) { tokens.add(lot.trim().toUpperCase()); }
        List<Dup> out = new List<Dup>();
        if (tokens.isEmpty()) { return out; }
        for (compliancequest__SQX_Complaint__c c : [SELECT Id, Name, compliancequest__Complaint_Title__c, compliancequest__Lot_Number__c,
                    compliancequest__SQX_Account__r.Name, compliancequest__Aware_Date__c
                FROM compliancequest__SQX_Complaint__c
                WHERE compliancequest__Lot_Number__c IN :tokens AND compliancequest__Status__c NOT IN :OPEN_EXCLUDED
                WITH USER_MODE ORDER BY CreatedDate DESC LIMIT 3]) {
            Dup d = new Dup();
            d.id = c.Id; d.name = c.Name; d.title = c.compliancequest__Complaint_Title__c; d.lot = c.compliancequest__Lot_Number__c;
            d.account = c.compliancequest__SQX_Account__r?.Name; d.aware = c.compliancequest__Aware_Date__c;
            out.add(d);
        }
        return out;
    }

    @TestVisible
    static Set<String> lotTokens(String text) {
        Set<String> out = new Set<String>();
        if (String.isBlank(text)) { return out; }
        Matcher m = Pattern.compile('\\b[A-Za-z0-9]{1,12}(?:-[A-Za-z0-9]{1,12}){1,4}\\b').matcher(text);
        while (m.find()) {
            String t = m.group();
            if (t.length() >= 4 && t.length() <= 80 && Pattern.matches('.*[0-9].*', t)) { out.add(t.toUpperCase()); }
        }
        return out;
    }

    // ---------------------------------------------------------------- step 2: CQ.AI fills in the complaint

    @AuraEnabled
    public static Fill fillIn(String text) {
        if (String.isBlank(text)) { throw new AuraHandledException('Say what happened first.'); }
        Fill f = new Fill();
        Map<String, String> v = new Map<String, String>();
        try { v = parse(extract(text)); f.cqai = !v.isEmpty(); } catch (Exception e) { v = new Map<String, String>(); }

        f.title = titleOf(v.get('TITLE'), text);
        f.quantity = toInt(v.get('UNITS AFFECTED'));

        // lot, and the part from the lot's own record
        String lot = v.get('LOT');
        Set<String> tokens = lotTokens(text);
        if (String.isBlank(lot) && !tokens.isEmpty()) {
            List<compliancequest__SQX_Lot_Info__c> known = [SELECT Name FROM compliancequest__SQX_Lot_Info__c WHERE Name IN :tokens WITH USER_MODE LIMIT 1];
            if (!known.isEmpty()) { lot = known[0].Name; }
        }
        if (String.isNotBlank(lot)) {
            f.lot = lot.trim().left(80);
            List<compliancequest__SQX_Lot_Info__c> li = [SELECT Name, compliancequest__Part_Number__c FROM compliancequest__SQX_Lot_Info__c WHERE Name = :f.lot WITH USER_MODE LIMIT 1];
            if (!li.isEmpty()) { f.lot = li[0].Name; setPart(f, partByNumber(li[0].compliancequest__Part_Number__c)); }
        }
        String partRaw = v.get('PART');
        if (f.partId == null && String.isNotBlank(partRaw)) { setPart(f, partByNumber(partRaw)); }
        if (f.partId == null && !tokens.isEmpty()) {
            List<compliancequest__SQX_Part__c> p = [SELECT Id, Name, compliancequest__Part_Number__c FROM compliancequest__SQX_Part__c
                WHERE compliancequest__Part_Number__c IN :tokens WITH USER_MODE LIMIT 1];
            if (!p.isEmpty()) { setPart(f, p[0]); }
        }
        if (f.partId == null && String.isNotBlank(partRaw)) { f.partTerm = partRaw.trim().left(40); }

        // the customer: an Account whose name matches, then that account's contact by name
        String customer = v.get('CUSTOMER');
        String billingCountry;
        if (String.isNotBlank(customer)) {
            String c = customer.trim();
            List<Account> a = [SELECT Id, Name, BillingCountry FROM Account WHERE Name = :c WITH USER_MODE LIMIT 2];
            if (a.size() != 1) {
                String pat = '%' + c.replace('%', '').replace('_', '\\_') + '%';
                a = [SELECT Id, Name, BillingCountry FROM Account WHERE Name LIKE :pat WITH USER_MODE LIMIT 2];
            }
            if (a.size() == 1) { f.accountId = a[0].Id; f.accountName = a[0].Name; billingCountry = a[0].BillingCountry; }
            else { f.customerTerm = c.left(80); }
        }
        if (f.accountId != null) {
            String person = v.get('CONTACT');
            List<Contact> cs = [SELECT Id, Name FROM Contact WHERE AccountId = :f.accountId WITH USER_MODE ORDER BY Name LIMIT 200];
            if (String.isNotBlank(person)) {
                for (Contact c : cs) { if (c.Name.equalsIgnoreCase(person.trim()) || c.Name.toLowerCase().contains(person.trim().toLowerCase())) { f.contactId = c.Id; f.contactName = c.Name; break; } }
            }
            if (f.contactId == null && cs.size() == 1) { f.contactId = cs[0].Id; f.contactName = cs[0].Name; }
        }

        // the dates, in CQ's order (occurrence, then aware, then reported), none in the future
        Date today = Date.today();
        f.reported = today;
        f.aware = toDate(v.get('AWARE DATE'));
        f.occurrence = toDate(v.get('OCCURRENCE DATE'));
        if (f.aware == null || f.aware > today) { f.aware = today; }
        if (f.occurrence == null || f.occurrence > f.aware) { f.occurrence = f.aware; }

        f.action = matchOption(v.get('REQUESTED ACTION'), picklist(compliancequest__SQX_Complaint__c.compliancequest__Requested_Action__c));
        List<Option> countries = picklist(compliancequest__SQX_Complaint__c.compliancequest__Country_of_Origin__c);
        f.country = country(v.get('COUNTRY'), countries);
        if (f.country == null) { f.country = country(billingCountry, countries); }
        return f;
    }

    // ---------------------------------------------------------------- Create and Merge

    @AuraEnabled
    public static Created create(String reportJson) {
        Report r = (Report) JSON.deserialize(reportJson, Report.class);
        if (r == null || String.isBlank(r.description)) { throw new AuraHandledException('Say what happened first.'); }

        // every active question is answered before Create (the screen checks too)
        List<Question> qs = questions();
        Map<String, Answer> given = new Map<String, Answer>();
        if (r.answers != null) { for (Answer a : r.answers) { if (a != null && a.key != null && ANSWERS.contains(a.answer)) { given.put(a.key, a); } } }
        for (Question q : qs) { if (!given.containsKey(q.key)) { throw new AuraHandledException('Answer every question first.'); } }
        if (String.isBlank(r.country)) { throw new AuraHandledException('Pick the country of origin.'); }
        if (r.contactId != null && r.accountId == null) { throw new AuraHandledException('Pick the account for this contact.'); }

        compliancequest__SQX_Complaint__c c = new compliancequest__SQX_Complaint__c(
            compliancequest__Complaint_Title__c = String.isBlank(r.title) ? titleOf(null, r.description) : r.title.trim().left(255),
            compliancequest__Description__c = r.description.trim(),
            compliancequest__Description_As_Reported__c = String.isBlank(r.asReported) ? r.description.trim() : r.asReported.trim(),
            compliancequest__SQX_Part__c = r.partId,
            compliancequest__Lot_Number__c = String.isBlank(r.lot) ? null : r.lot.trim().left(80),
            compliancequest__Complaint_Quantity__c = r.quantity,
            compliancequest__SQX_Account__c = r.accountId,
            compliancequest__SQX_External_Contact__c = r.contactId,
            compliancequest__Occurrence_Date__c = r.occurrence,
            compliancequest__Aware_Date__c = r.aware,
            compliancequest__Reported_Date__c = r.reported == null ? Date.today() : r.reported,
            compliancequest__Country_of_Origin__c = r.country,
            compliancequest__Resolution__c = 'Complaint');
        if (String.isNotBlank(r.action)) { c.compliancequest__Requested_Action__c = r.action; }

        Savepoint sp = Database.setSavepoint();
        try {
            insert as user c;
            List<Complaint_Question_Answer__c> rows = new List<Complaint_Question_Answer__c>();
            for (Question q : qs) {
                rows.add(new Complaint_Question_Answer__c(Complaint__c = c.Id, Question__c = q.text.left(255), Order__c = q.order,
                    Answer__c = given.get(q.key).answer, Source__c = 'Person', Answered_By__c = UserInfo.getUserId(), Answered_On__c = Datetime.now()));
            }
            if (!rows.isEmpty()) { insert as user rows; }
            // CQ clears the description when a complaint is created (seen 7 Dec 2026 on COM-0000000037): put it back
            update as user new compliancequest__SQX_Complaint__c(Id = c.Id, compliancequest__Description__c = c.compliancequest__Description__c,
                compliancequest__Description_As_Reported__c = c.compliancequest__Description_As_Reported__c);
        } catch (Exception e) {
            Database.rollback(sp);
            throw new AuraHandledException('The complaint was not created: ' + CqSave.why(e));
        }
        Created out = new Created();
        // CQ's Submit: to Triage, with its steps and its complaint queue. A refusal leaves the complaint in Draft.
        Savepoint beforeSubmit = Database.setSavepoint();
        try {
            update as user new compliancequest__SQX_Complaint__c(Id = c.Id, compliancequest__Activity_Code__c = 'submit');
        } catch (Exception e) {
            Database.rollback(beforeSubmit);
            out.warnings.add('It was saved in Draft, not sent to Triage: ' + CqSave.why(e) + ' Open it to fill that in and submit it.');
        }
        compliancequest__SQX_Complaint__c saved = [SELECT Name, compliancequest__Complaint_Title__c, compliancequest__Record_Stage__c FROM compliancequest__SQX_Complaint__c WHERE Id = :c.Id];
        out.id = c.Id; out.name = saved.Name; out.title = saved.compliancequest__Complaint_Title__c; out.stage = saved.compliancequest__Record_Stage__c;
        return out;
    }

    /** Adds the report to an existing complaint instead: a post on its feed and, when a person owns it, a task for them. */
    @AuraEnabled
    public static Created addToExisting(Id complaintId, String text) {
        if (complaintId == null || String.isBlank(text)) { throw new AuraHandledException('Nothing to add.'); }
        compliancequest__SQX_Complaint__c c = [SELECT Id, Name, OwnerId, compliancequest__Complaint_Title__c FROM compliancequest__SQX_Complaint__c WHERE Id = :complaintId WITH USER_MODE];
        String who = UserInfo.getName();
        String body = 'Another report added by ' + who + ' in CQ.AI Report a Complaint:\n\n' + text.trim();
        Created out = new Created();
        out.id = c.Id; out.name = c.Name; out.title = c.compliancequest__Complaint_Title__c;
        try {
            insert as user new FeedItem(ParentId = c.Id, Body = body.left(10000), Type = 'TextPost');
        } catch (Exception e) {
            try {
                ContentNote n = new ContentNote(Title = ('Report added by ' + who).left(255), Content = Blob.valueOf('<p>' + body.escapeHtml4().replace('\n', '<br>') + '</p>'));
                insert as user n;
                insert as user new ContentDocumentLink(ContentDocumentId = n.Id, LinkedEntityId = c.Id, ShareType = 'V');
            } catch (Exception e2) {
                throw new AuraHandledException('The report was not added: ' + CqSave.why(e2));
            }
        }
        if (String.valueOf(c.OwnerId).startsWith('005') && c.OwnerId != UserInfo.getUserId()) {
            try {
                insert as user new Task(OwnerId = c.OwnerId, WhatId = c.Id, Subject = ('Review a report added to ' + c.Name).left(255),
                    Description = body.left(32000), Status = 'Not Started', Priority = 'Normal', ActivityDate = Date.today());
            } catch (Exception e) {
                out.warnings.add('The owner was not given a task: ' + CqSave.why(e));
            }
        }
        return out;
    }

    // ---------------------------------------------------------------- helpers

    static void setPart(Fill f, compliancequest__SQX_Part__c p) {
        if (p == null) { return; }
        f.partId = p.Id; f.partNumber = p.compliancequest__Part_Number__c; f.partName = p.Name; f.partTerm = null;
    }

    static compliancequest__SQX_Part__c partByNumber(String num) {
        if (String.isBlank(num)) { return null; }
        List<compliancequest__SQX_Part__c> p = [SELECT Id, Name, compliancequest__Part_Number__c FROM compliancequest__SQX_Part__c
            WHERE compliancequest__Part_Number__c = :num.trim() WITH USER_MODE LIMIT 1];
        return p.isEmpty() ? null : p[0];
    }

    @TestVisible
    static String titleOf(String t, String description) {
        String s = String.isBlank(t) ? '' : t.normalizeSpace();
        if (s == '' && String.isNotBlank(description)) {
            s = description.normalizeSpace().replace('@', '');
            Integer dot = s.indexOf('. ');
            if (dot > 0) { s = s.left(dot); }
        }
        s = s.removeEnd('.').trim();
        if (s.length() > 80) { s = s.left(80); Integer sp = s.lastIndexOf(' '); if (sp > 40) { s = s.left(sp); } }
        return s == '' ? null : s.substring(0, 1).toUpperCase() + s.substring(1);
    }

    static Integer toInt(String raw) {
        if (String.isBlank(raw)) { return null; }
        Matcher m = Pattern.compile('[0-9]+').matcher(raw);
        if (!m.find()) { return null; }
        try { Integer n = Integer.valueOf(m.group()); return n > 0 ? n : null; } catch (Exception e) { return null; }
    }

    @TestVisible
    static Date toDate(String raw) {
        if (String.isBlank(raw)) { return null; }
        String s = raw.trim();
        Matcher iso = Pattern.compile('([0-9]{4})-([0-9]{1,2})-([0-9]{1,2})').matcher(s);
        if (iso.find()) {
            try { return Date.newInstance(Integer.valueOf(iso.group(1)), Integer.valueOf(iso.group(2)), Integer.valueOf(iso.group(3))); } catch (Exception e) { return null; }
        }
        Matcher us = Pattern.compile('([0-9]{1,2})/([0-9]{1,2})/([0-9]{4})').matcher(s);
        if (us.find()) {
            try { return Date.newInstance(Integer.valueOf(us.group(3)), Integer.valueOf(us.group(1)), Integer.valueOf(us.group(2))); } catch (Exception e) { return null; }
        }
        return null;
    }

    /** The picklist value whose label or value shares a word with what CQ.AI read (Replacement for "a replacement and a credit"). */
    @TestVisible
    static String matchOption(String raw, List<Option> opts) {
        if (String.isBlank(raw) || opts == null) { return null; }
        String low = raw.toLowerCase();
        for (Option o : opts) { if (low.contains(o.label.toLowerCase()) || low.contains(o.value.toLowerCase())) { return o.value; } }
        for (Option o : opts) {
            for (String w : o.label.toLowerCase().split('[^a-z]+')) {
                if (w.length() >= 5 && low.contains(w.left(w.length() - 2))) { return o.value; }
            }
        }
        return null;
    }

    @TestVisible
    static String country(String raw, List<Option> opts) {
        if (String.isBlank(raw) || opts == null) { return null; }
        String s = raw.trim().toLowerCase().replace('.', '');
        Map<String, String> alias = new Map<String, String>{ 'usa' => 'us', 'united states of america' => 'united states', 'america' => 'united states', 'uk' => 'united kingdom', 'great britain' => 'united kingdom' };
        if (alias.containsKey(s)) { s = alias.get(s); }
        for (Option o : opts) { if (o.value.toLowerCase() == s || o.label.toLowerCase() == s) { return o.value; } }
        for (Option o : opts) { if (o.label.toLowerCase().startsWith(s) && s.length() >= 4) { return o.value; } }
        return null;
    }

    static Map<String, String> parse(String raw) {
        Map<String, String> out = new Map<String, String>();
        if (String.isBlank(raw)) { return out; }
        Integer a = raw.indexOf('{');
        Integer b = raw.lastIndexOf('}');
        if (a < 0 || b < a) { return out; }
        Object top;
        try { top = JSON.deserializeUntyped(raw.substring(a, b + 1)); } catch (Exception e) { return out; }
        if (!(top instanceof Map<String, Object>)) { return out; }
        Map<String, Object> m = (Map<String, Object>) top;
        for (String k : m.keySet()) {
            Object v = m.get(k);
            Object val = v instanceof Map<String, Object> ? ((Map<String, Object>) v).get('value') : v;
            String s = val == null ? null : String.valueOf(val).trim();
            if (String.isBlank(s) || s == 'null') { continue; }
            String key = k.toUpperCase().replace('_', ' ').trim();
            Integer p = key.indexOf('(');
            if (p > 0) { key = key.substring(0, p).trim(); }
            if (key.endsWith('TITLE')) { key = 'TITLE'; }
            out.put(key, s);
        }
        return out;
    }

    // CQ's Entity Extraction prompt (CQ.AI extension), called by name so this class installs in an org without generative AI.
    static String extract(String text) {
        if (Test.isRunningTest()) { return mockFill; }
        Invocable.Action a = Invocable.Action.createCustomAction('generatePromptResponse', 'cqext__CQSS_Entity_Extraction_Prompt');
        a.setInvocationParameter('Input:Description', text);
        a.setInvocationParameter('Input:Entities', ENTITIES);
        a.setInvocationParameter('Input:Date_Entities', String.valueOf(Date.today()));
        a.setInvocationParameter('Input:Reason_Required', 'false');
        Invocable.Action.Result res = a.invoke()[0];
        if (!res.isSuccess()) { throw new CalloutException(String.valueOf(res.getErrors())); }
        Object out = res.getOutputParameters().get('promptResponse');
        return out == null ? null : String.valueOf(out);
    }
}
