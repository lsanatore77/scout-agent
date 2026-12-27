/**
 * CqQualityScore: the CQ.AI Record Quality score for a Complaint (Lou, 17 Dec 2026).
 *
 * Same pattern as PhrQmsRelevance: named checks, each with a weight, a result and a reason.
 *   - The checks for a record kind and stage are Quality_Check__mdt rows. An admin changes a Weight or
 *     turns a check off there; the check itself is matched in code by the row's API name.
 *   - Rule checks are all or nothing. CQ.AI checks give Meets (100%), Partly (70%) or Missing (0%) of
 *     the weight. CQ.AI only picks the level and says why; it never gives a number.
 *   - Score = points earned / points of the checks that apply x 100. A check that does not apply
 *     (for example no other complaint on the same lot) is left out of both.
 *   - Band: Strong 85 and up, Good 70 to 84, Needs work under 70.
 * Each time the score or its failed checks change, a Quality_Score__c row is saved, so scores can be
 * rolled up later by manufacturing site, manufactured date, owner or product. Compare like stages only.
 *
 * CQ.AI checks run the Prompt Builder template CQAI_Complaint_Quality_Check when it exists, and only when
 * the wording changed since the last score. Without it they are judged by keywords and say so.
 */
public with sharing class CqQualityScore {

    public static final String KIND_COMPLAINT = 'Complaint';
    public static final String STAGE_TRIAGE = 'Triage';
    public static final String PASS = 'Pass', PARTLY = 'Partly', FIX = 'Fix', NA = 'N/A';
    public static final String BY_RULE = 'Rule', BY_AI = 'CQ.AI', BY_KEYWORDS = 'Keywords';

    @TestVisible static final String TEMPLATE_NAME = 'CQAI_Complaint_Quality_Check';
    @TestVisible static final String INPUT_NAME = 'Input:Complaint_Text';
    @TestVisible static String mockAi;              // tests: the template's answer; null = no template
    static final Decimal PARTLY_SHARE = 0.7;

    public class Check {
        @AuraEnabled public String key;
        @AuraEnabled public String label;
        @AuraEnabled public String method;      // Rule, CQ.AI or Keywords (CQ.AI was not available)
        @AuraEnabled public String result;      // Pass, Partly, Fix or N/A
        @AuraEnabled public Decimal weight;
        @AuraEnabled public Decimal earned;
        @AuraEnabled public String observation;
        @AuraEnabled public String fix;
        @AuraEnabled public String action;      // what the fix link does: edit, decide (or null)
    }

    public class Score {
        @AuraEnabled public String recordKind;
        @AuraEnabled public String stage;
        @AuraEnabled public Integer score;
        @AuraEnabled public String band;
        @AuraEnabled public Integer fixes = 0;
        @AuraEnabled public Decimal earned = 0;
        @AuraEnabled public Decimal possible = 0;
        @AuraEnabled public String summary;
        @AuraEnabled public Datetime scoredOn;
        @AuraEnabled public List<Check> checks = new List<Check>();
    }

    /** A check row: from Quality_Check__mdt, or the built-in defaults when none are set up. */
    public class Def {
        public String key; public String label; public String method; public Decimal weight;
        public Def(String key, String label, String method, Decimal weight) { this.key = key; this.label = label; this.method = method; this.weight = weight; }
    }

    // ---------------------------------------------------------------- entry point

    /** The complaint's triage score. Saves a Quality Score row when the score or its fixes changed. */
    @AuraEnabled
    public static Score complaint(Id recordId) {
        compliancequest__SQX_Complaint__c c = [SELECT Id, Name, compliancequest__Complaint_Title__c, compliancequest__Description__c,
                compliancequest__SQX_Part__c, compliancequest__SQX_Part__r.Name, compliancequest__Lot_Number__c,
                compliancequest__Occurrence_Date__c, compliancequest__Aware_Date__c, compliancequest__Reported_Date__c,
                compliancequest__Complaint_Quantity__c, compliancequest__Requested_Action__c, compliancequest__Country_of_Origin__c,
                compliancequest__SQX_External_Contact__c, compliancequest__Resolution__c, compliancequest__Status__c,
                compliancequest__Manufacturing_Date__c
            FROM compliancequest__SQX_Complaint__c WHERE Id = :recordId];
        CqMfgLocation.Made madeInfo = CqMfgLocation.load(recordId);   // the complaint's, else the lot's
        mfgLocationOn = madeInfo.locationAvailable;
        mfgLocationName = madeInfo.whereName;
        lotMade = madeInfo.whenFromLot ? madeInfo.whenMade : null;
        List<String> answers = new List<String>();
        for (Complaint_Question_Answer__c a : [SELECT Question__c, Answer__c FROM Complaint_Question_Answer__c
                                               WHERE Complaint__c = :recordId ORDER BY Order__c]) {
            if (String.isNotBlank(a.Answer__c)) { answers.add(a.Question__c + ': ' + a.Answer__c); }
        }
        List<String> sameLot = new List<String>();
        if (c.compliancequest__SQX_Part__c != null && String.isNotBlank(c.compliancequest__Lot_Number__c)) {
            for (compliancequest__SQX_Complaint__c o : [SELECT Name FROM compliancequest__SQX_Complaint__c
                    WHERE Id != :recordId AND compliancequest__SQX_Part__c = :c.compliancequest__SQX_Part__c
                      AND compliancequest__Lot_Number__c = :c.compliancequest__Lot_Number__c AND compliancequest__Status__c != 'Void'
                    ORDER BY CreatedDate DESC LIMIT 5]) {
                sameLot.add(o.Name);
            }
        }
        Quality_Score__c last = latest(recordId, STAGE_TRIAGE);
        String text = judgedText(c, answers);
        String key = keyOf(text);
        Map<String, Check> priorAi = (last != null && last.Text_Key__c == key) ? aiChecksOf(last.Checks__c) : new Map<String, Check>();

        Score s = evaluate(c, answers, sameLot, defs(KIND_COMPLAINT, STAGE_TRIAGE), priorAi, text);
        save(c, s, last, key);
        return s;
    }

    // ---------------------------------------------------------------- the checks

    /** Works out every check and the score. Reads nothing from the database except through the CQ.AI template. */
    @TestVisible
    static Score evaluate(compliancequest__SQX_Complaint__c c, List<String> answers, List<String> sameLot,
                          List<Def> defs, Map<String, Check> priorAi, String text) {
        Score s = new Score();
        s.recordKind = KIND_COMPLAINT; s.stage = STAGE_TRIAGE; s.scoredOn = Datetime.now();
        Map<String, Check> ai = null;   // CQ.AI's answers, asked at most once
        for (Def d : defs) {
            Check k = new Check();
            k.key = d.key; k.label = d.label; k.weight = d.weight == null ? 0 : d.weight; k.method = BY_RULE;
            if (d.key.endsWith('_Required')) { required(c, k); }
            else if (d.key.endsWith('_Traceable')) { traceable(c, k); }
            else if (d.key.endsWith('_Dates')) { dates(c, k); }
            else if (d.key.endsWith('_Contact')) { contact(c, k); }
            else if (d.key.endsWith('_Same_Lot')) { sameLotDecided(c, sameLot, k); }
            else if (d.key.endsWith('_Made')) { made(c, k); }
            else if (d.key.endsWith('_Description') || d.key.endsWith('_Patient')) {
                String part = d.key.endsWith('_Description') ? 'description' : 'patient';
                Check prior = priorAi.get(part);
                if (prior != null) { copyJudgement(prior, k); }
                else {
                    if (ai == null) { ai = askAi(text); }
                    if (ai.containsKey(part)) { copyJudgement(ai.get(part), k); }
                    else if (part == 'description') { describeByKeywords(c, k); }
                    else { patientByKeywords(c, answers, k); }
                }
            } else { continue; }   // a row whose check is not in this version of the code
            s.checks.add(k);
        }
        tally(s);
        return s;
    }

    static void required(compliancequest__SQX_Complaint__c c, Check k) {
        CqComplaintTriage.Triage t = new CqComplaintTriage.Triage();
        CqComplaintTriage.gaps(c, t);
        if (t.gaps.isEmpty()) { pass(k, 'All fields Finish Triage needs are filled in.'); }
        else { fail(k, 'Missing: ' + String.join(t.gaps, ', ') + '.', 'Fill them in under CQ Still Needs.', null); }
    }

    static void traceable(compliancequest__SQX_Complaint__c c, Check k) {
        Boolean part = c.compliancequest__SQX_Part__c != null, lot = String.isNotBlank(c.compliancequest__Lot_Number__c);
        if (part && lot) { pass(k, 'Part ' + partName(c) + ' and lot ' + c.compliancequest__Lot_Number__c + ' are on the complaint.'); }
        else if (part) { fail(k, 'Part ' + partName(c) + ' is set but there is no lot or serial number.', 'Ask the customer for the lot or serial number so the units can be traced.', 'edit'); }
        else { fail(k, 'No part on the complaint.', 'Add the part, and the lot or serial number if known.', 'edit'); }
    }

    static void dates(compliancequest__SQX_Complaint__c c, Check k) {
        Date occ = c.compliancequest__Occurrence_Date__c, aware = c.compliancequest__Aware_Date__c, rep = c.compliancequest__Reported_Date__c;
        if (occ == null || aware == null) { na(k, 'Occurrence and aware dates are not both filled in yet.'); return; }
        List<String> wrong = new List<String>();
        Date today = Date.today();
        if (occ > aware) { wrong.add('it occurred after you became aware of it'); }
        if (rep != null && occ > rep) { wrong.add('it occurred after it was reported'); }
        if (occ > today || aware > today || (rep != null && rep > today)) { wrong.add('a date is in the future'); }
        if (wrong.isEmpty()) {
            pass(k, 'Occurred ' + fmt(occ) + ', aware ' + fmt(aware) + (rep == null ? '' : ', reported ' + fmt(rep)) + '.');
        } else {
            fail(k, 'The dates do not line up: ' + String.join(wrong, '; ') + '.', 'Check the occurrence, aware and reported dates.', 'edit');
        }
    }

    /** Is the Manufacturing Location there (only where the Site Scorecard is installed); where and when it was made, from
     *  the complaint or else its lot. Set by complaint(). */
    @TestVisible static Boolean mfgLocationOn = false;
    @TestVisible static String mfgLocationName;
    @TestVisible static Date lotMade;

    /** Where and when it was made (Lou, 26 Dec 2026): read only on the complaint; recorded on the lot's batch record. */
    static void made(compliancequest__SQX_Complaint__c c, Check k) {
        Date d = c.compliancequest__Manufacturing_Date__c != null ? c.compliancequest__Manufacturing_Date__c : lotMade;
        Boolean locOk = !mfgLocationOn || String.isNotBlank(mfgLocationName);
        if (d != null && locOk) {
            pass(k, 'Made ' + (mfgLocationOn ? 'at ' + mfgLocationName + ' ' : '') + 'on ' + fmt(d) + '.');
            return;
        }
        List<String> missing = new List<String>();
        if (mfgLocationOn && !locOk) { missing.add('manufacturing location'); }
        if (d == null) { missing.add('manufactured date'); }
        fail(k, 'No ' + String.join(missing, ' or ') + ' recorded for this complaint or its lot.', 'Record it on the lot\'s batch record, so the complaint shows it.', null);
    }

    static void contact(compliancequest__SQX_Complaint__c c, Check k) {
        if (c.compliancequest__SQX_External_Contact__c != null) { pass(k, 'A contact is on the complaint.'); }
        else { fail(k, 'No contact person is on the complaint.', 'Add the person who reported it, so the investigator can follow up.', 'edit'); }
    }

    static void sameLotDecided(compliancequest__SQX_Complaint__c c, List<String> sameLot, Check k) {
        if (sameLot == null || sameLot.isEmpty()) { na(k, 'No other complaint on this part and lot.'); return; }
        String names = String.join(sameLot, ', ');
        if (String.isNotBlank(c.compliancequest__Resolution__c)) {
            pass(k, sameLot.size() + ' other complaint' + (sameLot.size() == 1 ? '' : 's') + ' on this lot (' + names + '); decided: ' + c.compliancequest__Resolution__c + '.');
        } else {
            fail(k, sameLot.size() + ' other complaint' + (sameLot.size() == 1 ? ' shares' : 's share') + ' this lot: ' + names + '.',
                 'Decide whether this is a duplicate of one of them.', 'decide');
        }
    }

    // ---------------------------------------------------------------- CQ.AI checks: keywords when CQ.AI is not available

    static final List<String> FAILURE_WORDS = new List<String>{ 'fail', 'did not', 'didn\'t', 'does not', 'not work', 'crack', 'leak', 'break',
        'broke', 'burst', 'deflat', 'damag', 'missing', 'error', 'alarm', 'stuck', 'wrong', 'contamin', 'defect', 'loose', 'bent', 'torn', 'jam' };
    static final List<String> CONTEXT_WORDS = new List<String>{ 'during', 'after', 'before', 'when', 'while', 'procedure', 'use', 'inflat',
        'replaced', 'withdrawn', 'removed', 'returned', 'surgery', 'install', 'operat', 'patient', 'opened', 'insert' };
    static final List<String> IMPACT_WORDS = new List<String>{ 'injur', 'harm', 'hurt', 'death', 'died', 'adverse', 'no patient', 'no impact',
        'no effect on the patient', 'hospitali', 'medical intervention' };

    static void describeByKeywords(compliancequest__SQX_Complaint__c c, Check k) {
        k.method = BY_KEYWORDS;
        String d = c.compliancequest__Description__c == null ? '' : c.compliancequest__Description__c.toLowerCase();
        Boolean failure = hasAny(d, FAILURE_WORDS), context = hasAny(d, CONTEXT_WORDS);
        if (String.isBlank(d)) { fail(k, 'There is no description.', 'Describe what failed and what was happening at the time.', 'edit'); }
        else if (failure && context && d.length() >= 60) { pass(k, 'Says what failed and what was happening at the time.'); }
        else if (failure || d.length() >= 60) {
            partly(k, failure ? 'Says what failed, but not when or how the product was being used.' : 'Does not clearly say what failed.',
                   failure ? 'Add when it happened and what the product was being used for.' : 'Add what failed or did not work.', 'edit');
        } else { fail(k, 'Too short to tell what happened.', 'Describe what failed and what was happening at the time.', 'edit'); }
    }

    static void patientByKeywords(compliancequest__SQX_Complaint__c c, List<String> answers, Check k) {
        for (String a : answers) {
            if (a.toLowerCase().contains('hurt') || a.toLowerCase().contains('injur')) { k.method = BY_RULE; pass(k, 'Answered "' + a + '".'); return; }
        }
        k.method = BY_KEYWORDS;
        String d = ((c.compliancequest__Complaint_Title__c == null ? '' : c.compliancequest__Complaint_Title__c) + ' '
                   + (c.compliancequest__Description__c == null ? '' : c.compliancequest__Description__c)).toLowerCase();
        if (hasAny(d, IMPACT_WORDS)) { pass(k, 'The description says what happened to the patient or user.'); }
        else { fail(k, 'Does not say whether anyone was hurt.', 'Add whether the patient or user was harmed, even if no one was.', 'edit'); }
    }

    // ---------------------------------------------------------------- CQ.AI

    /** CQ.AI's judgement of the two wording checks, keyed description and patient. Empty when CQ.AI is not available. */
    @TestVisible
    static Map<String, Check> askAi(String text) {
        Map<String, Check> out = new Map<String, Check>();
        String answer;
        try {
            if (Test.isRunningTest()) { answer = mockAi; }
            else {
                ConnectApi.WrappedValue v = new ConnectApi.WrappedValue();
                v.value = text;
                ConnectApi.EinsteinPromptTemplateGenerationsInput input = new ConnectApi.EinsteinPromptTemplateGenerationsInput();
                input.isPreview = false;
                input.inputParams = new Map<String, ConnectApi.WrappedValue>{ INPUT_NAME => v };
                input.additionalConfig = new ConnectApi.EinsteinLlmAdditionalConfigInput();
                input.additionalConfig.applicationName = 'PromptBuilderPreview';
                ConnectApi.EinsteinPromptTemplateGenerationsRepresentation r =
                    ConnectApi.EinsteinLLM.generateMessagesForPromptTemplate(TEMPLATE_NAME, input);
                if (r.generations != null && !r.generations.isEmpty()) { answer = r.generations[0].text; }
            }
        } catch (Exception e) { answer = null; }   // no template, no Einstein, or an error: keywords instead
        if (String.isBlank(answer) || !answer.contains('{') || !answer.contains('}')) { return out; }
        try {
            Map<String, Object> m = (Map<String, Object>) JSON.deserializeUntyped(answer.substring(answer.indexOf('{'), answer.lastIndexOf('}') + 1));
            for (String part : new List<String>{ 'description', 'patient' }) {
                Map<String, Object> p = (Map<String, Object>) m.get(part);
                if (p == null) { continue; }
                String level = String.valueOf(p.get('level'));
                Check k = new Check(); k.method = BY_AI; k.weight = 0;
                String obs = clip(p.get('observation')), fixText = clip(p.get('fix'));
                if (level == 'Meets') { pass(k, obs); }
                else if (level == 'Partly') { partly(k, obs, fixText, 'edit'); }
                else if (level == 'Missing') { fail(k, obs, fixText, 'edit'); }
                else { continue; }
                k.method = BY_AI;
                out.put(part, k);
            }
        } catch (Exception e) { out.clear(); }
        return out;
    }

    /** What CQ.AI judges: the title, the description and the reportability answers. */
    @TestVisible
    static String judgedText(compliancequest__SQX_Complaint__c c, List<String> answers) {
        return 'Title: ' + (c.compliancequest__Complaint_Title__c == null ? '' : c.compliancequest__Complaint_Title__c)
            + '\nDescription: ' + (c.compliancequest__Description__c == null ? '' : c.compliancequest__Description__c)
            + (answers.isEmpty() ? '' : '\nAnswers: ' + String.join(answers, '; '));
    }

    static String keyOf(String text) { return EncodingUtil.convertToHex(Crypto.generateDigest('SHA-256', Blob.valueOf(text))); }

    /** CQ.AI's judgements saved with the last score, reused while the wording is unchanged. */
    static Map<String, Check> aiChecksOf(String json) {
        Map<String, Check> out = new Map<String, Check>();
        if (String.isBlank(json)) { return out; }
        try {
            for (Check k : (List<Check>) System.JSON.deserialize(json, List<Check>.class)) {
                if (k.method != BY_AI || k.key == null) { continue; }
                if (k.key.endsWith('_Description')) { out.put('description', k); }
                else if (k.key.endsWith('_Patient')) { out.put('patient', k); }
            }
        } catch (Exception e) { out.clear(); }
        return out;
    }

    static void copyJudgement(Check src, Check k) {
        k.method = src.method; k.result = src.result; k.observation = src.observation; k.fix = src.fix; k.action = src.action;
    }

    // ---------------------------------------------------------------- score, band and saving

    @TestVisible
    static void tally(Score s) {
        for (Check k : s.checks) {
            if (k.result == NA) { k.earned = 0; continue; }
            Decimal share = k.result == PASS ? 1 : (k.result == PARTLY ? PARTLY_SHARE : 0);
            k.earned = (k.weight * share).setScale(1);
            s.possible += k.weight; s.earned += k.earned;
            if (k.result != PASS) { s.fixes++; }
        }
        s.score = s.possible == 0 ? 100 : Integer.valueOf((s.earned / s.possible * 100).round(System.RoundingMode.HALF_UP));
        s.band = bandOf(s.score);
        Boolean fieldsDone = true;
        for (Check k : s.checks) { if (k.key.endsWith('_Required') && k.result != PASS) { fieldsDone = false; } }
        s.summary = (fieldsDone ? 'Everything CQ needs is filled in.' : 'CQ still needs some fields.')
            + (s.fixes == 0 ? ' Nothing else to fix.' : ' ' + s.fixes + (s.fixes == 1 ? ' fix' : ' fixes') + ' would make it stronger.');
    }

    public static String bandOf(Integer score) { return score >= 85 ? 'Strong' : (score >= 70 ? 'Good' : 'Needs work'); }

    static Quality_Score__c latest(Id recordId, String stage) {
        List<Quality_Score__c> rows = [SELECT Id, Score__c, Failed_Checks__c, Checks__c, Text_Key__c FROM Quality_Score__c
                                       WHERE Record_Id__c = :String.valueOf(recordId) AND Stage__c = :stage
                                       ORDER BY Scored_On__c DESC, CreatedDate DESC LIMIT 1];
        return rows.isEmpty() ? null : rows[0];
    }

    /** One row per change: a new score or a different set of fixes. A user who cannot save still sees the score. */
    static void save(compliancequest__SQX_Complaint__c c, Score s, Quality_Score__c last, String key) {
        String failed = failedLines(s);
        if (last != null && last.Score__c == s.score && norm(last.Failed_Checks__c) == norm(failed) && last.Text_Key__c == key) { return; }
        Quality_Score__c row = new Quality_Score__c(Complaint__c = c.Id, Record_Id__c = c.Id, Record_Name__c = c.Name,
            Record_Kind__c = s.recordKind, Stage__c = s.stage, Score__c = s.score, Band__c = s.band, Points_Earned__c = s.earned,
            Points_Possible__c = s.possible, Fixes__c = s.fixes, Failed_Checks__c = failed, Checks__c = JSON.serialize(s.checks),
            Scored_On__c = s.scoredOn, Text_Key__c = key);
        Database.insert(row, false);
    }

    @TestVisible
    static String failedLines(Score s) {
        List<String> lines = new List<String>();
        for (Check k : s.checks) { if (k.result == FIX || k.result == PARTLY) { lines.add(k.label + ': ' + k.observation); } }
        return String.join(lines, '\n');
    }

    /** The checks for a record kind and stage, in order. Built-in defaults if none are set up. */
    @TestVisible
    static List<Def> defs(String kind, String stage) {
        List<Def> out = new List<Def>();
        for (Quality_Check__mdt q : [SELECT DeveloperName, MasterLabel, Method__c, Weight__c FROM Quality_Check__mdt
                                     WHERE Record_Kind__c = :kind AND Stage__c = :stage AND Active__c = true ORDER BY Order__c]) {
            out.add(new Def(q.DeveloperName, q.MasterLabel, q.Method__c, q.Weight__c));
        }
        if (out.isEmpty() && kind == KIND_COMPLAINT && stage == STAGE_TRIAGE) { out = defaults(); }
        return out;
    }

    @TestVisible
    static List<Def> defaults() {
        return new List<Def>{
            new Def('Complaint_Triage_Required', 'Required triage fields filled in', BY_RULE, 25),
            new Def('Complaint_Triage_Description', 'Description says what failed and how', BY_AI, 20),
            new Def('Complaint_Triage_Traceable', 'Part and lot traceable', BY_RULE, 15),
            new Def('Complaint_Triage_Patient', 'Patient impact stated', BY_AI, 10),
            new Def('Complaint_Triage_Dates', 'Dates in order', BY_RULE, 10),
            new Def('Complaint_Triage_Contact', 'Contact to follow up with', BY_RULE, 10),
            new Def('Complaint_Triage_Same_Lot', 'Same-lot complaints decided', BY_RULE, 10),
            new Def('Complaint_Triage_Made', 'Where and when it was made', BY_RULE, 10)
        };
    }

    // ---------------------------------------------------------------- helpers

    static void pass(Check k, String obs) { k.result = PASS; k.observation = obs; k.fix = null; k.action = null; }
    static void partly(Check k, String obs, String fixText, String action) { k.result = PARTLY; k.observation = obs; k.fix = fixText; k.action = action; }
    static void fail(Check k, String obs, String fixText, String action) { k.result = FIX; k.observation = obs; k.fix = fixText; k.action = action; }
    static void na(Check k, String obs) { k.result = NA; k.observation = obs; k.fix = null; k.action = null; }

    static String norm(String s) { return s == null ? '' : s.replace('\r', '').trim(); }
    static Boolean hasAny(String s, List<String> words) { for (String w : words) { if (s.contains(w)) { return true; } } return false; }
    static String partName(compliancequest__SQX_Complaint__c c) { return c.compliancequest__SQX_Part__r?.Name == null ? '' : c.compliancequest__SQX_Part__r.Name; }
    static String fmt(Date d) { return Datetime.newInstance(d, Time.newInstance(12, 0, 0, 0)).format('MMM d, yyyy'); }
    static String clip(Object o) { String s = o == null ? '' : String.valueOf(o).trim(); return s.abbreviate(400); }
}
