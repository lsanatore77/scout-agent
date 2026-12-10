/**
 * CqInvestigationWorkspace: the CQ.AI Investigation workspace on an NC's Investigation (or on the NC itself), and on a complaint's Investigation.
 *
 * getView() gives what the steps show: the investigation, its NC (problem, triage, disposition) or its complaint, root causes,
 * action plans and analysis tools, and whether it is complete or waiting for approval.
 *
 * A complaint investigation (Lou, 3 Dec: identical except the source is a complaint) reads the complaint's facts instead of the NC's,
 * is worked on by the investigation's owner or an administrator, and has no dispositions. Completing it (completeForComplaint)
 * needs no response and no approval: CQ completes the investigation and the complaint's Investigation task in the same request.
 *
 * saveActions() saves the Actions step as CQ action plans on the investigation. On an NC the workspace adds corrections
 * only (Lou, 27 Nov): removing the cause is a corrective or preventive action, and those go to a CAPA, where CQ checks they
 * worked. Plans of another type made on CQ's own screens are kept and can still be edited.
 *
 * completeInvestigation() follows CQ's own path for an NC investigation:
 *   1. a Draft investigation is opened first (Activity Code 'initiate', as CQ's Perform Investigation does);
 *   2. the conclusion and summary are saved, and any open analysis tool is completed (Activity Code 'complete');
 *   3. a Response of type Investigation is made, with the investigation included for Publish, and submitted.
 * With no investigation approval, CQ then completes the response and the investigation in the background
 * (a few seconds later), moves the NC to Implement and turns the action plans into actions. With approval,
 * CQ starts its approval on the response instead.
 * Before any of that, the investigator signs on the NC when CQ's policy asks (Nonconformance, Submitting Investigation:
 * CqEsign, logged in NC Record Activity by CqNcSignable). With no policy there is nothing to sign.
 *
 * Dispositions first (Lou, 28 Nov): CQ completes a disposition only while the NC is in Disposition / Investigate (its rule
 * Allow_adding_to_NCs_open_or_draft on the lot record refuses it from Implement on), and completing the investigation
 * moves the NC to Implement. So completeInvestigation() refuses while any disposition on the NC is open, and
 * openDispositions() gives the Conclusion step the list to show (who has each one), with Send Reminder for the NC owner.
 */
