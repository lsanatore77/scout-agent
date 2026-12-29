/**
 * Audit Workspace, Report (Lou, 29 Dec 2026): what happens after the closing meeting, in CQ's own records.
 *   Summary             - the audit's Executive Summary, with the score and the settled findings beside it.
 *   Report and Approval - CQ's Audit Report: created here, submitted for approval (Submit For Approval: CQ's approval
 *                         runs from there), then issued to the auditee contact once approved (Issue Report).
 *   Responses           - every finding that needs a response, its due date, and the auditee's Finding Response.
 *   Verify and Close    - each finding checked: Effective closes it, Ineffective sends it back; then the audit closes.
 * CQ runs its own logic behind Submit For Approval, Issue Report and closing; when it refuses, its message is shown.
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
        r.summary = a.compliancequest__Executive_Summary__c;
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
                       compliancequest__SQX_Approver__r.Name, compliancequest__SQX_Issue_Report_Contact__r.Name,
                       compliancequest__Submit_For_Approval__c, compliancequest__Issue_Report__c
                FROM compliancequest__SQX_Audit_Report__c WHERE compliancequest__SQX_Audit__c = :auditId ORDER BY CreatedDate DESC]) {
            r.reports.add(toReport(ar));
        }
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
        x.submitted = ar.compliancequest__Submit_For_Approval__c == true || ar.compliancequest__Status__c == 'In Approval';
        x.issued = ar.compliancequest__Status__c == 'Issued' || ar.compliancequest__Issue_Report__c == true;
        return x;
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
        try {
            update new compliancequest__SQX_Audit__c(Id = auditId, compliancequest__Executive_Summary__c = String.isBlank(summary) ? null : summary.trim());
        } catch (DmlException e) {
            throw fail('CQ did not save the summary: ' + e.getDmlMessage(0));
        }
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
        try {
            insert ar;
        } catch (DmlException e) {
            throw fail('CQ did not create the report: ' + e.getDmlMessage(0));
        }
        return load(auditId);
    }

    /** Submits the report for approval: CQ's own approval runs from Submit For Approval. */
    @AuraEnabled
    public static Report submitReport(Id reportId) {
        compliancequest__SQX_Audit_Report__c ar = reportOf(reportId);
        requireReportPhase(ar.compliancequest__SQX_Audit__c);
        try {
            update new compliancequest__SQX_Audit_Report__c(Id = reportId, compliancequest__Submit_For_Approval__c = true);
        } catch (DmlException e) {
            throw fail('CQ did not submit the report: ' + e.getDmlMessage(0));
        }
        return load(ar.compliancequest__SQX_Audit__c);
    }

    /** Issues the approved report to the auditee contact (CQ: Issue Report). */
    @AuraEnabled
    public static Report issueReport(Id reportId) {
        compliancequest__SQX_Audit_Report__c ar = reportOf(reportId);
        requireReportPhase(ar.compliancequest__SQX_Audit__c);
        if (ar.compliancequest__Approval_Status__c != 'Approved' && ar.compliancequest__Status__c != 'Complete') {
            throw fail('The report can be issued once it is approved.');
        }
        try {
            update new compliancequest__SQX_Audit_Report__c(Id = reportId, compliancequest__Issue_Report__c = true);
        } catch (DmlException e) {
            throw fail('CQ did not issue the report: ' + e.getDmlMessage(0));
        }
        return load(ar.compliancequest__SQX_Audit__c);
    }

    static compliancequest__SQX_Audit_Report__c reportOf(Id reportId) {
        List<compliancequest__SQX_Audit_Report__c> rs = [SELECT Id, compliancequest__SQX_Audit__c, compliancequest__Status__c, compliancequest__Approval_Status__c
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
        try {
            update new compliancequest__SQX_Finding__c(Id = findingId, compliancequest__Due_Date_Response__c = dueDate);
        } catch (DmlException e) {
            throw fail('CQ did not change the due date: ' + e.getDmlMessage(0));
        }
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
        try {
            update u;
        } catch (DmlException e) {
            throw fail('CQ did not record the verification: ' + e.getDmlMessage(0));
        }
        return load(f.compliancequest__SQX_Audit__c);
    }

    /** Closes the audit once every finding is closed. */
    @AuraEnabled
    public static Report closeAudit(Id auditId) {
        requireReportPhase(auditId);
        Integer openCount = [SELECT COUNT() FROM compliancequest__SQX_Finding__c WHERE compliancequest__SQX_Audit__c = :auditId AND compliancequest__Status__c != 'Closed'];
        if (openCount > 0) { throw fail('Close every finding first: ' + openCount + (openCount == 1 ? ' is' : ' are') + ' still open.'); }
        try {
            update new compliancequest__SQX_Audit__c(Id = auditId, compliancequest__Status__c = 'Closed');
        } catch (DmlException e) {
            throw fail('CQ did not close the audit: ' + e.getDmlMessage(0));
        }
        return load(auditId);
    }

    static compliancequest__SQX_Finding__c findingOf(Id findingId) {
        List<compliancequest__SQX_Finding__c> fs = [SELECT Id, compliancequest__SQX_Audit__c FROM compliancequest__SQX_Finding__c WHERE Id = :findingId LIMIT 1];
        if (fs.isEmpty()) { throw fail('This finding could not be found.'); }
        return fs[0];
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
