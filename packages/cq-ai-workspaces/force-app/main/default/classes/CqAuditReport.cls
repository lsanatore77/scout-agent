/**
 * Audit Workspace, Report (Lou, 29 Dec 2026): what happens after the closing meeting, in CQ's own records.
 *   Summary             - the audit's Executive Summary, with the score and the settled findings beside it.
 *   Report and Approval - CQ's Audit Report: created here as a draft, submitted for approval with its PDF (a CQ Approval
 *                         for the report's Approver, made through CqApprovalGateway), approved or rejected here or from
 *                         the home, then issued to the auditee contact once approved (Issue Report).
 *   Responses           - every finding that needs a response, its due date, and the auditee's Finding Response.
 *   Verify and Close    - each finding checked: Effective closes it, Ineffective sends it back; then the audit closes.
 * CQ runs its own logic behind the approval, Issue Report and closing; when it refuses, its message is shown.
 */
public with sharing class CqAuditReport {

    static final Set<String> ENDED = new Set<String>{ 'Closed', 'Void' };

    public class FindingRow {
        @AuraEnabled public Id id;
        @AuraEnabled public String name;
        @AuraEnabled public String title;
        @AuraEnabled public String findingType;
        @AuraEnabled public String severity;
        @AuraEnabled public String outcome;          // settled at the closing meeting
        @AuraEnabled public String note;
        @AuraEnabled public String status;           // CQ: Draft, Open, Complete, Closed
        @AuraEnabled public String resolution;       // CQ: Effective, Ineffective, Void
        @AuraEnabled public Boolean responseRequired;
        @AuraEnabled public Date dueDate;
        @AuraEnabled public Boolean overdue = false;
        @AuraEnabled public Boolean closed = false;
        @AuraEnabled public Id responseId;           // the latest Finding Response
        @AuraEnabled public String responseName;
        @AuraEnabled public String responseStatus;
        @AuraEnabled public String responseApproval;
        @AuraEnabled public String responseSummary;
        @AuraEnabled public Datetime respondedOn;
        @AuraEnabled public Boolean responseApproved = false;
    }
    public class ReportRow {
        @AuraEnabled public Id id;
        @AuraEnabled public String name;
        @AuraEnabled public String status;           // CQ: Draft, In Approval, Complete, Issued
        @AuraEnabled public String approval;         // CQ: Pending, Approved, Rejected, Recalled
        @AuraEnabled public String description;
        @AuraEnabled public String approver;
        @AuraEnabled public String contact;
        @AuraEnabled public Id approverId;
        @AuraEnabled public Id contactId;
        @AuraEnabled public Boolean distribute = false;
        @AuraEnabled public String fileId;           // the PDF sent for approval
        @AuraEnabled public String previewUrl;       // the PDF as it would look now
        @AuraEnabled public Boolean draft = false;   // can be edited and submitted
        @AuraEnabled public String waitingFor;       // who has the open approval step
        @AuraEnabled public Id myStepId;             // the open step, when it is the running user's
        @AuraEnabled public String rejectedWhy;
        @AuraEnabled public Boolean submitted = false;
        @AuraEnabled public Boolean issued = false;
    }
    public class Report {
        @AuraEnabled public Id id;
        @AuraEnabled public String name;
        @AuraEnabled public String title;
        @AuraEnabled public String status;
        @AuraEnabled public String stage;
        @AuraEnabled public String location;
        @AuraEnabled public String lead;
        @AuraEnabled public Date startDate;
        @AuraEnabled public Date endDate;
        @AuraEnabled public Decimal score;
        @AuraEnabled public String summary;
        @AuraEnabled public Boolean closingHeld = false;
        @AuraEnabled public Boolean editable = false;
        @AuraEnabled public Id contactId;
        @AuraEnabled public String contactName;
        @AuraEnabled public List<FindingRow> findings = new List<FindingRow>();
        @AuraEnabled public List<ReportRow> reports = new List<ReportRow>();
    }

    /** Which workspace the audit page opens on: Report once the closing meeting is held, else Conduct. */
    @AuraEnabled
    public static Boolean closingHeld(Id auditId) {
        return [SELECT COUNT() FROM Event WHERE WhatId = :auditId AND IsChild = false AND Audit_Meeting__c = 'Closing' AND Audit_Meeting_Held__c = true] > 0;
    }

    @AuraEnabled
    public static Report load(Id auditId) {
        List<compliancequest__SQX_Audit__c> found = [
            SELECT Id, Name, compliancequest__Title__c, compliancequest__Status__c, compliancequest__Stage__c,
                   compliancequest__SQX_Location__r.Name, compliancequest__SQX_Lead_Auditor__r.Name,
                   compliancequest__Start_Date__c, compliancequest__End_Date__c, compliancequest__Executive_Summary__c,
                   compliancequest__SQX_Auditee_Contact__c, compliancequest__SQX_Auditee_Contact__r.Name
            FROM compliancequest__SQX_Audit__c WHERE Id = :auditId LIMIT 1];
        if (found.isEmpty()) { throw fail('This audit could not be found, or you do not have access to it.'); }
        compliancequest__SQX_Audit__c a = found[0];
        Report r = new Report();
        r.id = a.Id; r.name = a.Name; r.title = a.compliancequest__Title__c; r.status = a.compliancequest__Status__c;
        r.stage = a.compliancequest__Stage__c; r.location = a.compliancequest__SQX_Location__r?.Name;
        r.lead = a.compliancequest__SQX_Lead_Auditor__r?.Name;
        r.startDate = a.compliancequest__Start_Date__c; r.endDate = a.compliancequest__End_Date__c;
        r.summary = plain(a.compliancequest__Executive_Summary__c);
        r.contactId = a.compliancequest__SQX_Auditee_Contact__c; r.contactName = a.compliancequest__SQX_Auditee_Contact__r?.Name;
        r.closingHeld = closingHeld(auditId);
        r.editable = Schema.sObjectType.compliancequest__SQX_Audit__c.isUpdateable() && (r.status == null || !ENDED.contains(r.status));
        r.score = score(auditId);

        Map<Id, FindingRow> byId = new Map<Id, FindingRow>();
        for (compliancequest__SQX_Finding__c f : [
                SELECT Id, Name, compliancequest__Title__c, compliancequest__Finding_Type__c, compliancequest__Severity__c,
                       Closing_Outcome__c, Closing_Note__c, compliancequest__Status__c, compliancequest__Resolution__c,
                       compliancequest__Response_Required__c, compliancequest__Due_Date_Response__c
                FROM compliancequest__SQX_Finding__c WHERE compliancequest__SQX_Audit__c = :auditId ORDER BY CreatedDate]) {
            FindingRow x = toFinding(f);
            r.findings.add(x);
            byId.put(f.Id, x);
        }
        if (!byId.isEmpty()) {
            for (compliancequest__SQX_Finding_Response__c fr : [
                    SELECT Id, Name, compliancequest__SQX_Finding__c, compliancequest__Status__c, compliancequest__Approval_Status__c,
                           compliancequest__Response_Summary__c, compliancequest__Submitted_On__c
                    FROM compliancequest__SQX_Finding_Response__c WHERE compliancequest__SQX_Finding__c IN :byId.keySet()
                    ORDER BY CreatedDate ASC]) {
                applyResponse(byId.get(fr.compliancequest__SQX_Finding__c), fr);   // the newest one wins
            }
        }
        for (FindingRow x : r.findings) { x.overdue = isOverdue(x, Date.today()); }
        for (compliancequest__SQX_Audit_Report__c ar : [
                SELECT Id, Name, compliancequest__Status__c, compliancequest__Approval_Status__c, compliancequest__Description__c,
                       compliancequest__SQX_Approver__c, compliancequest__SQX_Approver__r.Name, compliancequest__Distribute_Report__c,
                       compliancequest__SQX_Issue_Report_Contact__c, compliancequest__SQX_Issue_Report_Contact__r.Name,
                       compliancequest__Attachment__c, compliancequest__Issue_Report__c
                FROM compliancequest__SQX_Audit_Report__c WHERE compliancequest__SQX_Audit__c = :auditId ORDER BY CreatedDate DESC]) {
            r.reports.add(toReport(ar));
        }
        addApprovals(r.reports);
        return r;
    }

    @TestVisible
    static FindingRow toFinding(compliancequest__SQX_Finding__c f) {
        FindingRow x = new FindingRow();
        x.id = f.Id; x.name = f.Name; x.title = f.compliancequest__Title__c; x.findingType = f.compliancequest__Finding_Type__c;
        x.severity = f.compliancequest__Severity__c; x.outcome = f.Closing_Outcome__c; x.note = f.Closing_Note__c;
        x.status = f.compliancequest__Status__c; x.resolution = f.compliancequest__Resolution__c;
        x.responseRequired = f.compliancequest__Response_Required__c == true;
        x.dueDate = f.compliancequest__Due_Date_Response__c;
        x.closed = f.compliancequest__Status__c == 'Closed';
        return x;
    }
    /** The auditee's Finding Response on the finding: approved when CQ approved it or completed it. */
    @TestVisible
    static void applyResponse(FindingRow x, compliancequest__SQX_Finding_Response__c fr) {
        x.responseId = fr.Id; x.responseName = fr.Name; x.responseStatus = fr.compliancequest__Status__c;
        x.responseApproval = fr.compliancequest__Approval_Status__c; x.responseSummary = fr.compliancequest__Response_Summary__c;
        x.respondedOn = fr.compliancequest__Submitted_On__c;
        x.responseApproved = fr.compliancequest__Approval_Status__c == 'Approved' || fr.compliancequest__Status__c == 'Completed';
    }
    /** Overdue: still open, a response is needed and not yet approved, and its due date has passed. */
    @TestVisible
    static Boolean isOverdue(FindingRow x, Date today) {
        return !x.closed && x.responseRequired && !x.responseApproved && x.dueDate != null && x.dueDate < today;
    }
    @TestVisible
    static ReportRow toReport(compliancequest__SQX_Audit_Report__c ar) {
        ReportRow x = new ReportRow();
        x.id = ar.Id; x.name = ar.Name; x.status = ar.compliancequest__Status__c; x.approval = ar.compliancequest__Approval_Status__c;
        x.description = ar.compliancequest__Description__c; x.approver = ar.compliancequest__SQX_Approver__r?.Name;
        x.contact = ar.compliancequest__SQX_Issue_Report_Contact__r?.Name;
        x.approverId = ar.compliancequest__SQX_Approver__c; x.contactId = ar.compliancequest__SQX_Issue_Report_Contact__c;
        x.distribute = ar.compliancequest__Distribute_Report__c == true; x.fileId = ar.compliancequest__Attachment__c;
        // CQ's own words only: its Submit For Approval box can be ticked with no approval behind it (ARP-000002, 29 Dec 2026)
        x.submitted = ar.compliancequest__Status__c == 'In Approval' || ar.compliancequest__Approval_Status__c == 'Pending';
        x.draft = canSubmit(ar);
        if (ar.Id != null) { x.previewUrl = pageOf(ar.Id).getUrl(); }
        x.issued = ar.compliancequest__Status__c == 'Issued';     // CQ's own word; the Issue Report box alone issues nothing
        return x;
    }

    /** CQ takes a report for approval while it is a draft that was never in approval, or was recalled (its Can Submit flow). */
    @TestVisible
    static Boolean canSubmit(compliancequest__SQX_Audit_Report__c ar) {
        String s = ar.compliancequest__Status__c, a = ar.compliancequest__Approval_Status__c;
        return (s == null || s == 'Draft') && (String.isBlank(a) || a == '-' || a == 'Recalled');
    }

    /** Who each report is waiting for, and why it was rejected, from its CQ Approval steps. */
    @TestVisible
    static void addApprovals(List<ReportRow> reports) {
        Map<String, ReportRow> byId = new Map<String, ReportRow>();
        for (ReportRow x : reports) { byId.put(String.valueOf(x.id), x); byId.put(String.valueOf(x.id).left(15), x); }
        if (byId.isEmpty()) { return; }
        for (cqext__CQAPR_Approval_Step__c t : [
                SELECT Id, cqext__Status__c, cqext__Remark__c, cqext__CQAPR_Assignee_User__c, cqext__CQAPR_Assignee_User__r.Name,
                       cqext__CQAPR_Delegate_User__c, cqext__CQAPR_Approval__r.cqext__Child_Record_Id__c
                FROM cqext__CQAPR_Approval_Step__c
                WHERE cqext__CQAPR_Approval__r.cqext__Child_Record_Id__c IN :byId.keySet() ORDER BY CreatedDate, cqext__Step__c]) {
            applyStep(byId.get(t.cqext__CQAPR_Approval__r.cqext__Child_Record_Id__c), t, UserInfo.getUserId());
        }
    }
    @TestVisible
    static void applyStep(ReportRow x, cqext__CQAPR_Approval_Step__c t, Id me) {
        if (x == null) { return; }
        if (t.cqext__Status__c == 'Open') {
            x.submitted = true; x.draft = false;
            String name = t.cqext__CQAPR_Assignee_User__r?.Name;
            if (name != null) { x.waitingFor = x.waitingFor == null ? name : x.waitingFor + ', ' + name; }
            if (t.cqext__CQAPR_Assignee_User__c == me || t.cqext__CQAPR_Delegate_User__c == me) { x.myStepId = t.Id; }
        }
        if (t.cqext__Status__c == 'Rejected' && x.approval == 'Rejected') { x.rejectedWhy = t.cqext__Remark__c; }
    }

    /** CQ's Executive Summary is rich text: read as plain words with its line breaks, and saved back the same way. */
    public static String plain(String html) {
        if (String.isBlank(html)) { return html; }
        return html.replaceAll('(?i)<br\\s*/?>|</p>|</li>|</div>', '\n').replaceAll('<[^>]+>', '').unescapeHtml4().replace('\u00a0', ' ').trim();
    }
    @TestVisible
    static String rich(String text) {
        return String.isBlank(text) ? null : text.trim().escapeHtml4().replace('\r\n', '\n').replace('\n', '<br>');
    }

    /** The Audit Score, as the Conduct step counts it. */
    static Decimal score(Id auditId) {
        Decimal earned = 0; Integer counted = 0;
        for (compliancequest__SQX_Audit_Checklist__c q : [SELECT compliancequest__Result__c FROM compliancequest__SQX_Audit_Checklist__c
                                                          WHERE compliancequest__SQX_Audit__c = :auditId AND compliancequest__Result__c != null]) {
            Decimal p = CqAuditConduct.POINTS.get(q.compliancequest__Result__c);
            if (p != null) { earned += p; counted++; }
        }
        return counted == 0 ? null : (earned / counted * 100).setScale(1, System.RoundingMode.HALF_UP);
    }

    // ------------------------------------------------------------------ Summary
    @AuraEnabled
    public static Report saveSummary(Id auditId, String summary) {
        requireReportPhase(auditId);
        save(new compliancequest__SQX_Audit__c(Id = auditId, compliancequest__Executive_Summary__c = rich(summary)), 'save the summary');
        return load(auditId);
    }

    // ------------------------------------------------------------------ Report and Approval
    /** CQ's Audit Report, as a draft: the description, who approves it and who it is issued to. */
    @AuraEnabled
    public static Report createReport(Id auditId, String description, Id approverId, Id contactId, Boolean distribute) {
        requireReportPhase(auditId);
        if (String.isBlank(description)) { throw fail('Describe the report: what it covers and its conclusion.'); }
        compliancequest__SQX_Audit_Report__c ar = new compliancequest__SQX_Audit_Report__c(
            compliancequest__SQX_Audit__c = auditId,
            compliancequest__Description__c = description.trim(),
            compliancequest__SQX_Approver__c = approverId,
            compliancequest__SQX_Issue_Report_Contact__c = contactId,
            compliancequest__Distribute_Report__c = distribute == true);
        save(ar, 'create the report');
        return load(auditId);
    }

    /** Changes a draft report. Once it is in approval, what the approver reads does not change. */
    @AuraEnabled
    public static Report editReport(Id reportId, String description, Id approverId, Id contactId, Boolean distribute) {
        compliancequest__SQX_Audit_Report__c ar = reportOf(reportId);
        requireReportPhase(ar.compliancequest__SQX_Audit__c);
        if (!canSubmit(ar)) { throw fail('Only a draft report can be changed.'); }
        if (String.isBlank(description)) { throw fail('Describe the report: what it covers and its conclusion.'); }
        save(new compliancequest__SQX_Audit_Report__c(Id = reportId, compliancequest__Description__c = description.trim(),
                compliancequest__SQX_Approver__c = approverId, compliancequest__SQX_Issue_Report_Contact__c = contactId,
                compliancequest__Distribute_Report__c = distribute == true), 'change the report');
        return load(ar.compliancequest__SQX_Audit__c);
    }

    /**
     * Submits the report for approval (Lou, 29 Dec 2026). Ticking CQ's Submit For Approval starts nothing by itself, so the
     * report's PDF is attached and the Audit Report Approval is made through CQ's approval engine, as CqDocReview does for a
     * document, with one step for the report's Approver. The engine opens the approval but leaves the report a draft (seen on
     * ARP-000002), so the report is set to In Approval, Pending here, as CQ's own submission flow does
     * (CQAPR_Approval_Audit_Report_Submission). If CQ did not open the approval this throws, and everything here is undone.
     */
    @AuraEnabled
    public static Report submitReport(Id reportId) {
        compliancequest__SQX_Audit_Report__c ar = reportOf(reportId);
        Id auditId = ar.compliancequest__SQX_Audit__c;
        requireReportPhase(auditId);
        if (!canSubmit(ar)) { throw fail('This report has already been sent for approval.'); }
        if (ar.compliancequest__SQX_Approver__c == null) { throw fail('Choose who approves the report first: open Edit.'); }
        Blob pdf = pdfOf(reportId);     // first: a page cannot be drawn once something is saved
        try {
            ContentVersion cv = new ContentVersion(Title = (ar.Name + ' ' + ar.compliancequest__SQX_Audit__r.Name + ' Audit Report').left(255),
                PathOnClient = ar.Name + '.pdf', VersionData = pdf, FirstPublishLocationId = reportId);
            insert cv;
            Id fileId = [SELECT ContentDocumentId FROM ContentVersion WHERE Id = :cv.Id].ContentDocumentId;
            update new compliancequest__SQX_Audit_Report__c(Id = reportId, compliancequest__Attachment__c = fileId, compliancequest__Submit_For_Approval__c = true);
            ((CqApprovalGateway) Type.forName('CqApprovalBridge').newInstance()).submit(
                reportOf(reportId), approvalFor(ar, fileId), stepsFor(ar));
            if (canSubmit(reportOf(reportId))) { update inApproval(reportId); }
        } catch (DmlException e) {
            throw fail('CQ did not submit the report: ' + e.getDmlMessage(0));
        } catch (Exception e) {
            throw fail('CQ did not submit the report: ' + e.getMessage());
        }
        Report r = load(auditId);
        for (ReportRow x : r.reports) {
            if (x.id == reportId && x.waitingFor == null) { throw fail('CQ did not submit the report: no approval was opened.'); }
        }
        return r;
    }
    static PageReference pageOf(Id reportId) {
        PageReference p = Page.CqAuditReportPdf;
        p.getParameters().put('id', reportId);
        return p;
    }
    static Blob pdfOf(Id reportId) {
        if (Test.isRunningTest()) { return Blob.valueOf('%PDF-test'); }      // a test cannot draw a page
        try {
            return pageOf(reportId).getContentAsPDF();
        } catch (Exception e) {
            throw fail('The report PDF could not be made, so nothing was submitted: ' + e.getMessage());
        }
    }
    @TestVisible
    static cqext__CQAPR_Approval__c approvalFor(compliancequest__SQX_Audit_Report__c ar, Id fileId) {
        return new cqext__CQAPR_Approval__c(
            cqext__Approval_Record__c = 'Audit', cqext__Approval_Type__c = 'Audit Report Approval',
            cqext__Main_Record_Id__c = String.valueOf(ar.compliancequest__SQX_Audit__c), cqext__Child_Record_Id__c = String.valueOf(ar.Id),
            // the links CQ's own submission sets, so the approval shows on the audit and the report
            cqext__Audit__c = ar.compliancequest__SQX_Audit__c, cqext__Audit_Report__c = ar.Id, cqext__Submitted_By__c = UserInfo.getUserId(),
            cqext__File__c = fileId == null ? null : String.valueOf(fileId));
    }
    @TestVisible
    static compliancequest__SQX_Audit_Report__c inApproval(Id reportId) {
        return new compliancequest__SQX_Audit_Report__c(Id = reportId, compliancequest__Status__c = 'In Approval', compliancequest__Approval_Status__c = 'Pending');
    }
    @TestVisible
    static List<cqext__CQAPR_Approval_Step__c> stepsFor(compliancequest__SQX_Audit_Report__c ar) {
        return new List<cqext__CQAPR_Approval_Step__c>{ new cqext__CQAPR_Approval_Step__c(cqext__Step__c = 1, cqext__Allowed_Days__c = 3,   // CQ's usual three days
            cqext__CQAPR_Assignee_User__c = ar.compliancequest__SQX_Approver__c, cqext__Assignee_Id__c = ar.compliancequest__SQX_Approver__c) };
    }

    /** The approver approves or rejects the report: signed first when CQ's policy asks (CqApprovals.act, the one way to sign). */
    @AuraEnabled
    public static Report decideReport(Id reportId, Id stepId, String action, String comment, String password) {
        compliancequest__SQX_Audit_Report__c ar = reportOf(reportId);
        if ([SELECT COUNT() FROM cqext__CQAPR_Approval_Step__c WHERE Id = :stepId
             AND cqext__CQAPR_Approval__r.cqext__Child_Record_Id__c IN :new List<String>{ String.valueOf(reportId), String.valueOf(reportId).left(15) }] == 0) {
            throw fail('This approval is not for this report.');
        }
        CqAuditSignable.signing = 'audit report ' + ar.Name + ' of ' + ar.compliancequest__SQX_Audit__r.Name;
        CqApprovals.act(stepId, action, comment, password);
        return load(ar.compliancequest__SQX_Audit__c);
    }

    /**
     * Once the approval is closed, the report hears the decision: its Activity Code, as CQ's own flow sets it
     * (CQAPR_Approval_Audit_Report_Action_Approved / _Rejected). CQ then marks it Approved and moves the audit to Issue
     * Report. That flow did not reach ARP-000002 (29 Dec 2026), so it is done here when the report is still in approval.
     */
    public static void settleApproval(Id reportId, Id approvalId, String action) {
        if (reportId == null || [SELECT COUNT() FROM cqext__CQAPR_Approval__c WHERE Id = :approvalId AND cqext__Status__c = 'Closed'] == 0) { return; }
        if (reportOf(reportId).compliancequest__Status__c != 'In Approval') { return; }
        save(new compliancequest__SQX_Audit_Report__c(Id = reportId, compliancequest__Activity_Code__c = action), action + ' the report');
    }

    /**
     * Issuing, as CQ does it in two saves (its Complete button saves the report first, then the audit): this one ticks Issue
     * Report, and completeAudit then completes the audit, which issues the report, opens the findings and sends the PDF to
     * the contact. The box alone issues nothing (ARP-000002, 29 Dec 2026).
     */
    @AuraEnabled
    public static Report issueReport(Id reportId) {
        compliancequest__SQX_Audit_Report__c ar = reportOf(reportId);
        requireReportPhase(ar.compliancequest__SQX_Audit__c);
        if (ar.compliancequest__Approval_Status__c != 'Approved' && ar.compliancequest__Status__c != 'Complete') {
            throw fail('The report can be issued once it is approved.');
        }
        save(new compliancequest__SQX_Audit_Report__c(Id = reportId, compliancequest__Issue_Report__c = true), 'issue the report');
        return load(ar.compliancequest__SQX_Audit__c);
    }
    /** The second half of issuing: CQ's own complete action on the audit. */
    @AuraEnabled
    public static Report completeAudit(Id reportId) {
        compliancequest__SQX_Audit_Report__c ar = reportOf(reportId);
        Id auditId = ar.compliancequest__SQX_Audit__c;
        requireReportPhase(auditId);
        save(new compliancequest__SQX_Audit__c(Id = auditId, compliancequest__Activity_Code__c = 'complete'), 'issue the report');
        if (reportOf(reportId).compliancequest__Status__c != 'Issued') { throw fail('CQ did not issue the report: it is still ' + ar.compliancequest__Status__c + '.'); }
        return load(auditId);
    }

    static compliancequest__SQX_Audit_Report__c reportOf(Id reportId) {
        List<compliancequest__SQX_Audit_Report__c> rs = [SELECT Id, Name, compliancequest__SQX_Audit__c, compliancequest__SQX_Audit__r.Name, compliancequest__Status__c,
                                                                compliancequest__Approval_Status__c, compliancequest__SQX_Approver__c, compliancequest__Attachment__c
                                                         FROM compliancequest__SQX_Audit_Report__c WHERE Id = :reportId LIMIT 1];
        if (rs.isEmpty()) { throw fail('This report could not be found.'); }
        return rs[0];
    }

    // ------------------------------------------------------------------ Responses
    /** When the auditee's response to a finding is due (CQ: Due Date Response). */
    @AuraEnabled
    public static Report setDueDate(Id findingId, Date dueDate) {
        compliancequest__SQX_Finding__c f = findingOf(findingId);
        requireReportPhase(f.compliancequest__SQX_Audit__c);
        save(new compliancequest__SQX_Finding__c(Id = findingId, compliancequest__Due_Date_Response__c = dueDate), 'change the due date');
        return load(f.compliancequest__SQX_Audit__c);
    }

    // ------------------------------------------------------------------ Verify and Close
    /**
     * Verifies the fix: Effective closes the finding (Status Closed, Resolution Effective, Closed Date today, the comment as
     * the Closure Comment); Ineffective keeps it open (Resolution Ineffective) and asks the auditee for another response.
     */
    @AuraEnabled
    public static Report verifyFinding(Id findingId, Boolean effective, String comment) {
        if (String.isBlank(comment)) {
            throw fail(effective == true ? 'Say what showed the fix works.' : 'Say why the fix did not work.');
        }
        compliancequest__SQX_Finding__c f = findingOf(findingId);
        requireReportPhase(f.compliancequest__SQX_Audit__c);
        compliancequest__SQX_Finding__c u = new compliancequest__SQX_Finding__c(Id = findingId);
        if (effective == true) {
            u.compliancequest__Status__c = 'Closed';
            u.compliancequest__Resolution__c = 'Effective';
            u.compliancequest__Closed_Date__c = Date.today();
            u.compliancequest__Closure_Comment__c = comment.trim();
        } else {
            u.compliancequest__Resolution__c = 'Ineffective';
            u.compliancequest__Response_Required__c = true;
            u.compliancequest__Closure_Comment__c = comment.trim();
        }
        save(u, 'record the verification');
        return load(f.compliancequest__SQX_Audit__c);
    }

    /** Closes the audit once every finding is closed. */
    @AuraEnabled
    public static Report closeAudit(Id auditId) {
        requireReportPhase(auditId);
        Integer openCount = [SELECT COUNT() FROM compliancequest__SQX_Finding__c WHERE compliancequest__SQX_Audit__c = :auditId AND compliancequest__Status__c != 'Closed'];
        if (openCount > 0) { throw fail('Close every finding first: ' + openCount + (openCount == 1 ? ' is' : ' are') + ' still open.'); }
        save(new compliancequest__SQX_Audit__c(Id = auditId, compliancequest__Status__c = 'Closed'), 'close the audit');
        return load(auditId);
    }

    static compliancequest__SQX_Finding__c findingOf(Id findingId) {
        List<compliancequest__SQX_Finding__c> fs = [SELECT Id, compliancequest__SQX_Audit__c FROM compliancequest__SQX_Finding__c WHERE Id = :findingId LIMIT 1];
        if (fs.isEmpty()) { throw fail('This finding could not be found.'); }
        return fs[0];
    }

    /** Saves a new or changed record; when CQ refuses, its own message is shown. */
    @TestVisible
    static void save(SObject r, String didNot) {
        try {
            if (r.Id == null) { insert r; } else { update r; }
        } catch (DmlException e) {
            throw fail('CQ did not ' + didNot + ': ' + e.getDmlMessage(0));
        }
    }

    /** The Report workspace starts once the closing meeting is held. */
    @TestVisible
    static void requireReportPhase(Id auditId) {
        if (!closingHeld(auditId)) { throw fail('Hold the closing meeting first: the report starts after it.'); }
    }

    @TestVisible
    static AuraHandledException fail(String message) {
        AuraHandledException e = new AuraHandledException(message);
        e.setMessage(message);
        return e;
    }
}
