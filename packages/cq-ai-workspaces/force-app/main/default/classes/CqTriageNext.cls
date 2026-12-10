/**
 * CqTriageNext: the Next Steps step of CQ.AI Triage, and Complete triage.
 *
 * getNext() gives what the step shows: whether CQ.AI suggests a disposition and an investigation (and why),
 * the default due dates, and the Nonconformance approval matrices (CQ's Approval Matrix records) with which
 * approvals each covers. Default NC is picked unless the user changes it.
 *
 * completeTriage() saves our triage (CqTriageAssistant.saveTriage), then fills in CQ's own Completing Triage
 * fields and runs CQ's Complete Triage, so CQ moves the NC to Disposition / Investigate by its own rules.
 * If CQ refuses, the triage stays saved and the reason comes back as a warning.
 *
 * If a queue still owns the NC (new NCs go to a queue, CqNcAutoTriage), the person completing triage becomes the owner.
 *
 * The investigator (Lou 29 Nov): an analyst picked in Next Steps (investigators()). They become the owner of the
 * investigation CQ makes at Complete Triage, and get a notification; the NC owner stays. Kept on Triage_Investigator_Id__c.
 *
 * startTriage() moves an older Draft NC to Triage the moment someone starts triage in the workspace (new NCs are
 * already in Triage when created).
 *
 * Defaults live here until the NC settings page exists. E-signature: when CQ's policy for completing triage asks for one
 * (board 28, Lou 29 Nov), the workspace signs in a pop-up and calls completeTriageSigned; completeTriage refuses unsigned.
 */
