/**
 * The audit report as a PDF (Lou, 29 Dec 2026: "a little more better looking"), for the page CqAuditReportPdf. It reads one
 * Audit Report (id) and shows its audit: the score and findings at a glance, the details, the executive summary, the scope,
 * the meetings, each finding as it was settled, and the checklist. The Report workspace previews it, and attaches it to the
 * report when it is submitted for approval (CqAuditReport.submitReport), so the approver reads what is being approved.
 */
public with sharing class CqAuditReportPdf {

    public class Fact {
        public String label { get; set; }
        public String value { get; set; }
        public Fact(String label, String value) { this.label = label; this.value = String.isBlank(value) ? '–' : value; }
    }
    /** Two facts side by side: a PDF row has four cells. */
    public class FactRow {
        public Fact first { get; set; }
        public Fact second { get; set; }
        public FactRow(Fact l, Fact r) { first = l; second = r; }
    }
    public class FindingBlock {
        public String name { get; set; }
        public String title { get; set; }
        public String findingType { get; set; }
        public String tone { get; set; }
        public String description { get; set; }
        public String recommended { get; set; }
        public String facts { get; set; }
        public String note { get; set; }
    }
    public class Line {
        public String topic { get; set; }
        public String question { get; set; }
        public String result { get; set; }
        public String tone { get; set; }
    }
    public class Section {
        public String name { get; set; }
        public String tally { get; set; }
        public List<Line> lines { get; set; }
    }
    public class MeetingLine {
        public String kind { get; set; }
        public String heldOn { get; set; }
        public String people { get; set; }
    }

    public String problem { get; set; }
    public String reportName { get; set; }
    public String auditName { get; set; }
    public String title { get; set; }
    public String preparedBy { get; set; }
    public String preparedOn { get; set; }
    public String summary { get; set; }
    public String about { get; set; }          // the report's own description, when it says more than the summary
    public String scope { get; set; }
    public String scoreText { get; set; }
    public String scoreTone { get; set; }
    public Integer findingCount { get; set; }
    public Integer answered { get; set; }
    public Integer failed { get; set; }
    public List<FactRow> details { get; set; }
    public List<FindingBlock> findings { get; set; }
    public List<Section> sections { get; set; }
    public List<MeetingLine> meetings { get; set; }
    public Boolean getHasProblem() { return problem != null; }
    public Boolean getHasFindings() { return !findings.isEmpty(); }
    public Boolean getHasSections() { return !sections.isEmpty(); }
    public Boolean getHasMeetings() { return !meetings.isEmpty(); }

    public CqAuditReportPdf() { this(ApexPages.currentPage() == null ? null : ApexPages.currentPage().getParameters().get('id')); }

    @TestVisible
    CqAuditReportPdf(String reportId) {
        details = new List<FactRow>(); findings = new List<FindingBlock>(); sections = new List<Section>(); meetings = new List<MeetingLine>();
        findingCount = 0; answered = 0; failed = 0; scoreText = '–'; scoreTone = 'neu';
        preparedBy = UserInfo.getName(); preparedOn = day(Date.today());
        List<compliancequest__SQX_Audit_Report__c> rs = new List<compliancequest__SQX_Audit_Report__c>();
        Id rid = CqApprovals.toId(reportId);
        if (rid != null) {
            rs = [SELECT Id, Name, compliancequest__Description__c, compliancequest__SQX_Audit__c, CreatedBy.Name
                  FROM compliancequest__SQX_Audit_Report__c WHERE Id = :rid LIMIT 1];
        }
        if (rs.isEmpty()) { problem = 'This report could not be found, or you do not have access to it.'; return; }
        Id auditId = rs[0].compliancequest__SQX_Audit__c;
        reportName = rs[0].Name; preparedBy = rs[0].CreatedBy.Name;
        takeAudit([SELECT Name, compliancequest__Title__c, compliancequest__Audit_Type__c, compliancequest__Audit_Category__c,
                          compliancequest__SQX_Location__r.Name, compliancequest__SQX_Lead_Auditor__r.Name, compliancequest__SQX_Auditee_Contact__r.Name,
                          compliancequest__SQX_Department__r.Name, compliancequest__Start_Date__c, compliancequest__End_Date__c, compliancequest__Standards__c,
                          compliancequest__Scope_Description__c, compliancequest__Auditee_Scope__c, compliancequest__Executive_Summary__c
                   FROM compliancequest__SQX_Audit__c WHERE Id = :auditId], rs[0].compliancequest__Description__c);
        takeFindings([SELECT Name, compliancequest__Title__c, compliancequest__Description__c, compliancequest__Finding_Type__c, compliancequest__Severity__c,
                             compliancequest__Recommended_Action__c, compliancequest__SQX_Assignee__r.Name, Closing_Outcome__c, Closing_Note__c,
                             compliancequest__Response_Required__c, compliancequest__Due_Date_Response__c
                      FROM compliancequest__SQX_Finding__c WHERE compliancequest__SQX_Audit__c = :auditId ORDER BY CreatedDate]);
        takeChecklist([SELECT compliancequest__Section__c, compliancequest__Topic__c, compliancequest__Objective__c, compliancequest__Result__c
                       FROM compliancequest__SQX_Audit_Checklist__c WHERE compliancequest__SQX_Audit__c = :auditId
                       ORDER BY compliancequest__Section__c NULLS LAST, Name]);
        takeMeetings([SELECT Audit_Meeting__c, StartDateTime FROM Event
                      WHERE WhatId = :auditId AND IsChild = false AND Audit_Meeting__c != null AND Audit_Meeting_Held__c = true ORDER BY StartDateTime],
                     [SELECT Meeting__c, Attendee__r.Name FROM Audit_Meeting_Attendee__c WHERE Audit__c = :auditId AND Attendee__c != null ORDER BY CreatedDate]);
    }

    @TestVisible
    void takeAudit(compliancequest__SQX_Audit__c a, String description) {
        auditName = a.Name; title = a.compliancequest__Title__c; scope = blankToNull(a.compliancequest__Scope_Description__c);
        summary = blankToNull(CqAuditReport.plain(a.compliancequest__Executive_Summary__c));
        // Create Report starts from the summary, so the description is shown only when it says something else
        String said = blankToNull(description);
        if (summary == null) { summary = said; } else if (said != null && said.trim() != summary.trim()) { about = said; }
        String kind = String.join(filled(new List<String>{ a.compliancequest__Audit_Type__c, a.compliancequest__Audit_Category__c }), ' · ');
        details.add(new FactRow(new Fact('Audit', a.Name), new Fact('Type', kind)));
        details.add(new FactRow(new Fact('Location', a.compliancequest__SQX_Location__r?.Name), new Fact('Department', a.compliancequest__SQX_Department__r?.Name)));
        details.add(new FactRow(new Fact('Lead auditor', a.compliancequest__SQX_Lead_Auditor__r?.Name), new Fact('Auditee contact', a.compliancequest__SQX_Auditee_Contact__r?.Name)));
        details.add(new FactRow(new Fact('Audit dates', span(a.compliancequest__Start_Date__c, a.compliancequest__End_Date__c)),
                                new Fact('Standards', a.compliancequest__Standards__c == null ? null : a.compliancequest__Standards__c.replace(';', ', '))));
    }

    @TestVisible
    void takeFindings(List<compliancequest__SQX_Finding__c> rows) {
        for (compliancequest__SQX_Finding__c f : rows) {
            FindingBlock b = new FindingBlock();
            b.name = f.Name; b.title = f.compliancequest__Title__c; b.findingType = f.compliancequest__Finding_Type__c == null ? 'Finding' : f.compliancequest__Finding_Type__c;
            b.tone = b.findingType == 'Major' || b.findingType == 'Critical' ? 'crit' : b.findingType == 'Minor' ? 'warn' : 'neu';
            b.description = blankToNull(f.compliancequest__Description__c);
            b.recommended = blankToNull(f.compliancequest__Recommended_Action__c);
            b.note = blankToNull(f.Closing_Note__c);
            List<String> said = new List<String>();
            if (f.compliancequest__Severity__c != null) { said.add('Severity ' + f.compliancequest__Severity__c); }
            if (f.Closing_Outcome__c != null) { said.add(f.Closing_Outcome__c + (f.Closing_Outcome__c == 'Resolved in Meeting' ? '' : ' at the closing meeting')); }
            if (f.compliancequest__SQX_Assignee__r?.Name != null) { said.add('Assigned to ' + f.compliancequest__SQX_Assignee__r.Name); }
            if (f.compliancequest__Response_Required__c == true) {
                said.add(f.compliancequest__Due_Date_Response__c == null ? 'Response required' : 'Response due ' + day(f.compliancequest__Due_Date_Response__c));
            }
            b.facts = String.join(said, '  ·  ');
            findings.add(b);
        }
        findingCount = findings.size();
    }

    /** The questions by section, with the score counted as the Conduct step counts it. */
    @TestVisible
    void takeChecklist(List<compliancequest__SQX_Audit_Checklist__c> rows) {
        Map<String, Section> byName = new Map<String, Section>();
        Map<String, Integer> done = new Map<String, Integer>();
        Decimal earned = 0; Integer counted = 0;
        for (compliancequest__SQX_Audit_Checklist__c r : rows) {
            String name = r.compliancequest__Section__c == null ? 'Checklist' : r.compliancequest__Section__c;
            Section s = byName.get(name);
            if (s == null) { s = new Section(); s.name = name; s.lines = new List<Line>(); byName.put(name, s); done.put(name, 0); sections.add(s); }
            Line l = new Line();
            l.topic = r.compliancequest__Topic__c; l.question = r.compliancequest__Objective__c;
            l.result = r.compliancequest__Result__c == null ? 'Not answered' : r.compliancequest__Result__c;
            Decimal p = CqAuditConduct.POINTS.get(r.compliancequest__Result__c);
            l.tone = p == null ? 'neu' : p >= 1 ? 'pos' : p <= 0 ? 'crit' : 'warn';
            if (p != null) { earned += p; counted++; if (p <= 0) { failed++; } }
            if (r.compliancequest__Result__c != null) { answered++; done.put(name, done.get(name) + 1); }
            s.lines.add(l);
        }
        for (Section s : sections) { s.tally = done.get(s.name) + ' of ' + s.lines.size() + ' answered'; }
        if (counted > 0) {
            Decimal score = (earned / counted * 100).setScale(1, System.RoundingMode.HALF_UP);
            scoreText = String.valueOf(score.stripTrailingZeros().toPlainString());
            scoreTone = score >= 90 ? 'pos' : score >= 75 ? 'warn' : 'crit';
        }
    }

    @TestVisible
    void takeMeetings(List<Event> held, List<Audit_Meeting_Attendee__c> came) {
        Map<String, List<String>> names = new Map<String, List<String>>();
        for (Audit_Meeting_Attendee__c c : came) {
            if (!names.containsKey(c.Meeting__c)) { names.put(c.Meeting__c, new List<String>()); }
            if (c.Attendee__r?.Name != null) { names.get(c.Meeting__c).add(c.Attendee__r.Name); }
        }
        for (Event e : held) {
            MeetingLine m = new MeetingLine();
            m.kind = e.Audit_Meeting__c + ' meeting';
            m.heldOn = e.StartDateTime == null ? '–' : e.StartDateTime.format('d MMM yyyy, h:mm a');
            List<String> p = names.get(e.Audit_Meeting__c);
            m.people = p == null || p.isEmpty() ? '–' : String.join(p, ', ');
            meetings.add(m);
        }
    }

    static String blankToNull(String s) { return String.isBlank(s) ? null : s.trim(); }
    static List<String> filled(List<String> xs) {
        List<String> out = new List<String>();
        for (String x : xs) { if (String.isNotBlank(x)) { out.add(x); } }
        return out;
    }
    @TestVisible static String day(Date d) { return d == null ? null : Datetime.newInstance(d, Time.newInstance(12, 0, 0, 0)).format('d MMM yyyy'); }
    @TestVisible static String span(Date a, Date b) { return a == null ? day(b) : b == null || a == b ? day(a) : day(a) + ' – ' + day(b); }
}