public with sharing class CqInvestigationWorkspace {
    public static final String INITIATE = 'initiate';
    public static final String COMPLETE = 'complete';
    public static final String SUBMIT = 'submitforapproval';
    public static final String CORRECTION = 'Correction';
    public static final String SIGN_ACTION = 'submitinvestigation';   // CQ's Nonconformance esig action, Submitting Investigation

    public class Cause {
        @AuraEnabled public Id id; @AuraEnabled public String category; @AuraEnabled public String code;
        @AuraEnabled public String description; @AuraEnabled public Boolean verified = false;
    }
    public class Plan {
        @AuraEnabled public Id id; @AuraEnabled public String title; @AuraEnabled public String type;
        @AuraEnabled public String description; @AuraEnabled public Date due;
        @AuraEnabled public Id userId; @AuraEnabled public String userName;
    }
    public class Tool {
        @AuraEnabled public Id id; @AuraEnabled public String name; @AuraEnabled public String type; @AuraEnabled public String status;
    }
    public class View {
        @AuraEnabled public Id investigationId; @AuraEnabled public String investigationName;
        @AuraEnabled public String status; @AuraEnabled public String stage;
        @AuraEnabled public String conclusion; @AuraEnabled public String summary;
        @AuraEnabled public String completedBy; @AuraEnabled public Date completedOn;
        @AuraEnabled public Id ncId; @AuraEnabled public String ncName; @AuraEnabled public String title; @AuraEnabled public String description;
        @AuraEnabled public Id partId; @AuraEnabled public String partNumber; @AuraEnabled public String lot;
        @AuraEnabled public String ncStage; @AuraEnabled public String owner; @AuraEnabled public String risk; @AuraEnabled public String path;
        @AuraEnabled public Decimal defective; @AuraEnabled public Date due;
        @AuraEnabled public Boolean needsApproval = false;
        @AuraEnabled public Boolean dispositionRequired = false; @AuraEnabled public Boolean dispositionComplete = false;
        @AuraEnabled public String dispositionText;
        @AuraEnabled public Boolean isComplete = false; @AuraEnabled public Boolean inApproval = false; @AuraEnabled public Boolean submitted = false;
        @AuraEnabled public String responseName;
        @AuraEnabled public List<String> conclusions = new List<String>();
        @AuraEnabled public List<String> planTypes = new List<String>();
        @AuraEnabled public List<Cause> causes = new List<Cause>();
        @AuraEnabled public List<Plan> plans = new List<Plan>();
        @AuraEnabled public List<Tool> tools = new List<Tool>();
        @AuraEnabled public Integer openActions = 0;
        @AuraEnabled public Id capaId; @AuraEnabled public String capaName;     // the NC's CAPA, once escalated or linked
        @AuraEnabled public String investigator;   // the investigation's owner: the one who works and completes it (Lou, 29 Nov)
        @AuraEnabled public Boolean canWork = false; @AuraEnabled public String workBlocker;   // whether the running user may, and if not, why
        @AuraEnabled public Id investigatorId;
        @AuraEnabled public Boolean canManage = false;   // the NC owner or an administrator: remind or change the investigator (board 8)
        @AuraEnabled public Id complaintId; @AuraEnabled public String complaintName;   // set when the investigation is on a complaint, not an NC
    }
    public class Result {
        @AuraEnabled public String responseName; @AuraEnabled public Boolean needsApproval = false;
        @AuraEnabled public Boolean signed = false;
        @AuraEnabled public List<String> toolsCompleted = new List<String>();
    }

    /** The workspace can sit on the Investigation or on the NC; either way it works on the NC's investigation. */
    public static Id investigationFor(Id recordId) {
        if (recordId == null) { throw new AuraHandledException('No record.'); }
        if (recordId.getSObjectType() == compliancequest__SQX_Nonconformance__c.SObjectType) {
            compliancequest__SQX_Nonconformance__c nc = (compliancequest__SQX_Nonconformance__c) CqRead.first([
                SELECT compliancequest__SQX_Investigation__c FROM compliancequest__SQX_Nonconformance__c WHERE Id = :recordId WITH SYSTEM_MODE],
                List<compliancequest__SQX_Nonconformance__c>.class);
            if (nc == null || nc.compliancequest__SQX_Investigation__c == null) { throw new AuraHandledException('This nonconformance has no investigation yet.'); }
            return nc.compliancequest__SQX_Investigation__c;
        }
        return recordId;
    }

    /**
     * The investigation, for a save: only its investigator (the investigation's owner) or an administrator works on it
     * (Lou, 29 Nov, option A), with the Analyst role, in Disposition / Investigate (CqGuard INVESTIGATE). Every save in the
     * investigation workspace and its tools calls this; reading does not.
     */
    public static Id forWork(Id recordId) {
        Id invId = investigationFor(recordId);
        requireInvestigator(invId);
        return invId;
    }
    public static void requireInvestigator(Id invId) {
        List<compliancequest__SQX_Investigation__c> inv = [SELECT OwnerId, compliancequest__SQX_Nonconformance__c, compliancequest__SQX_Complaint__c
                                                           FROM compliancequest__SQX_Investigation__c WHERE Id = :invId WITH SYSTEM_MODE];
        if (inv.isEmpty()) { return; }
        if (inv[0].compliancequest__SQX_Nonconformance__c == null) {
            // a complaint investigation: its owner or an administrator works on it; CQ's own rules apply on top
            if (inv[0].compliancequest__SQX_Complaint__c != null && !CqAccess.isAdmin() && inv[0].OwnerId != UserInfo.getUserId()) {
                fail('Only the investigator, or an administrator, can change this investigation.');
            }
            return;
        }
        CqGuard.require(CqGuard.INVESTIGATE, inv[0].compliancequest__SQX_Nonconformance__c, investigatorIds(inv[0].OwnerId));
    }
    /** The person named for INVESTIGATE: the owner when it is a person (a queue names nobody, so any analyst may). */
    static Set<Id> investigatorIds(Id ownerId) {
        return ownerId != null && ownerId.getSObjectType() == User.SObjectType ? new Set<Id>{ ownerId } : new Set<Id>();
    }

    @AuraEnabled
    public static View getView(Id recordId) {
        Id invId = investigationFor(recordId);
        compliancequest__SQX_Investigation__c inv = (compliancequest__SQX_Investigation__c) CqRead.first([
            SELECT Id, Name, compliancequest__Status__c, toLabel(compliancequest__Record_Stage__c), compliancequest__Conclusion__c,
                   compliancequest__Investigation_Summary__c, compliancequest__Completed_By__c, compliancequest__Completed_On__c,
                   compliancequest__SQX_Nonconformance__c, compliancequest__SQX_Complaint__c, LastModifiedDate, OwnerId, Owner.Name
            FROM compliancequest__SQX_Investigation__c WHERE Id = :invId WITH SYSTEM_MODE], List<compliancequest__SQX_Investigation__c>.class);
        if (inv == null) { throw new AuraHandledException('This investigation could not be found, or it is not shared with you.'); }
        View v = new View();
        v.investigationId = inv.Id; v.investigationName = inv.Name;
        v.status = inv.compliancequest__Status__c; v.stage = inv.compliancequest__Record_Stage__c;
        v.conclusion = inv.compliancequest__Conclusion__c; v.summary = CqInvestigationSummary.toPlain(inv.compliancequest__Investigation_Summary__c);
        v.completedBy = inv.compliancequest__Completed_By__c; v.completedOn = inv.compliancequest__Completed_On__c;
        v.isComplete = inv.compliancequest__Status__c == 'Completed';
        // CQ fills Completed By only for an NC's investigation; on a complaint's it stays blank (Lou, 8 Dec 2026), so it comes
        // from the complaint's Investigation step: who completed it and when, as CQ recorded the step
        if (v.isComplete && String.isBlank(v.completedBy) && inv.compliancequest__SQX_Nonconformance__c == null) {
            for (compliancequest__SQX_Complaint_Task__c t : [SELECT LastModifiedBy.Name, compliancequest__Completion_Date__c
                    FROM compliancequest__SQX_Complaint_Task__c
                    WHERE compliancequest__SQX_Investigation__c = :invId AND compliancequest__Status__c = 'Complete'
                    WITH SYSTEM_MODE ORDER BY compliancequest__Completion_Date__c DESC LIMIT 1]) {
                v.completedBy = t.LastModifiedBy?.Name;
                if (v.completedOn == null) { v.completedOn = t.compliancequest__Completion_Date__c; }
            }
        }
        v.inApproval = inv.compliancequest__Status__c == 'In Approval';
        for (Schema.PicklistEntry p : compliancequest__SQX_Investigation__c.compliancequest__Conclusion__c.getDescribe().getPicklistValues()) {
            if (p.isActive()) { v.conclusions.add(p.getValue()); }
        }
        for (Schema.PicklistEntry p : compliancequest__SQX_Action_Plan__c.compliancequest__Plan_Type__c.getDescribe().getPicklistValues()) {
            if (p.isActive()) { v.planTypes.add(p.getValue()); }
        }

        Id ncId = inv.compliancequest__SQX_Nonconformance__c;
        v.investigator = inv.Owner == null ? null : inv.Owner.Name;
        v.investigatorId = inv.OwnerId != null && inv.OwnerId.getSObjectType() == User.SObjectType ? inv.OwnerId : null;
        if (ncId == null && inv.compliancequest__SQX_Complaint__c != null) {
            // an investigation on a complaint: the complaint's facts, and the investigation's owner or an administrator works on it
            compliancequest__SQX_Complaint__c c = (compliancequest__SQX_Complaint__c) CqRead.first([
                SELECT Id, Name, compliancequest__Complaint_Title__c, compliancequest__Description__c, compliancequest__SQX_Part__c,
                       compliancequest__SQX_Part__r.compliancequest__Part_Number__c, compliancequest__Lot_Number__c,
                       compliancequest__Record_Stage__c, OwnerId, Owner.Name
                FROM compliancequest__SQX_Complaint__c WHERE Id = :inv.compliancequest__SQX_Complaint__c WITH SYSTEM_MODE], List<compliancequest__SQX_Complaint__c>.class);
            if (c != null) {
                v.complaintId = c.Id; v.complaintName = c.Name; v.title = c.compliancequest__Complaint_Title__c; v.description = c.compliancequest__Description__c;
                v.partId = c.compliancequest__SQX_Part__c; v.lot = c.compliancequest__Lot_Number__c;
                v.partNumber = c.compliancequest__SQX_Part__r == null ? null : c.compliancequest__SQX_Part__r.compliancequest__Part_Number__c;
                v.ncStage = c.compliancequest__Record_Stage__c; v.owner = c.Owner == null ? null : c.Owner.Name;
                Boolean open = !v.isComplete && !v.inApproval && inv.compliancequest__Status__c != 'Void';
                v.canWork = open && (CqAccess.isAdmin() || inv.OwnerId == UserInfo.getUserId());
                v.workBlocker = v.canWork ? null : (open ? 'Only the investigator, or an administrator, can change this investigation.' : 'This investigation is ' + inv.compliancequest__Status__c + '.');
                v.canManage = CqAccess.isAdmin() || c.OwnerId == UserInfo.getUserId();
            }
        }
        if (ncId != null) {
            compliancequest__SQX_Nonconformance__c nc = (compliancequest__SQX_Nonconformance__c) CqRead.first([
                SELECT Id, Name, compliancequest__NC_Title__c, compliancequest__Description__c, compliancequest__SQX_Part__c,
                       compliancequest__SQX_Part__r.compliancequest__Part_Number__c, compliancequest__Lot_Number__c,
                       toLabel(compliancequest__Record_Stage__c), Owner.Name, compliancequest__Defective_Quantity__c,
                       compliancequest__Due_Date_Investigation__c, compliancequest__Investigation_Approval__c,
                       compliancequest__Disposition_Required__c, compliancequest__Is_Disposition_Complete__c,
                       compliancequest__SQX_CAPA__c, compliancequest__SQX_CAPA__r.Name
                FROM compliancequest__SQX_Nonconformance__c WHERE Id = :ncId WITH SYSTEM_MODE], List<compliancequest__SQX_Nonconformance__c>.class);
            if (nc == null) { throw new AuraHandledException('The nonconformance for this investigation is not shared with you.'); }
            v.ncId = nc.Id; v.ncName = nc.Name; v.title = nc.compliancequest__NC_Title__c; v.description = nc.compliancequest__Description__c;
            v.partId = nc.compliancequest__SQX_Part__c; v.lot = nc.compliancequest__Lot_Number__c;
            v.partNumber = nc.compliancequest__SQX_Part__r == null ? null : nc.compliancequest__SQX_Part__r.compliancequest__Part_Number__c;
            v.ncStage = nc.compliancequest__Record_Stage__c; v.owner = nc.Owner == null ? null : nc.Owner.Name;
            String[] tr = CqDispositionWorkspace.triage(ncId); v.risk = tr[0]; v.path = tr[1];
            v.defective = nc.compliancequest__Defective_Quantity__c; v.due = nc.compliancequest__Due_Date_Investigation__c;
            v.needsApproval = nc.compliancequest__Investigation_Approval__c == true;
            v.dispositionComplete = nc.compliancequest__Is_Disposition_Complete__c == true;
            v.capaId = nc.compliancequest__SQX_CAPA__c;
            v.capaName = nc.compliancequest__SQX_CAPA__r == null ? null : nc.compliancequest__SQX_CAPA__r.Name;
            v.investigator = inv.Owner == null ? null : inv.Owner.Name;
            CqGuard.Decision gd = CqGuard.check(CqGuard.INVESTIGATE, nc.Name, stageApi(ncId), null, investigatorIds(inv.OwnerId));
            v.canWork = gd.allowed; v.workBlocker = gd.reason;
            v.investigatorId = inv.OwnerId != null && inv.OwnerId.getSObjectType() == User.SObjectType ? inv.OwnerId : null;
            v.canManage = CqAccess.isAdmin() || ncOwner(ncId) == UserInfo.getUserId();

            // what was done with the units, from the completed dispositions: "Scrap 4 · Rework 1"
            Map<String, Decimal> byType = new Map<String, Decimal>();
            Integer dispositions = 0;
            for (compliancequest__SQX_Disposition__c d : (List<compliancequest__SQX_Disposition__c>) CqRead.rows([
                    SELECT compliancequest__Disposition_Type__c, compliancequest__Actual_Quantity_Disposed__c, compliancequest__Disposition_Quantity__c, compliancequest__Status__c
                    FROM compliancequest__SQX_Disposition__c WHERE compliancequest__SQX_Nonconformance__c = :ncId WITH SYSTEM_MODE ORDER BY CreatedDate],
                    List<compliancequest__SQX_Disposition__c>.class)) {
                dispositions++;
                if (d.compliancequest__Status__c != 'Complete') { continue; }
                if (d.compliancequest__Disposition_Type__c == null) { continue; }
                Decimal q = d.compliancequest__Actual_Quantity_Disposed__c != null ? d.compliancequest__Actual_Quantity_Disposed__c : d.compliancequest__Disposition_Quantity__c;
                Decimal had = byType.containsKey(d.compliancequest__Disposition_Type__c) ? byType.get(d.compliancequest__Disposition_Type__c) : 0;
                byType.put(d.compliancequest__Disposition_Type__c, had + (q == null ? 0 : q));
            }
            v.dispositionRequired = nc.compliancequest__Disposition_Required__c == true || dispositions > 0;
            List<String> parts = new List<String>();
            for (String t : byType.keySet()) { parts.add(t + ' ' + byType.get(t).stripTrailingZeros().toPlainString()); }
            v.dispositionText = parts.isEmpty() ? null : String.join(parts, ' · ');

            // an investigation response that CQ has not finished yet: submitted and waiting (approval or CQ's background step)
            for (compliancequest__SQX_Response_Inclusion__c x : (List<compliancequest__SQX_Response_Inclusion__c>) CqRead.rows([
                    SELECT compliancequest__SQX_Response__r.Name, compliancequest__SQX_Response__r.compliancequest__Status__c,
                           compliancequest__SQX_Response__r.LastModifiedDate
                    FROM compliancequest__SQX_Response_Inclusion__c
                    WHERE compliancequest__SQX_Investigation__c = :invId AND compliancequest__Type__c = 'Investigation'
                    WITH SYSTEM_MODE ORDER BY CreatedDate DESC LIMIT 1], List<compliancequest__SQX_Response_Inclusion__c>.class)) {
                if (x.compliancequest__SQX_Response__r == null) { continue; }
                String rs = x.compliancequest__SQX_Response__r.compliancequest__Status__c;
                if (reopenedSince(inv.compliancequest__Status__c, inv.LastModifiedDate, rs, x.compliancequest__SQX_Response__r.LastModifiedDate)) { continue; }
                v.responseName = x.compliancequest__SQX_Response__r.Name;
                if (rs == 'In Approval') { v.inApproval = true; }
                v.submitted = rs == 'In Approval' || rs == 'Completed';
            }
            v.openActions = [SELECT COUNT() FROM compliancequest__SQX_Action__c WHERE compliancequest__SQX_Nonconformance__c = :ncId AND compliancequest__Status__c = 'Open' WITH SYSTEM_MODE];
        }

        for (compliancequest__SQX_Root_Cause__c r : (List<compliancequest__SQX_Root_Cause__c>) CqRead.rows([
                SELECT Id, toLabel(compliancequest__Category__c), compliancequest__SQX_Root_Cause_Code__r.Name, compliancequest__Description__c, compliancequest__Verified__c
                FROM compliancequest__SQX_Root_Cause__c WHERE compliancequest__SQX_Investigation__c = :invId WITH SYSTEM_MODE ORDER BY CreatedDate],
                List<compliancequest__SQX_Root_Cause__c>.class)) {
            Cause c = new Cause();
            c.id = r.Id; c.category = r.compliancequest__Category__c; c.description = r.compliancequest__Description__c;
            c.code = r.compliancequest__SQX_Root_Cause_Code__r == null ? null : r.compliancequest__SQX_Root_Cause_Code__r.Name;
            c.verified = r.compliancequest__Verified__c == true;
            v.causes.add(c);
        }
        for (compliancequest__SQX_Action_Plan__c a : (List<compliancequest__SQX_Action_Plan__c>) CqRead.rows([
                SELECT Id, compliancequest__Title__c, compliancequest__Plan_Type__c, compliancequest__Description__c, compliancequest__Due_Date__c,
                       compliancequest__SQX_User__c, compliancequest__SQX_User__r.Name
                FROM compliancequest__SQX_Action_Plan__c WHERE compliancequest__SQX_Investigation__c = :invId WITH SYSTEM_MODE ORDER BY CreatedDate],
                List<compliancequest__SQX_Action_Plan__c>.class)) {
            v.plans.add(plan(a));
        }
        for (compliancequest__SQX_Investigation_Tool__c t : (List<compliancequest__SQX_Investigation_Tool__c>) CqRead.rows([
                SELECT Id, Name, RecordType.Name, compliancequest__Status__c
                FROM compliancequest__SQX_Investigation_Tool__c WHERE compliancequest__SQX_Investigation__c = :invId WITH SYSTEM_MODE ORDER BY CreatedDate],
                List<compliancequest__SQX_Investigation_Tool__c>.class)) {
            Tool x = new Tool();
            x.id = t.Id; x.name = t.Name; x.type = t.RecordType == null ? null : t.RecordType.Name; x.status = t.compliancequest__Status__c;
            v.tools.add(x);
        }
        return v;
    }

    static Plan plan(compliancequest__SQX_Action_Plan__c a) {
        Plan p = new Plan();
        p.id = a.Id; p.title = a.compliancequest__Title__c; p.type = a.compliancequest__Plan_Type__c; p.description = a.compliancequest__Description__c;
        p.due = a.compliancequest__Due_Date__c; p.userId = a.compliancequest__SQX_User__c;
        p.userName = a.compliancequest__SQX_User__r == null ? null : a.compliancequest__SQX_User__r.Name;
        return p;
    }

    /** Saves the Actions step: each row becomes (or updates) a CQ action plan; plans removed from the list are deleted. */
    @AuraEnabled
    public static List<Plan> saveActions(Id recordId, String payload) {
        Id invId = forWork(recordId);
        refuseIfDone(invId);
        List<Object> raw = String.isBlank(payload) ? new List<Object>() : (List<Object>) JSON.deserializeUntyped(payload);
        Set<String> types = new Set<String>();
        for (Schema.PicklistEntry p : compliancequest__SQX_Action_Plan__c.compliancequest__Plan_Type__c.getDescribe().getPicklistValues()) { types.add(p.getValue()); }
        // a complaint investigation may add any plan type (Lou, 3 Dec): corrective and preventive actions have no CAPA to go to here
        Boolean onNc = [SELECT COUNT() FROM compliancequest__SQX_Investigation__c WHERE Id = :invId AND compliancequest__SQX_Nonconformance__c != null WITH SYSTEM_MODE] > 0;
        // CQ approves the plans when the investigation is first completed (they became actions) and refuses changes to them after a reopen
        Map<Id, compliancequest__SQX_Action_Plan__c> approved = new Map<Id, compliancequest__SQX_Action_Plan__c>();
        for (compliancequest__SQX_Action_Plan__c a : [
                SELECT Id, Name, compliancequest__Title__c, compliancequest__Plan_Type__c, compliancequest__Description__c, compliancequest__Due_Date__c, compliancequest__SQX_User__c
                FROM compliancequest__SQX_Action_Plan__c WHERE compliancequest__SQX_Investigation__c = :invId AND compliancequest__Approved__c = true WITH SYSTEM_MODE]) {
            approved.put(a.Id, a);
        }
        List<compliancequest__SQX_Action_Plan__c> keep = new List<compliancequest__SQX_Action_Plan__c>();
        Set<Id> kept = new Set<Id>();
        Integer n = 0;
        for (Object o : raw) {
            Map<String, Object> m = (Map<String, Object>) o;
            n++;
            String title = str(m.get('title'));
            String type = str(m.get('type'));
            String due = str(m.get('due'));
            String label = 'Action ' + n + ': ';
            if (String.isBlank(title)) { throw new AuraHandledException(label + 'enter what is to be done.'); }
            if (!types.contains(type)) { throw new AuraHandledException(label + 'choose Correction, Corrective or Preventive.'); }
            if (onNc && String.isBlank(str(m.get('id'))) && type != CORRECTION) {
                throw new AuraHandledException(label + 'only corrections can be added on a nonconformance. To remove the cause, escalate to a CAPA.');
            }
            if (String.isBlank(due)) { throw new AuraHandledException(label + 'enter a due date.'); }
            compliancequest__SQX_Action_Plan__c a = new compliancequest__SQX_Action_Plan__c(
                compliancequest__Title__c = title.left(255), compliancequest__Plan_Type__c = type,
                compliancequest__Description__c = String.isBlank(str(m.get('description'))) ? title : str(m.get('description')),
                compliancequest__Due_Date__c = Date.valueOf(due));
            String userId = str(m.get('userId'));
            a.compliancequest__SQX_User__c = String.isBlank(userId) ? UserInfo.getUserId() : (Id) userId;
            String id = str(m.get('id'));
            if (String.isBlank(id)) { a.compliancequest__SQX_Investigation__c = invId; } else { a.Id = (Id) id; kept.add(a.Id); }
            compliancequest__SQX_Action_Plan__c was = a.Id == null ? null : approved.get(a.Id);
            if (was != null) {
                if (was.compliancequest__Title__c != a.compliancequest__Title__c || was.compliancequest__Plan_Type__c != a.compliancequest__Plan_Type__c
                        || was.compliancequest__Due_Date__c != a.compliancequest__Due_Date__c || was.compliancequest__SQX_User__c != a.compliancequest__SQX_User__c) {
                    throw new AuraHandledException(label + approvedText(was));
                }
                continue;   // unchanged: CQ keeps it as it is
            }
            keep.add(a);
        }
        for (compliancequest__SQX_Action_Plan__c a : approved.values()) {
            if (!kept.contains(a.Id)) { throw new AuraHandledException(approvedText(a)); }
        }
        List<compliancequest__SQX_Action_Plan__c> gone = [
            SELECT Id FROM compliancequest__SQX_Action_Plan__c WHERE compliancequest__SQX_Investigation__c = :invId AND Id NOT IN :kept WITH USER_MODE];
        try {
            if (!gone.isEmpty()) { delete as user gone; }
            upsert as user keep;
        } catch (DmlException e) {
            throw new AuraHandledException('The actions were not saved: ' + e.getDmlMessage(0));
        } catch (SecurityException e) {
            throw new AuraHandledException('The actions were not saved: ' + CqSave.DENIED);
        }
        List<Plan> out = new List<Plan>();
        for (compliancequest__SQX_Action_Plan__c a : (List<compliancequest__SQX_Action_Plan__c>) CqRead.rows([
                SELECT Id, compliancequest__Title__c, compliancequest__Plan_Type__c, compliancequest__Description__c, compliancequest__Due_Date__c,
                       compliancequest__SQX_User__c, compliancequest__SQX_User__r.Name
                FROM compliancequest__SQX_Action_Plan__c WHERE compliancequest__SQX_Investigation__c = :invId WITH SYSTEM_MODE ORDER BY CreatedDate],
                List<compliancequest__SQX_Action_Plan__c>.class)) {
            out.add(plan(a));
        }
        return out;
    }

    /**
     * Complete Investigation (or Submit for Approval when the NC needs investigation approval): saves the actions,
     * conclusion and summary, then submits the investigation through a CQ response as described at the top.
     * comment and password are the investigator's signature, used only when CQ's policy asks for one.
     */
    @AuraEnabled
    public static Result completeInvestigation(Id recordId, String conclusion, String summary, String actionsPayload,
                                               String comment, String password) {
        Id invId = forWork(recordId);   // the investigator or an administrator, with the Analyst role, in Disposition / Investigate
        refuseIfDone(invId);
        if (String.isBlank(conclusion)) { throw new AuraHandledException('Choose a conclusion.'); }
        if (String.isBlank(summary)) { throw new AuraHandledException('Write the investigation summary.'); }
        compliancequest__SQX_Investigation__c inv = [
            SELECT Id, compliancequest__Status__c, compliancequest__SQX_Nonconformance__c, compliancequest__SQX_Nonconformance__r.Name,
                   compliancequest__SQX_Nonconformance__r.compliancequest__Investigation_Approval__c
            FROM compliancequest__SQX_Investigation__c WHERE Id = :invId WITH USER_MODE];
        if (inv.compliancequest__SQX_Nonconformance__c == null) { return completeForComplaint(invId, inv.compliancequest__Status__c, conclusion, summary, actionsPayload); }
        refuseWhileDispositionsOpen(inv.compliancequest__SQX_Nonconformance__c, inv.compliancequest__SQX_Nonconformance__r.Name);

        Result res = new Result();
        res.needsApproval = inv.compliancequest__SQX_Nonconformance__r.compliancequest__Investigation_Approval__c == true;
        Savepoint sp = Database.setSavepoint();
        // the investigator signs for this conclusion, its root causes and actions, before anything is saved (the password goes straight to CQ)
        CqNcSignable.signing = signedFor(invId, conclusion, actionsPayload);
        try {
            res.signed = CqEsign.sign(inv.compliancequest__SQX_Nonconformance__c, SIGN_ACTION, comment, password, true);
        } catch (AuraHandledException e) {
            Database.rollback(sp);
            throw e;
        }
        try {
            if (actionsPayload != null) { saveActions(invId, actionsPayload); }
            // 1. open a Draft investigation, as CQ's Perform Investigation does
            if (inv.compliancequest__Status__c == 'Draft') {
                update as user new compliancequest__SQX_Investigation__c(Id = invId, compliancequest__Activity_Code__c = INITIATE);
            }
            // 2. the conclusion and summary; then any open analysis tool, since CQ refuses to submit with one open
            update as user new compliancequest__SQX_Investigation__c(Id = invId, compliancequest__Conclusion__c = conclusion,
                compliancequest__Investigation_Summary__c = CqInvestigationSummary.toHtml(summary));
            for (compliancequest__SQX_Investigation_Tool__c t : [
                    SELECT Id, Name FROM compliancequest__SQX_Investigation_Tool__c
                    WHERE compliancequest__SQX_Investigation__c = :invId AND compliancequest__Status__c != 'Complete' WITH USER_MODE]) {
                update as user new compliancequest__SQX_Investigation_Tool__c(Id = t.Id, compliancequest__Activity_Code__c = COMPLETE);
                res.toolsCompleted.add(t.Name);
            }
            // 3. a response that publishes the investigation, submitted
            compliancequest__SQX_Finding_Response__c r = new compliancequest__SQX_Finding_Response__c(
                compliancequest__SQX_Nonconformance__c = inv.compliancequest__SQX_Nonconformance__c,
                compliancequest__Response_Type__c = 'Investigation', compliancequest__Response_Summary__c = summary.left(255));
            insert as user r;
            insert as user new compliancequest__SQX_Response_Inclusion__c(compliancequest__SQX_Response__c = r.Id, compliancequest__Type__c = 'Investigation',
                compliancequest__SQX_Investigation__c = invId, compliancequest__Inclusion_Reason__c = 'Publish');
            update as user new compliancequest__SQX_Finding_Response__c(Id = r.Id, compliancequest__Activity_Code__c = SUBMIT,
                compliancequest__Activity_Comment__c = res.needsApproval ? 'Submitted for approval from the CQ.AI Investigation workspace' : 'Completed from the CQ.AI Investigation workspace');
            res.responseName = [SELECT Name FROM compliancequest__SQX_Finding_Response__c WHERE Id = :r.Id WITH USER_MODE].Name;
        } catch (DmlException e) {
            Database.rollback(sp);
            throw new AuraHandledException('The investigation was not submitted: ' + e.getDmlMessage(0));
        } catch (SecurityException e) {
            Database.rollback(sp);
            throw new AuraHandledException('The investigation was not submitted: ' + CqSave.DENIED);
        }
        return res;
    }

    /**
     * A complaint investigation (probed on a real complaint, 3 Dec): no response and no approval. CQ completes it in the same
     * request: the investigation goes to Completed, its Investigation task on the complaint to Complete, and the complaint's
     * Primary Investigation is set. Same order as for an NC: initiate a Draft, save conclusion and summary, close open tools, complete.
     */
    static Result completeForComplaint(Id invId, String status, String conclusion, String summary, String actionsPayload) {
        Result res = new Result();
        Savepoint sp = Database.setSavepoint();
        try {
            if (actionsPayload != null) { saveActions(invId, actionsPayload); }
            if (status == 'Draft') {
                update as user new compliancequest__SQX_Investigation__c(Id = invId, compliancequest__Activity_Code__c = INITIATE);
            }
            update as user new compliancequest__SQX_Investigation__c(Id = invId, compliancequest__Conclusion__c = conclusion,
                compliancequest__Investigation_Summary__c = CqInvestigationSummary.toHtml(summary));
            for (compliancequest__SQX_Investigation_Tool__c t : [
                    SELECT Id, Name FROM compliancequest__SQX_Investigation_Tool__c
                    WHERE compliancequest__SQX_Investigation__c = :invId AND compliancequest__Status__c != 'Complete' WITH USER_MODE]) {
                update as user new compliancequest__SQX_Investigation_Tool__c(Id = t.Id, compliancequest__Activity_Code__c = COMPLETE);
                res.toolsCompleted.add(t.Name);
            }
            update as user new compliancequest__SQX_Investigation__c(Id = invId, compliancequest__Activity_Code__c = COMPLETE,
                compliancequest__Activity_Comment__c = 'Completed from the CQ.AI Investigation workspace');
        } catch (DmlException e) {
            Database.rollback(sp);
            throw new AuraHandledException('The investigation was not completed: ' + e.getDmlMessage(0));
        } catch (SecurityException e) {
            Database.rollback(sp);
            throw new AuraHandledException('The investigation was not completed: ' + CqSave.DENIED);
        }
        return res;
    }

    /** An open disposition on the NC, as the Conclusion step lists it. */
    public class OpenDisposition {
        @AuraEnabled public Id id; @AuraEnabled public String name; @AuraEnabled public String lot; @AuraEnabled public Decimal qty;
        @AuraEnabled public String status; @AuraEnabled public Date due; @AuraEnabled public Id assigneeId; @AuraEnabled public String assignee;
        @AuraEnabled public Boolean mine = false;
    }
    public class OpenList {
        @AuraEnabled public String ncName;
        @AuraEnabled public List<OpenDisposition> items = new List<OpenDisposition>();
        @AuraEnabled public Boolean canRemind = false;   // the NC owner with CQ.AI NC Implement, and CQ's notification type exists
    }

    /** The NC's dispositions that are still open: the investigation cannot be completed until they are done. */
    @AuraEnabled
    public static OpenList openDispositions(Id recordId) {
        Id invId = investigationFor(recordId);
        compliancequest__SQX_Investigation__c inv = (compliancequest__SQX_Investigation__c) CqRead.first([
                SELECT compliancequest__SQX_Nonconformance__c, compliancequest__SQX_Nonconformance__r.Name,
                compliancequest__SQX_Nonconformance__r.OwnerId FROM compliancequest__SQX_Investigation__c WHERE Id = :invId WITH SYSTEM_MODE],
                List<compliancequest__SQX_Investigation__c>.class);
        OpenList out = new OpenList();
        Id ncId = inv == null ? null : inv.compliancequest__SQX_Nonconformance__c;
        if (ncId == null || inv.compliancequest__SQX_Nonconformance__r == null) { return out; }
        out.ncName = inv.compliancequest__SQX_Nonconformance__r.Name;
        Id me = UserInfo.getUserId();
        for (CqImplementWorkspace.Disposition d : CqImplementWorkspace.dispositions(ncId, me)) {
            if (!d.open) { continue; }
            OpenDisposition o = new OpenDisposition();
            o.id = d.id; o.name = d.name; o.lot = d.lot; o.qty = d.left != null ? d.left : d.qty; o.status = d.status; o.due = d.due;
            o.assigneeId = d.assigneeId; o.assignee = d.assignee; o.mine = d.mine;
            out.items.add(o);
        }
        out.canRemind = (inv.compliancequest__SQX_Nonconformance__r.OwnerId == me || CqAccess.isAdmin()) && CqAccess.has(CqAccess.IMPLEMENT);
        return out;
    }

    /** The NC owner nudges a dispositioner from the Conclusion step: the same reminder as on the Implement page. */
    @AuraEnabled
    public static String remindDisposition(Id dispositionId) {
        return CqImplementWorkspace.sendReminder(dispositionId).message;
    }

    /** Refuses while a disposition on the NC is open: CQ could not complete it once the NC moves to Implement. */
    static void refuseWhileDispositionsOpen(Id ncId, String ncName) {
        List<String> open = new List<String>();
        for (CqImplementWorkspace.Disposition d : CqImplementWorkspace.dispositions(ncId, UserInfo.getUserId())) {
            if (d.open) { open.add((d.lot == null ? d.name : 'lot ' + d.lot) + (d.assignee == null ? '' : ' (' + d.assignee + ')')); }
        }
        if (open.isEmpty()) { return; }
        String m = ncName + ' cannot move to Implement yet: the disposition' + (open.size() == 1 ? ' for ' : 's for ') + String.join(open, ', ')
            + (open.size() == 1 ? ' is' : ' are') + ' still open. CQ completes a disposition only before Implement, so finish it first.';
        AuraHandledException e = new AuraHandledException(m);
        e.setMessage(m);
        throw e;
    }

    /** What the investigator's signature covers, as recorded with it: the conclusion, the root causes and the actions. */
    @TestVisible
    static String signedFor(Id invId, String conclusion, String actionsPayload) {
        List<String> causes = new List<String>();
        for (compliancequest__SQX_Root_Cause__c r : [
                SELECT compliancequest__SQX_Root_Cause_Code__r.Name, compliancequest__Description__c
                FROM compliancequest__SQX_Root_Cause__c WHERE compliancequest__SQX_Investigation__c = :invId WITH USER_MODE ORDER BY CreatedDate LIMIT 20]) {
            String c = r.compliancequest__SQX_Root_Cause_Code__r != null ? r.compliancequest__SQX_Root_Cause_Code__r.Name : r.compliancequest__Description__c;
            if (String.isNotBlank(c)) { causes.add(c.stripHtmlTags().left(80)); }
        }
        Integer actions = 0;
        if (actionsPayload != null) {
            Object raw = JSON.deserializeUntyped(actionsPayload);
            if (raw instanceof List<Object>) { actions = ((List<Object>) raw).size(); }
        } else {
            actions = [SELECT COUNT() FROM compliancequest__SQX_Action_Plan__c WHERE compliancequest__SQX_Investigation__c = :invId WITH USER_MODE];
        }
        String s = 'conclusion ' + conclusion
            + '; root cause' + (causes.size() == 1 ? ' ' : 's ') + (causes.isEmpty() ? 'none recorded' : String.join(causes, ', '))
            + '; ' + actions + (actions == 1 ? ' action' : ' actions');
        return s.left(1000);
    }

    /**
     * The NC owner (or an administrator) nudges the investigator (board 8, Lou 29 Nov): CQ's task notification, as for
     * dispositions and corrections.
     */
    @AuraEnabled
    public static String remindInvestigator(Id recordId) {
        Id invId = investigationFor(recordId);
        compliancequest__SQX_Investigation__c inv = invRow(invId);
        requireManager(inv);
        if (inv.OwnerId == null || inv.OwnerId.getSObjectType() != User.SObjectType) { fail('Nobody is named as the investigator yet.'); }
        String due = inv.compliancequest__SQX_Nonconformance__r.compliancequest__Due_Date_Investigation__c == null ? ''
            : ', due ' + inv.compliancequest__SQX_Nonconformance__r.compliancequest__Due_Date_Investigation__c.format();
        CqTriageNext.notifyAs(inv.compliancequest__SQX_Nonconformance__c, inv.OwnerId, ('Reminder: ' + inv.Name + due).left(250),
            UserInfo.getName() + ' asks you to complete the investigation of ' + inv.compliancequest__SQX_Nonconformance__r.Name + '.');
        return 'Reminder sent to ' + inv.Owner.Name + '.';
    }

    /** The NC owner (or an administrator) gives the investigation to another analyst: its owner, kept on the NC, with a notification. */
    @AuraEnabled
    public static String changeInvestigator(Id recordId, Id userId) {
        Id invId = investigationFor(recordId);
        compliancequest__SQX_Investigation__c inv = invRow(invId);
        requireManager(inv);
        refuseIfDone(invId);
        String why = CqTriageNext.investigatorProblem(userId);
        if (why != null) { fail(why); }
        if (userId == inv.OwnerId) { return inv.Owner.Name + ' is already the investigator.'; }
        Id ncId = inv.compliancequest__SQX_Nonconformance__c;
        try {
            Database.update(new compliancequest__SQX_Investigation__c(Id = invId, OwnerId = userId), true, AccessLevel.SYSTEM_MODE);
            Database.update(new compliancequest__SQX_Nonconformance__c(Id = ncId, Triage_Investigator_Id__c = userId), false, AccessLevel.SYSTEM_MODE);
        } catch (DmlException e) {
            fail('The investigator was not changed: ' + e.getDmlMessage(0));
        }
        String name = [SELECT Name FROM User WHERE Id = :userId WITH SYSTEM_MODE].Name;
        if (userId != UserInfo.getUserId()) {
            CqTriageNext.notifyAs(ncId, userId, 'Investigation assigned: ' + inv.Name,
                UserInfo.getName() + ' gave you the investigation of ' + inv.compliancequest__SQX_Nonconformance__r.Name + '.');
        }
        return name + ' is now the investigator.';
    }

    static compliancequest__SQX_Investigation__c invRow(Id invId) {
        List<compliancequest__SQX_Investigation__c> r = [SELECT Id, Name, OwnerId, Owner.Name, compliancequest__SQX_Nonconformance__c,
                compliancequest__SQX_Nonconformance__r.Name, compliancequest__SQX_Nonconformance__r.OwnerId,
                compliancequest__SQX_Nonconformance__r.compliancequest__Due_Date_Investigation__c
            FROM compliancequest__SQX_Investigation__c WHERE Id = :invId WITH SYSTEM_MODE];
        if (r.isEmpty() || r[0].compliancequest__SQX_Nonconformance__c == null) { fail('This investigation is not on a nonconformance.'); }
        return r[0];
    }
    static void requireManager(compliancequest__SQX_Investigation__c inv) {
        if (!CqAccess.isAdmin() && inv.compliancequest__SQX_Nonconformance__r.OwnerId != UserInfo.getUserId()) {
            fail('Only the NC owner or an administrator can do this.');
        }
    }
    static Id ncOwner(Id ncId) {
        for (compliancequest__SQX_Nonconformance__c n : [SELECT OwnerId FROM compliancequest__SQX_Nonconformance__c WHERE Id = :ncId WITH SYSTEM_MODE]) { return n.OwnerId; }
        return null;
    }
    static void fail(String m) { AuraHandledException e = new AuraHandledException(m); e.setMessage(m); throw e; }

    static String stageApi(Id ncId) {
        for (compliancequest__SQX_Nonconformance__c n : [SELECT compliancequest__Record_Stage__c FROM compliancequest__SQX_Nonconformance__c WHERE Id = :ncId WITH SYSTEM_MODE]) {
            return n.compliancequest__Record_Stage__c;
        }
        return null;
    }

    static void refuseIfDone(Id invId) {
        compliancequest__SQX_Investigation__c inv = [SELECT compliancequest__Status__c, LastModifiedDate FROM compliancequest__SQX_Investigation__c WHERE Id = :invId WITH USER_MODE];
        if (inv.compliancequest__Status__c == 'Completed' || inv.compliancequest__Status__c == 'In Approval' || inv.compliancequest__Status__c == 'Void') {
            throw new AuraHandledException('This investigation is ' + inv.compliancequest__Status__c + ', so it can no longer be changed here.');
        }
        for (compliancequest__SQX_Response_Inclusion__c x : [SELECT compliancequest__SQX_Response__r.compliancequest__Status__c, compliancequest__SQX_Response__r.LastModifiedDate
                FROM compliancequest__SQX_Response_Inclusion__c
                WHERE compliancequest__SQX_Investigation__c = :invId AND compliancequest__Type__c = 'Investigation'
                  AND compliancequest__SQX_Response__r.compliancequest__Status__c IN ('In Approval', 'Completed') WITH USER_MODE]) {
            if (!reopenedSince(inv.compliancequest__Status__c, inv.LastModifiedDate, x.compliancequest__SQX_Response__r.compliancequest__Status__c, x.compliancequest__SQX_Response__r.LastModifiedDate)) {
                throw new AuraHandledException('This investigation has already been submitted.');
            }
        }
    }

    /** CQ's Reopen Investigation leaves the old completed response in place and sets the investigation back to Open.
     *  A completed response older than the investigation's last change on an open investigation is from before a reopen. */
    @TestVisible
    static Boolean reopenedSince(String invStatus, Datetime invModified, String responseStatus, Datetime responseModified) {
        if (responseStatus != 'Completed' || invStatus == 'Completed') { return false; }
        return invModified != null && responseModified != null && invModified > responseModified;
    }

    /** Why an approved plan cannot be changed or removed here. */
    static String approvedText(compliancequest__SQX_Action_Plan__c a) {
        return a.Name + ' (' + a.compliancequest__Title__c + ') became an action when the investigation was first completed, so CQ keeps it as it is. '
            + 'Change or cancel that action in Implement instead.';
    }

    static String str(Object o) { return o == null ? null : String.valueOf(o); }
}