public with sharing class CqTriageNext {
    public static final Integer CONTAINMENT_DAYS = 5;
    public static final Integer DISPOSITION_DAYS = 5;
    public static final Integer INVESTIGATION_DAYS = 60;
    public static final String DEFAULT_MATRIX = 'Default NC';
    public static final String MATRIX_TYPE = 'Nonconformance';
    public static final String INVESTIGATION_LEVEL = 'NC Investigation';
    public static final String COMPLETE_TRIAGE = 'takeownershipandinitiate';
    public static final String SUBMIT = 'submit';

    public class Matrix {
        @AuraEnabled public Id id; @AuraEnabled public String name;
        @AuraEnabled public Boolean disp = false; @AuraEnabled public Boolean inv = false;
    }
    public class Next {
        @AuraEnabled public String dispSuggest;      // 'req' or 'no'
        @AuraEnabled public String dispWhy;
        @AuraEnabled public String invSuggest;       // 'inv' or 'log'
        @AuraEnabled public String invWhy;
        @AuraEnabled public Date containmentDue; @AuraEnabled public Date dispDue; @AuraEnabled public Date invDue;
        @AuraEnabled public Id defaultMatrixId;
        @AuraEnabled public List<Matrix> matrices = new List<Matrix>();
        @AuraEnabled public CqTriageRepeat.Repeat repeat;   // the problem happened before after a CAPA closed
        @AuraEnabled public String capaWhy;                 // why Escalate to CAPA is suggested
    }
    public class Choice {
        public String risk; public String notes; public Integer severity;
        public Boolean containment; public List<String> containmentTitles; public String containmentDue;
        public Boolean disposition; public String dispositionDue; public Boolean dispositionApproval;
        public Boolean investigate; public String investigationDue; public Boolean investigationApproval;
        public Id matrixId;
        public String dispositionNote; public String investigationNote;     // optional: instructions for the disposer, what the investigator should look into
        public Id dispositionerId;      // who the dispositions go to (CQ's Assignee); blank is the person completing triage
        public Id investigatorId;       // who gets the investigation (its owner): an analyst; blank is the person completing triage
        public String repeatDecision; public String repeatReason; public Id repeatOfId; public Id repeatCapaId;
    }
    public static final List<String> REPEAT_DECISIONS = new List<String>{ 'Escalate to CAPA', 'Link to Earlier CAPA', 'Not Needed' };
    public class Done {
        @AuraEnabled public String risk; @AuraEnabled public String path;
        @AuraEnabled public List<String> created = new List<String>();
        @AuraEnabled public Boolean moved = false;
        @AuraEnabled public String warning;
    }

    @AuraEnabled
    public static Next getNext(Id recordId) {
        compliancequest__SQX_Nonconformance__c nc = ((List<compliancequest__SQX_Nonconformance__c>) CqRead.rows([
            SELECT compliancequest__Lot_Number__c, compliancequest__Defective_Quantity__c
            FROM compliancequest__SQX_Nonconformance__c WHERE Id = :recordId WITH SYSTEM_MODE], List<compliancequest__SQX_Nonconformance__c>.class))[0];
        Next n = new Next();
        n.containmentDue = Date.today().addDays(CONTAINMENT_DAYS);
        n.dispDue = Date.today().addDays(DISPOSITION_DAYS);
        n.invDue = Date.today().addDays(INVESTIGATION_DAYS);

        // Disposition: something has to be decided when units are defective or stock of the lot is on hand
        Decimal defective = nc.compliancequest__Defective_Quantity__c;
        Decimal onHand = 0;
        String lot = nc.compliancequest__Lot_Number__c;
        if (lot != null) {
            CqLotStock.Stock st = CqLotStock.forLots(new Set<String>{ lot }).get(lot);
            if (st != null && st.total != null) { onHand = st.total; }
        }
        List<String> why = new List<String>();
        if (defective != null && defective > 0) { why.add(num(defective) + (defective == 1 ? ' unit is' : ' units are') + ' defective'); }
        if (onHand > 0) { why.add(num(onHand) + ' units of lot ' + lot + ' are on hand'); }
        if (!why.isEmpty()) {
            n.dispSuggest = 'req';
            n.dispWhy = String.join(why, ' and ') + '.';
        } else {
            n.dispSuggest = 'no';
            n.dispWhy = (defective == null ? 'No defective quantity is recorded' : 'No units are recorded as defective')
                + (lot == null ? ' and no lot is set.' : ' and no stock of lot ' + lot + ' is on hand.');
        }

        // Investigation: needed when the risk is Medium or High, or the problem repeats on the part
        CqTriageRisk.Risk rr = CqTriageRisk.getRisk(recordId);
        Integer score = rr.severity * rr.likelihood;
        String level = rr.escaped ? 'High' : CqTriageRisk.band(score);
        Integer repeats = rr.count == null ? 0 : rr.count;
        Boolean again = rr.repeat != null && rr.repeat.found == true;
        if (level != 'Low' || repeats > 0 || again) {
            n.invSuggest = 'inv';
            List<String> w = new List<String>();
            if (level != 'Low') { w.add('Risk is ' + level + ' (score ' + score + ' of 25)'); }
            if (again) { w.add('the same problem happened before (' + rr.repeat.ncName + ')'); }
            if (repeats > 0) { w.add(repeats + ' other ' + (repeats == 1 ? 'NC was' : 'NCs were') + ' raised on this part in the last ' + CqTriageRisk.WINDOW_DAYS + ' days'); }
            n.invWhy = String.join(w, ' and ') + '.';
        } else {
            n.invSuggest = 'log';
            n.invWhy = 'Risk is Low (score ' + score + ' of 25) and no other NCs were raised on this part in the last ' + CqTriageRisk.WINDOW_DAYS + ' days.';
        }

        if (again) {
            n.repeat = rr.repeat;
            n.capaWhy = 'The same problem came back after ' + rr.repeat.capaName
                + (rr.repeat.effective ? ' was marked effective' : ' closed')
                + ', so that fix did not deal with why it happened. An investigation of this NC alone would likely repeat the same fix.';
        }
        n.matrices = matrices();
        for (Matrix m : n.matrices) { if (m.name == DEFAULT_MATRIX) { n.defaultMatrixId = m.id; } }
        return n;
    }

    /** CQ's Approval Matrix records for nonconformances, with the approvals each covers. */
    public static List<Matrix> matrices() {
        List<Matrix> out = new List<Matrix>();
        Schema.RecordTypeInfo rt = Schema.SObjectType.compliancequest__SQX_Approval_Matrix__c.getRecordTypeInfosByDeveloperName().get(MATRIX_TYPE);
        Id rtId = rt == null ? null : rt.getRecordTypeId();
        for (compliancequest__SQX_Approval_Matrix__c a : ((List<compliancequest__SQX_Approval_Matrix__c>) CqRead.rows([
                SELECT Id, Name,
                       (SELECT compliancequest__Disposition_Approval__c, compliancequest__Investigation_Approval__c FROM compliancequest__SQX_Approval_Matrix_Steps__r)
                FROM compliancequest__SQX_Approval_Matrix__c WHERE RecordTypeId = :rtId WITH SYSTEM_MODE ORDER BY Name LIMIT 200], List<compliancequest__SQX_Approval_Matrix__c>.class))) {
            Matrix m = new Matrix(); m.id = a.Id; m.name = a.Name;
            for (compliancequest__SQX_Approval_Matrix_Step__c s : a.compliancequest__SQX_Approval_Matrix_Steps__r) {
                if (s.compliancequest__Disposition_Approval__c == true) { m.disp = true; }
                if (s.compliancequest__Investigation_Approval__c == true) { m.inv = true; }
            }
            out.add(m);
        }
        return out;
    }

    @AuraEnabled
    public static Done completeTriage(Id recordId, String payload) { return complete(recordId, payload, null, null); }

    /** Complete triage with the signer's electronic signature, when CQ's policy for completing triage asks for one. */
    @AuraEnabled
    public static Done completeTriageSigned(Id recordId, String payload, String comment, String password) {
        return complete(recordId, payload, comment, password);
    }

    static Done complete(Id recordId, String payload, String comment, String password) {
        CqGuard.require(CqGuard.TRIAGE, recordId, null);   // the Coordinator role, in Draft or Triage (NC Roles Standard)
        Choice c = (Choice) JSON.deserialize(payload, Choice.class);
        Boolean disp = c.disposition == true; Boolean inv = c.investigate == true;
        Boolean dispAppr = disp && c.dispositionApproval == true; Boolean invAppr = inv && c.investigationApproval == true;
        if (c.disposition == null) { throw new AuraHandledException('Say whether a disposition is needed.'); }
        if (c.investigate == null) { throw new AuraHandledException('Choose Investigate or Log Only.'); }
        if (disp && String.isBlank(c.dispositionDue)) { throw new AuraHandledException('Set the disposition due date.'); }
        if (inv && String.isBlank(c.investigationDue)) { throw new AuraHandledException('Set the investigation due date.'); }
        if ((dispAppr || invAppr) && c.matrixId == null) { throw new AuraHandledException('Choose an approval matrix.'); }
        Id dispositioner = disp && c.dispositionerId != null ? c.dispositionerId : UserInfo.getUserId();
        if (disp) {
            String why = dispositionerProblem(dispositioner);   // the Analyst role (CQ.AI NC Disposition) or an administrator (Lou, 29 Nov)
            if (why != null) { AuraHandledException ex = new AuraHandledException(why); ex.setMessage(why); throw ex; }
        }
        Id investigator = inv && c.investigatorId != null ? c.investigatorId : UserInfo.getUserId();
        if (inv) {
            String why = investigatorProblem(investigator);
            if (why != null) { AuraHandledException ex = new AuraHandledException(why); ex.setMessage(why); throw ex; }
        }
        if (c.repeatOfId != null) {
            if (String.isBlank(c.repeatDecision) || !REPEAT_DECISIONS.contains(c.repeatDecision)) { throw new AuraHandledException('Choose what to do about the repeat: Escalate to CAPA, Link to Earlier CAPA or Not Needed.'); }
            if (c.repeatDecision != 'Escalate to CAPA' && String.isBlank(c.repeatReason)) { throw new AuraHandledException('Say why the repeat is not escalated to a CAPA.'); }
        }

        // signed first when CQ's policy asks (nothing is changed when the signature is refused or CQ cannot be asked)
        CqEsign.sign(recordId, COMPLETE_TRIAGE, comment, password, true);

        // a triage finished without the workspace's start (the popup, say) still goes through Triage first
        Started st = startTriage(recordId);
        compliancequest__SQX_Nonconformance__c cur = [SELECT compliancequest__SQX_Investigation__c, compliancequest__SQX_CAPA__c, OwnerId FROM compliancequest__SQX_Nonconformance__c WHERE Id = :recordId WITH USER_MODE];
        String path = !inv ? 'Log Only' : cur.compliancequest__SQX_Investigation__c != null ? 'Continue with Investigation' : 'New Investigation';
        Boolean contain = c.containment == true;

        // 1. our triage, as before (risk, path, notes, containment records)
        CqTriageAssistant.Triage t = CqTriageAssistant.saveTriage(recordId, c.risk, path, c.notes, contain, inv,
            c.containmentTitles, c.containmentDue, false);
        Done d = new Done();
        d.risk = t.risk; d.path = t.path; d.created = t.created;
        List<String> warnings = new List<String>();
        if (st.warning != null) { warnings.add(st.warning); }
        if (t.warning != null) { warnings.add(t.warning.removeStart('Triage saved. ')); }

        // 2. CQ's own Complete Triage, so CQ moves the NC on
        compliancequest__SQX_Nonconformance__c nc = new compliancequest__SQX_Nonconformance__c(Id = recordId);
        nc.compliancequest__Triage_Result__c = 'Proceed';
        nc.compliancequest__Priority__c = c.risk == 'High' ? '3 - High' : c.risk == 'Medium' ? '2 - Medium' : '1 - Low';
        if (c.severity != null && c.severity >= 1 && c.severity <= 5) { nc.compliancequest__Defect_Severity__c = CqTriageRisk.SEV[c.severity - 1]; }
        nc.compliancequest__Containment_Required__c = contain;
        nc.compliancequest__Due_Date_Containment__c = contain ? toDate(c.containmentDue, CONTAINMENT_DAYS) : null;
        // CQ's flag makes CQ raise its own 'Please create Disposition' task (twice, inside CQ). We create the draft
        // dispositions ourselves instead and keep the flag off, except when disposition approval is chosen (CQ ties approval to the flag)
        // or when disposition is the only thing chosen (CQ refuses Complete Triage unless at least one of its policies is on).
        Boolean dispFlag = dispAppr || (disp && !inv && !contain);
        nc.compliancequest__Disposition_Required__c = dispFlag;
        nc.compliancequest__Due_Date_Disposition__c = disp ? toDate(c.dispositionDue, DISPOSITION_DAYS) : null;
        nc.compliancequest__Disposition_Approval__c = dispAppr;
        nc.compliancequest__Investigation_Required__c = inv;
        nc.compliancequest__Due_Date_Investigation__c = inv ? toDate(c.investigationDue, INVESTIGATION_DAYS) : null;
        nc.compliancequest__Investigation_Approval__c = invAppr;
        nc.compliancequest__Suggested_Investigation_Level__c = inv ? INVESTIGATION_LEVEL : null;
        nc.compliancequest__SQX_Approval_Matrix__c = dispAppr || invAppr ? c.matrixId : null;
        nc.compliancequest__Activity_Comment__c = String.isBlank(c.notes) ? 'Completed in CQ.AI Triage.' : c.notes.left(4000);
        nc.compliancequest__Activity_Code__c = COMPLETE_TRIAGE;
        nc.Triage_Draft__c = null;      // the work in progress goes in the same save: one save after the stage change
        nc.Triage_Disposition_Instructions__c = disp && String.isNotBlank(c.dispositionNote) ? c.dispositionNote.trim().left(5000) : null;
        nc.Triage_Investigation_Focus__c = inv && String.isNotBlank(c.investigationNote) ? c.investigationNote.trim().left(5000) : null;
        // CQ's Submit hands the NC to a queue; whoever completes triage takes it, as CQ's take-ownership would. A person owner stays.
        if (cur.OwnerId != null && cur.OwnerId.getSObjectType() == Group.SObjectType) { nc.OwnerId = UserInfo.getUserId(); }
        Savepoint sp = Database.setSavepoint();
        try {
            update as user nc;
            d.moved = true;
        } catch (DmlException e) {
            Database.rollback(sp);
            warnings.add('CQ did not move the NC to Disposition / Investigate: ' + e.getDmlMessage(0));
            // still record what was decided, in CQ's own Required flags
            try {
                update as user new compliancequest__SQX_Nonconformance__c(Id = recordId, compliancequest__Containment_Required__c = contain,
                    compliancequest__Disposition_Required__c = dispFlag, compliancequest__Investigation_Required__c = inv, Triage_Draft__c = null);
            } catch (Exception e2) { /* the triage is saved; the warning above says CQ refused the move */ }
        } catch (SecurityException e) {
            Database.rollback(sp);
            warnings.add('CQ did not move the NC to Disposition / Investigate: ' + CqSave.DENIED);
            // still record what was decided, in CQ's own Required flags
            try {
                update as user new compliancequest__SQX_Nonconformance__c(Id = recordId, compliancequest__Containment_Required__c = contain,
                    compliancequest__Disposition_Required__c = dispFlag, compliancequest__Investigation_Required__c = inv, Triage_Draft__c = null);
            } catch (Exception e2) { /* the triage is saved; the warning above says CQ refused the move */ }
        }

        // the investigator: kept on the NC, and given CQ's investigation (made by Complete Triage) with a notification
        if (inv && d.moved) {
            String w = handInvestigation(recordId, investigator);
            if (w != null) { warnings.add(w); }
        }

        // the repeat: CQ's Initiate CAPA, or the earlier CAPA as Related CAPA (a closed CAPA is never reopened), and what was decided
        if (c.repeatOfId != null) {
            compliancequest__SQX_Nonconformance__c rp = new compliancequest__SQX_Nonconformance__c(Id = recordId, Repeat_Of__c = c.repeatOfId,
                Repeat_Decision__c = c.repeatDecision, Repeat_Decision_Reason__c = c.repeatDecision == 'Escalate to CAPA' ? null : c.repeatReason.left(255));
            if (c.repeatDecision == 'Escalate to CAPA') { rp.compliancequest__Initiate_CAPA__c = true; }
            if (c.repeatDecision == 'Link to Earlier CAPA' && c.repeatCapaId != null && cur.compliancequest__SQX_CAPA__c == null) { rp.compliancequest__SQX_CAPA__c = c.repeatCapaId; }
            try {
                update as user rp;
            } catch (DmlException e) {
                warnings.add('The repeat decision was not saved: ' + e.getDmlMessage(0));
            } catch (SecurityException e) {
                warnings.add('The repeat decision was not saved: ' + CqSave.DENIED);
            }
        }

        // 3. one draft disposition per impacted part and lot, for the Disposition workspace to pick up
        if (disp) {
            try {
                List<String> made = createDraftDispositions(recordId, toDate(c.dispositionDue, DISPOSITION_DAYS), dispositioner);
                if (made.isEmpty()) { warnings.add('No impacted parts or lots are left to dispose, so no disposition was created.'); }
                d.created.addAll(made);
            } catch (DmlException e) {
                warnings.add('The draft dispositions were not created: ' + e.getDmlMessage(0));
            } catch (SecurityException e) {
                warnings.add('The draft dispositions were not created: ' + CqSave.DENIED);
            }
        }

        d.warning = warnings.isEmpty() ? null : 'Triage saved. ' + String.join(warnings, ' ');
        return d;
    }

    public class Started {
        @AuraEnabled public Boolean moved = false;
        @AuraEnabled public String stage;
        @AuraEnabled public String warning;
    }

    /**
     * Triage has started on an older Draft NC (new NCs go to Triage when created, CqNcAutoTriage): it moves to Triage and
     * the person starting it stays the owner. Only someone who can edit the NC can start it. Any other stage is left as it is.
     */
    @AuraEnabled
    public static Started startTriage(Id recordId) {
        compliancequest__SQX_Nonconformance__c cur = [SELECT compliancequest__Record_Stage__c FROM compliancequest__SQX_Nonconformance__c WHERE Id = :recordId WITH USER_MODE];
        Started s = new Started();
        s.stage = cur.compliancequest__Record_Stage__c;
        if (s.stage != 'Draft') { return s; }
        UserRecordAccess a = [SELECT RecordId, HasEditAccess FROM UserRecordAccess WHERE UserId = :UserInfo.getUserId() AND RecordId = :recordId];
        if (!a.HasEditAccess) {
            s.warning = 'The NC was not moved to Triage: ' + CqSave.DENIED;
            return s;
        }
        try {
            s.moved = CqNcAutoTriage.send(new Set<Id>{ recordId }, false) > 0;
            s.stage = [SELECT compliancequest__Record_Stage__c FROM compliancequest__SQX_Nonconformance__c WHERE Id = :recordId WITH USER_MODE].compliancequest__Record_Stage__c;
        } catch (DmlException e) {
            s.warning = 'The NC was not moved to Triage: ' + e.getDmlMessage(0);
        }
        return s;
    }

    /** Who may be the dispositioner, for Triage's picker: whether they can complete dispositions, and their name. */
    public class Dispositioner { @AuraEnabled public Id id; @AuraEnabled public String name; @AuraEnabled public Boolean canComplete; }

    /**
     * Whether a person can complete dispositions in CQ.AI (CQ.AI NC Disposition, or an administrator). canComplete is null
     * when it cannot be told (the running user may not read permission assignments); Triage then shows no warning.
     */
    @AuraEnabled
    public static Dispositioner dispositioner(Id userId) {
        Dispositioner d = new Dispositioner();
        if (userId == null || userId.getSObjectType() != User.SObjectType) { return d; }
        d.id = userId;
        List<User> u = Database.query('SELECT Id, Name FROM User WHERE Id = :userId LIMIT 1');
        if (u.isEmpty()) { return d; }
        d.name = u[0].Name;
        try {
            List<SObject> p = Database.query('SELECT Profile.PermissionsModifyAllData FROM User WHERE Id = :userId');
            SObject prof = p.isEmpty() ? null : p[0].getSObject('Profile');
            if (prof != null && prof.get('PermissionsModifyAllData') == true) { d.canComplete = true; return d; }
            String perm = CqAccess.DISPOSITION;
            Set<Id> sets = new Set<Id>();
            for (SObject cp : Database.query('SELECT Id FROM CustomPermission WHERE DeveloperName = :perm')) {
                Id cpId = cp.Id;
                for (SObject a : Database.query('SELECT ParentId FROM SetupEntityAccess WHERE SetupEntityId = :cpId')) { sets.add((Id) a.get('ParentId')); }
            }
            d.canComplete = !sets.isEmpty() && !Database.query('SELECT Id FROM PermissionSetAssignment WHERE AssigneeId = :userId AND PermissionSetId IN :sets LIMIT 1').isEmpty();
        } catch (Exception e) {
            d.canComplete = null;
        }
        return d;
    }

    /** Someone Triage can name as the investigator. */
    public class Investigator { @AuraEnabled public Id id; @AuraEnabled public String name; @AuraEnabled public Boolean me = false; }
    public static final String INVESTIGATE_PERM = 'CQAI_Can_Investigate';
    public static final String NOTIFY_TYPE = 'CQ_Task_Custom_Notification';

    /**
     * The Investigator picker (Lou 29 Nov; mockup "NC Assignments Mockups", board Investigator): active users with the
     * Analyst role (CQ.AI Can Investigate), by name. An administrator completing triage is listed too. No counts.
     */
    @AuraEnabled
    public static List<Investigator> investigators() { return people(INVESTIGATE_PERM); }

    /**
     * The Dispositioner picker, the same kind of list (Lou, 29 Nov: both pickers list who can do the job): active users who
     * can complete dispositions (CQ.AI NC Disposition), by name, and an administrator completing triage.
     * Later: also the right job function and current training (backlog).
     */
    @AuraEnabled
    public static List<Investigator> dispositioners() { return people(CqAccess.DISPOSITION); }

    static List<Investigator> people(String perm) {
        Set<Id> ids = CqCloser.holders(perm);
        Id me = UserInfo.getUserId();
        if (CqAccess.isAdmin()) { ids.add(me); }
        Map<String, Investigator> byKey = new Map<String, Investigator>();
        if (!ids.isEmpty()) {
            for (SObject u : Database.query('SELECT Id, Name FROM User WHERE Id IN :ids AND IsActive = true LIMIT 2000')) {
                Investigator i = new Investigator(); i.id = u.Id; i.name = (String) u.get('Name'); i.me = u.Id == me;
                byKey.put(i.name.toLowerCase() + '|' + i.id, i);
            }
        }
        List<String> keys = new List<String>(byKey.keySet());
        keys.sort();
        List<Investigator> out = new List<Investigator>();
        for (String k : keys) { out.add(byKey.get(k)); }
        return out;
    }

    /** Null when the person can be the investigator; otherwise why not. Administrators (ModifyAllData) always can. */
    public static String investigatorProblem(Id userId) {
        return holderProblem(userId, INVESTIGATE_PERM, 'investigator', 'investigations');
    }
    /** Null when the person can be the dispositioner; otherwise why not. Administrators (ModifyAllData) always can. */
    public static String dispositionerProblem(Id userId) {
        return holderProblem(userId, CqAccess.DISPOSITION, 'dispositioner', 'dispositions');
    }
    static String holderProblem(Id userId, String perm, String who, String what) {
        if (userId == null || userId.getSObjectType() != User.SObjectType) { return 'Pick the ' + who + '.'; }
        List<SObject> u = Database.query('SELECT Id, Name, Profile.PermissionsModifyAllData FROM User WHERE Id = :userId AND IsActive = true LIMIT 1');
        if (u.isEmpty()) { return 'The ' + who + ' is not an active user. Pick someone else.'; }
        SObject prof = u[0].getSObject('Profile');
        if (prof != null && prof.get('PermissionsModifyAllData') == true) { return null; }
        if (CqCloser.holders(perm).contains(userId)) { return null; }
        return (String) u[0].get('Name') + ' can\'t complete ' + what + ' in CQ.AI (no Analyst role). Pick an analyst, or ask your administrator.';
    }

    /**
     * Keeps the investigator on the NC and makes them the owner of CQ's investigation, with a notification. Runs after
     * CqGuard's triage check, in system mode, so a triager who cannot transfer records can still hand it on.
     * Returns a warning when the investigation could not be handed on.
     */
    static String handInvestigation(Id recordId, Id investigator) {
        try {
            Database.update(new compliancequest__SQX_Nonconformance__c(Id = recordId, Triage_Investigator_Id__c = investigator), true, AccessLevel.SYSTEM_MODE);
        } catch (Exception e) { /* the investigation below still carries who it is */ }
        compliancequest__SQX_Nonconformance__c nc = [SELECT Id, Name, compliancequest__NC_Title__c, compliancequest__SQX_Investigation__c,
                compliancequest__SQX_Investigation__r.OwnerId, compliancequest__SQX_Investigation__r.Name
            FROM compliancequest__SQX_Nonconformance__c WHERE Id = :recordId WITH SYSTEM_MODE];
        if (nc.compliancequest__SQX_Investigation__c == null) {
            return investigator == UserInfo.getUserId() ? null : 'CQ has not made the investigation yet, so it is not assigned. Assign it when it appears.';
        }
        if (nc.compliancequest__SQX_Investigation__r.OwnerId != investigator) {
            try {
                Database.update(new compliancequest__SQX_Investigation__c(Id = nc.compliancequest__SQX_Investigation__c, OwnerId = investigator), true, AccessLevel.SYSTEM_MODE);
            } catch (DmlException e) {
                return 'The investigation was not assigned: ' + e.getDmlMessage(0);
            }
        }
        if (investigator != UserInfo.getUserId()) {
            notifyUser(nc.Id, investigator, 'Investigation assigned: ' + nc.compliancequest__SQX_Investigation__r.Name,
                UserInfo.getName() + ' assigned you the investigation of ' + nc.Name + ': ' + nc.compliancequest__NC_Title__c);
        }
        return null;
    }

    /** The same notification, for other workspaces (the investigation reminder and hand-over). */
    public static void notifyAs(Id targetId, Id userId, String title, String body) { notifyUser(targetId, userId, title, body); }
    static void notifyUser(Id targetId, Id userId, String title, String body) {
        String typeName = NOTIFY_TYPE;
        List<SObject> t = Database.query('SELECT Id FROM CustomNotificationType WHERE DeveloperName = :typeName LIMIT 1');
        if (t.isEmpty() || userId == null) { return; }
        Messaging.CustomNotification n = new Messaging.CustomNotification();
        n.setNotificationTypeId(t[0].Id);
        n.setTargetId(targetId);
        n.setTitle(title.left(250));
        n.setBody(body == null ? '' : body.left(750));
        try { n.send(new Set<String>{ String.valueOf(userId) }); } catch (Exception e) { /* the investigation still shows on their home */ }
    }

    /** A Draft disposition for each impacted part and lot with quantity left, unless one is already open for it. */
    public static List<String> createDraftDispositions(Id recordId, Date due) {
        return createDraftDispositions(recordId, due, UserInfo.getUserId());
    }
    /** The same, assigned to the dispositioner (CQ's Assignee: CQ gives them the record and shares it). */
    public static List<String> createDraftDispositions(Id recordId, Date due, Id assigneeId) {
        Set<Id> covered = new Set<Id>();
        for (compliancequest__SQX_Disposition__c x : [SELECT compliancequest__SQX_NC_Impacted_Product__c FROM compliancequest__SQX_Disposition__c
                WHERE compliancequest__SQX_Nonconformance__c = :recordId AND compliancequest__Status__c NOT IN ('Complete', 'Void') WITH USER_MODE]) {
            covered.add(x.compliancequest__SQX_NC_Impacted_Product__c);
        }
        List<compliancequest__SQX_Disposition__c> ins = new List<compliancequest__SQX_Disposition__c>();
        List<String> made = new List<String>();
        for (compliancequest__SQX_NC_Impacted_Product__c ip : [
                SELECT Id, compliancequest__SQX_Impacted_Part__c, compliancequest__Lot_Number__c, compliancequest__Quantity_Left_To_Dispose__c
                FROM compliancequest__SQX_NC_Impacted_Product__c WHERE compliancequest__SQX_Nonconformance__c = :recordId WITH USER_MODE ORDER BY Name]) {
            Decimal left = ip.compliancequest__Quantity_Left_To_Dispose__c;
            if (covered.contains(ip.Id) || left == null || left <= 0 || ip.compliancequest__Lot_Number__c == null) { continue; }
            String label = 'Disposition for Lot ' + ip.compliancequest__Lot_Number__c;
            ins.add(new compliancequest__SQX_Disposition__c(Name = label.left(80),
                compliancequest__SQX_Nonconformance__c = recordId, compliancequest__SQX_NC_Impacted_Product__c = ip.Id,
                compliancequest__SQX_Part__c = ip.compliancequest__SQX_Impacted_Part__c, compliancequest__Lot_Number__c = ip.compliancequest__Lot_Number__c,
                compliancequest__Disposition_Quantity__c = left, compliancequest__Status__c = 'Draft',
                compliancequest__Due_Date__c = due, compliancequest__SQX_User__c = assigneeId == null ? UserInfo.getUserId() : assigneeId));
            made.add(label + ' (' + num(left) + ')');
        }
        if (!ins.isEmpty()) { insert as user ins; }
        return made;
    }

    static Date toDate(String v, Integer fallbackDays) {
        try { return String.isBlank(v) ? Date.today().addDays(fallbackDays) : Date.valueOf(v); } catch (Exception e) { return Date.today().addDays(fallbackDays); }
    }
    static String num(Decimal v) { return v.stripTrailingZeros().toPlainString(); }
}
