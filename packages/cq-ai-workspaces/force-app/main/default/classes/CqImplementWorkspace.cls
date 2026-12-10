/**
 * CqImplementWorkspace: the NC owner's page on a nonconformance in Implement (Lou, 27 Nov). Every correction on the NC
 * with who has it, when it is due and where it stands; the owner chases what is late (Send Reminder, Reassign) and
 * verifies what is done when CQ asks for verification. An owner who is also an assignee completes their own correction
 * here, through the same code as the assignee's page (CqCorrectionWorkspace), so the checks and the signature are the same.
 *
 * Verify follows CQ's own Verify (CQ_Quick_Action__mdt CQUI_Action_verify): Activity Code 'implementation_verify' with the
 * comment in Verified Comments. Send Back opens CQ's own Reopen. Reassign changes the action's assignee. Send Reminder
 * sends CQ's own task notification (CQ_Task_Custom_Notification) to the assignee: the bell, and the mobile app.
 * In Verification (every correction done, CQ has completed the NC) an Approver closes it here: Resolution Effective or
 * Ineffective (the only values CQ allows once the NC is Complete), the closing summary in CQ's Comments, and the Approver's
 * signature, through CQ's own Close (Activity Code 'close'). Who signs is CqCloseFlow's: the owner (an approver), or the
 * approver the owner sent it to, or an administrator with a reason (29 Nov). No override: while a correction is open the NC is not
 * Complete and close() refuses. Reopen Implementation and Escalate to CAPA open CQ's own actions.
 *
 * Containments (Lou, 27 Nov): added in Triage, finished here, in Implement and Verification. The assignee completes their
 * own with CQ's own Complete (containment_complete: Containment Summary and Completion Date), signed first when CQ's
 * policy asks (CqContainmentSignable keeps it in the NC's activity). The owner reminds and reassigns as for corrections.
 * CQ refuses to close an NC while a containment is open, so close() checks first and the view lists what is still open.
 *
 * Dispositions (Lou, 28 Nov): shown here read only. CQ completes a disposition only before Implement (its rule
 * Allow_adding_to_NCs_open_or_draft on the lot record), so the Investigation workspace will not complete the investigation
 * while one is open, and in Implement every disposition is normally done. One still open (an NC from before that check,
 * or completed through CQ's own screens) is listed with CQ's Reopen Investigation, and holds the close.
 */
public with sharing class CqImplementWorkspace {
    public static final String VERIFY = 'implementation_verify';
    public static final String CLOSE = 'close';
    public static final String CONTAIN = 'containment_complete';
    static final Set<String> CN_DONE = new Set<String>{ 'Completed', 'Void' };
    static final Set<String> RESOLUTIONS = new Set<String>{ 'Effective', 'Ineffective' };
    static final String NOTIFY_TYPE = 'CQ_Task_Custom_Notification';
    static final Set<String> DISP_OPEN = new Set<String>{ 'Draft', 'Open', 'In Approval' };

    public class Row {
        @AuraEnabled public Id id; @AuraEnabled public String name; @AuraEnabled public String title; @AuraEnabled public String description;
        @AuraEnabled public String type; @AuraEnabled public String status; @AuraEnabled public Date due; @AuraEnabled public Date completedOn;
        @AuraEnabled public String completedBy; @AuraEnabled public String remark; @AuraEnabled public String skipReason;
        @AuraEnabled public Id assigneeId; @AuraEnabled public String assignee; @AuraEnabled public Boolean mine = false;
        @AuraEnabled public Boolean needsVerification = false; @AuraEnabled public Id verifierId; @AuraEnabled public String verifier;
        @AuraEnabled public Date verifiedOn; @AuraEnabled public String verifiedBy; @AuraEnabled public String verifiedComment;
        @AuraEnabled public Boolean toVerify = false;     // done, CQ asks for verification, and nobody has verified it yet
        @AuraEnabled public Boolean canVerify = false;    // the running user is the one to verify it
        @AuraEnabled public List<String> files = new List<String>();
    }
    public class Containment {
        @AuraEnabled public Id id; @AuraEnabled public String name; @AuraEnabled public String title; @AuraEnabled public String description;
        @AuraEnabled public String status; @AuraEnabled public Date due; @AuraEnabled public Date completedOn; @AuraEnabled public String completedBy;
        @AuraEnabled public String summary; @AuraEnabled public Id assigneeId; @AuraEnabled public String assignee; @AuraEnabled public Boolean mine = false;
        @AuraEnabled public Boolean open = false;
        @AuraEnabled public List<String> files = new List<String>();
    }
    public class Disposition {
        @AuraEnabled public Id id; @AuraEnabled public String name; @AuraEnabled public String lot; @AuraEnabled public String partLot;
        @AuraEnabled public Decimal qty; @AuraEnabled public Decimal left; @AuraEnabled public Decimal disposed;
        @AuraEnabled public String type; @AuraEnabled public String status; @AuraEnabled public Date due; @AuraEnabled public Date completedOn;
        @AuraEnabled public String completedBy; @AuraEnabled public String justification;
        @AuraEnabled public Id assigneeId; @AuraEnabled public String assignee; @AuraEnabled public Boolean mine = false;
        @AuraEnabled public Boolean open = false;
    }
    /** A record CQ wants finished before the NC can close. */
    public class Blocker { @AuraEnabled public Id id; @AuraEnabled public String name; @AuraEnabled public String kind; @AuraEnabled public String status; }
    public class View {
        @AuraEnabled public Id ncId; @AuraEnabled public String ncName; @AuraEnabled public String ncTitle; @AuraEnabled public String stage;
        @AuraEnabled public String stageKey; @AuraEnabled public String partNumber; @AuraEnabled public String lot; @AuraEnabled public String owner;
        @AuraEnabled public Boolean isOwner = false; @AuraEnabled public String rootCause;
        @AuraEnabled public Boolean ownerIsMe = false;    // the running user really owns it (isOwner also lets an admin stand in)
        @AuraEnabled public List<Row> rows = new List<Row>();
        @AuraEnabled public Boolean canNotify = false;    // CQ's task notification type is in the org
        @AuraEnabled public String status; @AuraEnabled public String resolution; @AuraEnabled public String closeComment;
        @AuraEnabled public Date closedOn; @AuraEnabled public Id capaId; @AuraEnabled public String capaName;
        @AuraEnabled public Boolean canClose = false;     // Complete (in Verification) and the running user may close (CqGuard: the Approver role)
        @AuraEnabled public Boolean mayImplement = false; // may remind and reassign (CQ.AI NC Implement)
        @AuraEnabled public Boolean mayComplete = false;  // may complete their own corrections and containments (CQ.AI NC Complete Corrections)
        @AuraEnabled public Boolean closed = false;
        @AuraEnabled public List<Containment> containments = new List<Containment>();
        @AuraEnabled public List<Blocker> openBeforeClose = new List<Blocker>();
        @AuraEnabled public List<Disposition> dispositions = new List<Disposition>();
    }
    public class Result { @AuraEnabled public String message; @AuraEnabled public Boolean signed = false; }

    @AuraEnabled
    public static View getView(Id recordId) {
        compliancequest__SQX_Nonconformance__c nc = nc(recordId);
        View v = new View();
        v.ncId = nc.Id; v.ncName = nc.Name; v.ncTitle = nc.compliancequest__NC_Title__c;
        v.stageKey = nc.compliancequest__Record_Stage__c;
        v.partNumber = nc.compliancequest__SQX_Part__r == null ? null : nc.compliancequest__SQX_Part__r.compliancequest__Part_Number__c;
        v.lot = nc.compliancequest__Lot_Number__c; v.owner = nc.Owner == null ? null : nc.Owner.Name;
        v.isOwner = isOwner(nc);
        v.ownerIsMe = nc.OwnerId == UserInfo.getUserId();
        v.status = nc.compliancequest__Status__c; v.resolution = nc.compliancequest__Resolution__c; v.closeComment = nc.compliancequest__Closure_Comment__c;
        v.closedOn = nc.compliancequest__Close_Date__c; v.capaId = nc.compliancequest__SQX_CAPA__c;
        v.capaName = nc.compliancequest__SQX_CAPA__r == null ? null : nc.compliancequest__SQX_CAPA__r.Name;
        v.closed = nc.compliancequest__Status__c == 'Closed';
        // the Close section shows to the owner, the closer they asked, and administrators; who may sign is CqCloseFlow's
        // (NC Roles Standard, the named closer; agreed with Lou 29 Nov)
        if (nc.compliancequest__Status__c == 'Complete') {
            CqCloseFlow.State cs = CqCloseFlow.getState(nc.Id);
            v.canClose = cs.canSign || cs.canAdminClose || cs.canSend;
        }
        v.mayImplement = CqAccess.has(CqAccess.IMPLEMENT);
        v.mayComplete = CqAccess.has(CqAccess.COMPLETE);
        Boolean mayVerify = CqGuard.check(CqGuard.VERIFY, nc.Name, nc.compliancequest__Record_Stage__c, nc.OwnerId, new Set<Id>()).allowed;
        for (compliancequest__SQX_Nonconformance__c s : (List<compliancequest__SQX_Nonconformance__c>) CqRead.rows([
                SELECT toLabel(compliancequest__Record_Stage__c) FROM compliancequest__SQX_Nonconformance__c WHERE Id = :nc.Id WITH SYSTEM_MODE],
                List<compliancequest__SQX_Nonconformance__c>.class)) {
            v.stage = s.compliancequest__Record_Stage__c;
        }
        if (nc.compliancequest__SQX_Investigation__c != null) {
            for (compliancequest__SQX_Root_Cause__c r : (List<compliancequest__SQX_Root_Cause__c>) CqRead.rows([
                    SELECT compliancequest__SQX_Root_Cause_Code__r.Name, toLabel(compliancequest__Category__c), compliancequest__Description__c
                    FROM compliancequest__SQX_Root_Cause__c WHERE compliancequest__SQX_Investigation__c = :nc.compliancequest__SQX_Investigation__c
                    WITH SYSTEM_MODE ORDER BY CreatedDate LIMIT 1], List<compliancequest__SQX_Root_Cause__c>.class)) {
                // the code and its category first ("Inadequate in-process inspection · Method"); the description only when there is no code,
                // since it can hold other text, such as the procedure (NC-000199, 28 Nov)
                String code = r.compliancequest__SQX_Root_Cause_Code__r == null ? null : r.compliancequest__SQX_Root_Cause_Code__r.Name;
                String cat = r.compliancequest__Category__c;
                String descr = String.isBlank(r.compliancequest__Description__c) ? null : r.compliancequest__Description__c.stripHtmlTags().left(200);
                v.rootCause = String.isNotBlank(code) ? code + (String.isNotBlank(cat) ? ' · ' + cat : '') : descr != null ? descr : cat;
            }
        }
        Id me = UserInfo.getUserId();
        Map<Id, Row> byId = new Map<Id, Row>();
        for (compliancequest__SQX_Action__c a : (List<compliancequest__SQX_Action__c>) CqRead.rows([
                SELECT Id, Name, compliancequest__Title__c, compliancequest__Description__c, compliancequest__Plan_Type__c, compliancequest__Status__c,
                       compliancequest__Due_Date__c, compliancequest__Completion_Date__c, compliancequest__Completed_By__c, compliancequest__Remark__c,
                       compliancequest__Activity_Comment__c, compliancequest__SQX_User__c, compliancequest__SQX_User__r.Name,
                       compliancequest__Verification_Required__c, compliancequest__SQX_Verification_User__c, compliancequest__SQX_Verification_User__r.Name,
                       compliancequest__Verified_Date__c, compliancequest__Verified_By__c, compliancequest__Verified_Comments__c
                FROM compliancequest__SQX_Action__c
                WHERE compliancequest__SQX_Nonconformance__c = :nc.Id AND compliancequest__Status__c != null
                WITH SYSTEM_MODE ORDER BY compliancequest__Due_Date__c NULLS LAST, Name LIMIT 200], List<compliancequest__SQX_Action__c>.class)) {
            Row r = new Row();
            r.id = a.Id; r.name = a.Name; r.title = a.compliancequest__Title__c; r.description = a.compliancequest__Description__c;
            r.type = a.compliancequest__Plan_Type__c; r.status = a.compliancequest__Status__c; r.due = a.compliancequest__Due_Date__c;
            r.completedOn = a.compliancequest__Completion_Date__c; r.completedBy = a.compliancequest__Completed_By__c;
            r.remark = a.compliancequest__Remark__c; r.skipReason = a.compliancequest__Status__c == 'Skipped' ? a.compliancequest__Activity_Comment__c : null;
            r.assigneeId = a.compliancequest__SQX_User__c; r.assignee = a.compliancequest__SQX_User__r == null ? null : a.compliancequest__SQX_User__r.Name;
            r.mine = a.compliancequest__SQX_User__c == me;
            r.needsVerification = a.compliancequest__Verification_Required__c == 'Yes';
            r.verifierId = a.compliancequest__SQX_Verification_User__c;
            r.verifier = a.compliancequest__SQX_Verification_User__r == null ? null : a.compliancequest__SQX_Verification_User__r.Name;
            r.verifiedOn = a.compliancequest__Verified_Date__c; r.verifiedBy = a.compliancequest__Verified_By__c; r.verifiedComment = a.compliancequest__Verified_Comments__c;
            r.toVerify = r.needsVerification && r.status == 'Complete' && r.verifiedOn == null;
            // the named verifier verifies; with nobody named, any Analyst does (CqGuard: role and stage, checked once above)
            r.canVerify = r.toVerify && mayVerify && (r.verifierId == null || r.verifierId == me || CqAccess.isAdmin());
            v.rows.add(r);
            byId.put(a.Id, r);
        }
        if (!byId.isEmpty()) {
            for (ContentDocumentLink l : [SELECT LinkedEntityId, ContentDocument.Title, ContentDocument.FileExtension FROM ContentDocumentLink
                                          WHERE LinkedEntityId IN :byId.keySet() ORDER BY SystemModstamp LIMIT 200]) {
                Row r = byId.get(l.LinkedEntityId);
                if (r != null && r.files.size() < 5) {
                    r.files.add(l.ContentDocument.Title + (String.isBlank(l.ContentDocument.FileExtension) ? '' : '.' + l.ContentDocument.FileExtension));
                }
            }
        }
        v.containments = containments(nc.Id, me);
        v.dispositions = dispositions(nc.Id, me);
        v.openBeforeClose = blockers(v);
        v.canNotify = notifyTypeId() != null;
        return v;
    }

    static List<Containment> containments(Id ncId, Id me) {
        List<Containment> out = new List<Containment>();
        Map<Id, Containment> byId = new Map<Id, Containment>();
        for (compliancequest__SQX_Containment__c c : (List<compliancequest__SQX_Containment__c>) CqRead.rows([
                SELECT Id, Name, compliancequest__Title__c, compliancequest__Description__c, compliancequest__Status__c, compliancequest__Due_Date__c,
                       compliancequest__Completion_Date__c, compliancequest__Completed_By__c, compliancequest__Containment_Summary__c,
                       compliancequest__SQX_User__c, compliancequest__SQX_User__r.Name
                FROM compliancequest__SQX_Containment__c WHERE compliancequest__SQX_Nonconformance__c = :ncId
                WITH SYSTEM_MODE ORDER BY compliancequest__Due_Date__c NULLS LAST, Name LIMIT 100], List<compliancequest__SQX_Containment__c>.class)) {
            Containment k = new Containment();
            k.id = c.Id; k.name = c.Name; k.title = c.compliancequest__Title__c; k.description = c.compliancequest__Description__c;
            k.status = c.compliancequest__Status__c; k.due = c.compliancequest__Due_Date__c; k.completedOn = c.compliancequest__Completion_Date__c;
            k.completedBy = c.compliancequest__Completed_By__c; k.summary = c.compliancequest__Containment_Summary__c;
            k.assigneeId = c.compliancequest__SQX_User__c; k.assignee = c.compliancequest__SQX_User__r == null ? null : c.compliancequest__SQX_User__r.Name;
            k.mine = c.compliancequest__SQX_User__c == me;
            k.open = !CN_DONE.contains(c.compliancequest__Status__c);
            out.add(k); byId.put(c.Id, k);
        }
        if (!byId.isEmpty()) {
            for (ContentDocumentLink l : [SELECT LinkedEntityId, ContentDocument.Title, ContentDocument.FileExtension FROM ContentDocumentLink
                                          WHERE LinkedEntityId IN :byId.keySet() ORDER BY SystemModstamp LIMIT 100]) {
                Containment k = byId.get(l.LinkedEntityId);
                if (k != null && k.files.size() < 5) { k.files.add(l.ContentDocument.Title + (String.isBlank(l.ContentDocument.FileExtension) ? '' : '.' + l.ContentDocument.FileExtension)); }
            }
        }
        return out;
    }

    /**
     * The NC's dispositions, Void left out. Read in system mode with the fields the user may not read taken out
     * (CQ's assignee sets do not give every disposition field), so the page never fails over one field; sharing still applies.
     */
    public static List<Disposition> dispositions(Id ncId, Id me) {
        List<Disposition> out = new List<Disposition>();
        if (!Schema.SObjectType.compliancequest__SQX_Disposition__c.isAccessible()) { return out; }
        List<SObject> recs;
        try {
            recs = Security.stripInaccessible(AccessType.READABLE, [
                SELECT Id, Name, compliancequest__Lot_Number__c, compliancequest__Part_Lot_Sublot__c, compliancequest__Disposition_Quantity__c,
                       compliancequest__Remaining_Disposition_Quantity__c, compliancequest__Actual_Quantity_Disposed__c, compliancequest__Disposition_Type__c,
                       compliancequest__Status__c, compliancequest__Due_Date__c, compliancequest__Completed_On__c, compliancequest__Completed_By__c,
                       compliancequest__Disposition_Justification__c, compliancequest__SQX_User__c, compliancequest__SQX_User__r.Name
                FROM compliancequest__SQX_Disposition__c WHERE compliancequest__SQX_Nonconformance__c = :ncId AND compliancequest__Status__c != 'Void'
                WITH SYSTEM_MODE ORDER BY compliancequest__Due_Date__c NULLS LAST, Name LIMIT 100]).getRecords();
        } catch (Exception e) {
            return out;
        }
        for (SObject s : recs) {
            Map<String, Object> f = s.getPopulatedFieldsAsMap();
            Disposition d = new Disposition();
            d.id = s.Id; d.name = (String) f.get('Name'); d.lot = (String) f.get('compliancequest__Lot_Number__c');
            d.partLot = (String) f.get('compliancequest__Part_Lot_Sublot__c');
            d.qty = (Decimal) f.get('compliancequest__Disposition_Quantity__c');
            d.left = (Decimal) f.get('compliancequest__Remaining_Disposition_Quantity__c');
            d.disposed = (Decimal) f.get('compliancequest__Actual_Quantity_Disposed__c');
            d.type = (String) f.get('compliancequest__Disposition_Type__c'); d.status = (String) f.get('compliancequest__Status__c');
            d.due = (Date) f.get('compliancequest__Due_Date__c'); d.completedOn = (Date) f.get('compliancequest__Completed_On__c');
            d.completedBy = (String) f.get('compliancequest__Completed_By__c');
            d.justification = (String) f.get('compliancequest__Disposition_Justification__c');
            d.assigneeId = (Id) f.get('compliancequest__SQX_User__c');
            SObject u = (SObject) f.get('compliancequest__SQX_User__r');
            d.assignee = u == null ? null : (String) u.get('Name');
            d.mine = d.assigneeId != null && d.assigneeId == me;
            d.open = DISP_OPEN.contains(d.status);
            out.add(d);
        }
        return out;
    }

    /** What CQ wants finished before it closes the NC: open containments and dispositions, and any correction still open. */
    static List<Blocker> blockers(View v) {
        List<Blocker> out = new List<Blocker>();
        for (Containment k : v.containments) {
            if (k.open) { Blocker b = new Blocker(); b.id = k.id; b.name = k.name; b.kind = 'Containment'; b.status = k.status; out.add(b); }
        }
        for (Disposition d : v.dispositions) {
            if (d.open) { Blocker b = new Blocker(); b.id = d.id; b.name = d.name; b.kind = 'Disposition'; b.status = d.status; out.add(b); }
        }
        for (Row r : v.rows) {
            if (r.status == 'Open') { Blocker b = new Blocker(); b.id = r.id; b.name = r.name; b.kind = 'Correction'; b.status = r.status; out.add(b); }
        }
        return out;
    }

    /** The assignee completes their containment: what was contained becomes CQ's Containment Summary. */
    @AuraEnabled
    public static Result completeContainment(Id containmentId, String whatWasContained, String completedOn, String comment, String password) {
        CqAccess.require(CqAccess.COMPLETE);
        compliancequest__SQX_Containment__c c = containment(containmentId);
        if (c.compliancequest__SQX_User__c != UserInfo.getUserId()) {
            throw new AuraHandledException('Only ' + (c.compliancequest__SQX_User__r == null ? 'the assignee' : c.compliancequest__SQX_User__r.Name) + ' can complete ' + c.Name + '.');
        }
        if (CN_DONE.contains(c.compliancequest__Status__c)) { throw new AuraHandledException(c.Name + ' is ' + c.compliancequest__Status__c + ', so it can no longer be changed here.'); }
        if (String.isBlank(whatWasContained)) { throw new AuraHandledException('Say what was contained.'); }
        Date d;
        try { d = String.isBlank(completedOn) ? Date.today() : Date.valueOf(completedOn); }
        catch (Exception e) { throw new AuraHandledException('Enter the date it was completed.'); }
        if (d > Date.today()) { throw new AuraHandledException('The completion date cannot be in the future.'); }
        Result res = new Result();
        Savepoint sp = Database.setSavepoint();
        CqContainmentSignable.signing = ('completing ' + c.Name + ', ' + c.compliancequest__Title__c).left(1000);
        try {
            res.signed = CqEsign.sign(c.Id, CONTAIN, comment, password, true);
        } catch (AuraHandledException e) {
            Database.rollback(sp);
            throw e;
        }
        try {
            update as user new compliancequest__SQX_Containment__c(Id = c.Id, compliancequest__Activity_Code__c = CONTAIN,
                compliancequest__Containment_Summary__c = whatWasContained.trim().left(32768), compliancequest__Completion_Date__c = d);
        } catch (DmlException e) {
            Database.rollback(sp);
            throw new AuraHandledException(c.Name + ' was not completed: ' + e.getDmlMessage(0));
        } catch (SecurityException e) {
            Database.rollback(sp);
            throw new AuraHandledException(c.Name + ' was not completed: ' + CqSave.DENIED);
        }
        // CQ decides whether the containment is complete; if it did not, nothing stays (no signature for an event that did not happen)
        String now = containment(c.Id).compliancequest__Status__c;
        if (!CN_DONE.contains(now)) {
            Database.rollback(sp);
            throw new AuraHandledException(c.Name + ' was not completed: CQ kept it ' + now + ', so nothing was saved and no signature was recorded. Complete it in CQ for now.');
        }
        res.message = c.Name + ' completed.';
        return res;
    }

    /** The owner's own correction, completed or skipped from the NC: the assignee's page does the work and the checks. */
    @AuraEnabled
    public static Result complete(Id actionId, String whatWasDone, String completedOn, String comment, String password) {
        CqCorrectionWorkspace.Result r = CqCorrectionWorkspace.complete(actionId, whatWasDone, completedOn, comment, password);
        Result res = new Result(); res.signed = r.signed; res.message = 'Completed.'; return res;
    }
    @AuraEnabled
    public static Result skip(Id actionId, String reason, String comment, String password) {
        CqCorrectionWorkspace.Result r = CqCorrectionWorkspace.skip(actionId, reason, comment, password);
        Result res = new Result(); res.signed = r.signed; res.message = 'Skipped.'; return res;
    }

    /** Verify a done correction: the verifier confirms it was done and worked, signing first when CQ's policy asks. */
    @AuraEnabled
    public static Result verify(Id actionId, String verifiedComment, String comment, String password) {
        compliancequest__SQX_Action__c a = action(actionId);
        Boolean waiting = a.compliancequest__Verification_Required__c == 'Yes' && a.compliancequest__Status__c == 'Complete' && a.compliancequest__Verified_Date__c == null;
        if (!waiting) { throw new AuraHandledException(a.Name + ' is not waiting for verification.'); }
        // the Analyst role, Implement or Verification, and the named verifier when there is one (CqGuard)
        CqGuard.require(CqGuard.VERIFY, a.compliancequest__SQX_Nonconformance__c,
            a.compliancequest__SQX_Verification_User__c == null ? new Set<Id>() : new Set<Id>{ a.compliancequest__SQX_Verification_User__c });
        if (String.isBlank(verifiedComment)) { throw new AuraHandledException('Say how you checked it.'); }
        Result res = new Result();
        Savepoint sp = Database.setSavepoint();
        CqActionSignable.signing = ('verifying ' + a.Name + ', ' + a.compliancequest__Title__c).left(1000);
        try {
            res.signed = CqEsign.sign(a.Id, VERIFY, comment, password, true);
        } catch (AuraHandledException e) {
            Database.rollback(sp);
            throw e;
        }
        try {
            update as user new compliancequest__SQX_Action__c(Id = a.Id, compliancequest__Activity_Code__c = VERIFY,
                compliancequest__Verified_Comments__c = verifiedComment.trim().left(32768));
        } catch (DmlException e) {
            Database.rollback(sp);
            throw new AuraHandledException(a.Name + ' was not verified: ' + e.getDmlMessage(0));
        } catch (SecurityException e) {
            Database.rollback(sp);
            throw new AuraHandledException(a.Name + ' was not verified: ' + CqSave.DENIED);
        }
        res.message = a.Name + ' verified.';
        return res;
    }

    /**
     * The NC is closed once every correction is done: the resolution, the closing summary, and the closer's signature.
     * The closer is the owner (an approver), or the approver the owner sent it to, or an administrator with a reason
     * (CqCloseFlow, 29 Nov). The named closer is given edit access when sent, so CQ's own Close, run as them, can save it.
     */
    @AuraEnabled
    public static Result close(Id recordId, String resolution, String summary, String comment, String password) {
        return closeAs(recordId, resolution, summary, comment, password, null);
    }

    /** The same, with the administrator's reason when they close in place of the owner or the named closer. */
    @AuraEnabled
    public static Result closeAs(Id recordId, String resolution, String summary, String comment, String password, String adminReason) {
        compliancequest__SQX_Nonconformance__c nc = nc(recordId);
        if (nc.compliancequest__Status__c == 'Closed') { throw new AuraHandledException(nc.Name + ' is already closed.'); }
        CqGuard.require(CqGuard.CLOSE, nc.Id, null);
        if (nc.compliancequest__Status__c != 'Complete') {
            throw new AuraHandledException(nc.Name + ' is not ready to close: every correction has to be done first.');
        }
        String how = CqCloseFlow.requireCloser(nc.Id, adminReason);   // the owner, the closer they asked, or an administrator with a reason
        List<String> open = new List<String>();
        for (compliancequest__SQX_Containment__c c : [SELECT Name, compliancequest__Status__c FROM compliancequest__SQX_Containment__c
                                                      WHERE compliancequest__SQX_Nonconformance__c = :nc.Id WITH USER_MODE]) {
            if (!CN_DONE.contains(c.compliancequest__Status__c)) { open.add(c.Name); }
        }
        if (!open.isEmpty()) {
            throw new AuraHandledException(nc.Name + ' cannot close yet: complete ' + String.join(open, ', ') + ' first. CQ closes an NC only when its containments are done.');
        }
        for (Disposition x : dispositions(nc.Id, UserInfo.getUserId())) { if (x.open) { open.add(x.name); } }
        if (!open.isEmpty()) {
            throw new AuraHandledException(nc.Name + ' cannot close yet: ' + String.join(open, ', ') + (open.size() == 1 ? ' is' : ' are')
                + ' still open. CQ completes a disposition only before Implement, so reopen the investigation to finish it.');
        }
        if (!RESOLUTIONS.contains(resolution)) { throw new AuraHandledException('Pick Effective or Ineffective.'); }
        if (String.isBlank(summary)) { throw new AuraHandledException('Write the closing summary.'); }
        Result res = new Result();
        Savepoint sp = Database.setSavepoint();
        // the summary is part of what is signed, so it is kept with the signature even if CQ drops it from the NC
        CqNcSignable.signing = ('closing ' + nc.Name + ' as ' + resolution + (how == null ? '' : ' (' + how + ')') + '. Summary: ' + summary.trim()).left(1000);
        try {
            res.signed = CqEsign.sign(nc.Id, CLOSE, comment, password, true);
        } catch (AuraHandledException e) {
            Database.rollback(sp);
            throw e;
        }
        try {
            update as user new compliancequest__SQX_Nonconformance__c(Id = nc.Id, compliancequest__Activity_Code__c = CLOSE,
                compliancequest__Resolution__c = resolution, compliancequest__Closure_Comment__c = summary.trim().left(32768),
                compliancequest__Activity_Comment__c = summary.trim().left(32768));   // CQ logs this as the closing comment in the NC's activity
        } catch (DmlException e) {
            Database.rollback(sp);
            StatusCode code = e.getDmlType(0);
            if (code == StatusCode.INSUFFICIENT_ACCESS_OR_READONLY || code == StatusCode.INSUFFICIENT_ACCESS_ON_CROSS_REFERENCE_ENTITY) {
                // an Approver who does not own the NC: CQ's record access, not our check (NC Roles Standard, open item)
                throw new AuraHandledException(nc.Name + ' was not closed: CQ only lets someone who can edit the NC close it. Ask the owner, '
                    + (nc.Owner == null ? 'the NC owner' : nc.Owner.Name) + ', or your administrator to share it with you.');
            }
            throw new AuraHandledException(nc.Name + ' was not closed: ' + e.getDmlMessage(0));
        } catch (SecurityException e) {
            Database.rollback(sp);
            throw new AuraHandledException(nc.Name + ' was not closed: ' + CqSave.DENIED);
        }
        // CQ decides whether the NC is closed; if it did not close it, nothing stays (no signature for a close that did not happen)
        compliancequest__SQX_Nonconformance__c after = nc(nc.Id);
        String now = after.compliancequest__Status__c;
        if (now != 'Closed') {
            Database.rollback(sp);
            throw new AuraHandledException(nc.Name + ' was not closed: CQ kept it ' + now + ', so nothing was saved and no signature was recorded. Close it with CQ\'s Close for now.');
        }
        CqCloseFlow.closed(nc.Id);   // the closer's edit access is no longer needed
        // CQ's close clears Comments (NC-000198, -199, -200): write the closing summary again once it is closed. A closed NC is
        // read-only to the closer, so this is written in system mode; the close itself was checked and signed as the user above.
        res.message = nc.Name + ' closed, ' + resolution + '.';
        if (String.isBlank(after.compliancequest__Closure_Comment__c)) {
            try {
                Database.update(new compliancequest__SQX_Nonconformance__c(Id = nc.Id, compliancequest__Closure_Comment__c = summary.trim().left(32768)),
                    true, AccessLevel.SYSTEM_MODE);
            } catch (Exception e) {
                // the close stands; say the summary was not kept rather than undo a valid, signed close
                res.message += ' CQ did not keep the closing summary (' + (e instanceof DmlException ? ((DmlException) e).getDmlMessage(0) : e.getMessage())
                    + ')' + (res.signed ? '; it is kept with your signature in the NC\'s activity.' : '.');
            }
        }
        return res;
    }

    /** The owner gives an open correction or containment to someone else. */
    @AuraEnabled
    public static Result reassign(Id actionId, Id userId) {
        Item a = ownersOpen(actionId);
        if (userId == null || userId.getSObjectType() != User.SObjectType) { throw new AuraHandledException('Pick the person to give it to.'); }
        if (userId == a.assigneeId) { throw new AuraHandledException('It is already assigned to them.'); }
        List<User> u = Database.query('SELECT Id, Name FROM User WHERE Id = :userId AND IsActive = true LIMIT 1');   // dynamic, as elsewhere: IsActive does not compile here
        if (u.isEmpty()) { throw new AuraHandledException('That person is not an active user.'); }
        try {
            SObject change = a.id.getSObjectType().newSObject(a.id);
            change.put('compliancequest__SQX_User__c', userId);   // the Assignee on both a correction and a containment
            update as user change;
        } catch (DmlException e) {
            throw new AuraHandledException(a.name + ' was not reassigned: ' + e.getDmlMessage(0));
        } catch (SecurityException e) {
            throw new AuraHandledException(a.name + ' was not reassigned: ' + CqSave.DENIED);
        }
        Result res = new Result(); res.message = a.name + ' is now assigned to ' + u[0].Name + '.'; return res;
    }

    /** The owner nudges the assignee of an open correction: CQ's task notification, in the bell and the mobile app. */
    @AuraEnabled
    public static Result sendReminder(Id actionId) {
        Item a = ownersOpen(actionId);
        if (a.assigneeId == null) { throw new AuraHandledException(a.name + ' has no assignee to remind.'); }
        Id typeId = notifyTypeId();
        if (typeId == null) { throw new AuraHandledException('This org has no CQ task notification type, so reminders cannot be sent.'); }
        String due = a.due == null ? '' : a.due < Date.today() ? ', overdue since ' + a.due.format() : ', due ' + a.due.format();
        Messaging.CustomNotification n = new Messaging.CustomNotification();
        n.setNotificationTypeId(typeId);
        n.setTargetId(a.id);
        n.setTitle(('Reminder: ' + a.name + due).left(250));
        n.setBody((UserInfo.getName() + ' asks you to complete ' + a.name + ': ' + a.title).left(750));
        try {
            n.send(new Set<String>{ String.valueOf(a.assigneeId) });
        } catch (Exception e) {
            throw new AuraHandledException('The reminder was not sent: ' + e.getMessage());
        }
        Result res = new Result(); res.message = 'Reminder sent to ' + a.assignee + '.'; return res;
    }

    /** An open correction or containment, as the owner's reminder and reassign see it. */
    class Item { Id id; String name; String title; Id assigneeId; String assignee; Date due; }
    static Item ownersOpen(Id recordId) {
        Item it = new Item();
        Id ncId; String status; Boolean open;
        if (recordId != null && recordId.getSObjectType() == compliancequest__SQX_Containment__c.SObjectType) {
            compliancequest__SQX_Containment__c c = containment(recordId);
            it.id = c.Id; it.name = c.Name; it.title = c.compliancequest__Title__c; it.assigneeId = c.compliancequest__SQX_User__c;
            it.assignee = c.compliancequest__SQX_User__r == null ? null : c.compliancequest__SQX_User__r.Name; it.due = c.compliancequest__Due_Date__c;
            ncId = c.compliancequest__SQX_Nonconformance__c; status = c.compliancequest__Status__c; open = !CN_DONE.contains(status);
        } else if (recordId != null && recordId.getSObjectType() == compliancequest__SQX_Disposition__c.SObjectType) {
            compliancequest__SQX_Disposition__c d = disposition(recordId);
            it.id = d.Id; it.name = d.Name; it.title = d.compliancequest__Lot_Number__c == null ? d.Name : 'lot ' + d.compliancequest__Lot_Number__c;
            it.assigneeId = d.compliancequest__SQX_User__c; it.assignee = d.compliancequest__SQX_User__r == null ? null : d.compliancequest__SQX_User__r.Name;
            it.due = d.compliancequest__Due_Date__c;
            ncId = d.compliancequest__SQX_Nonconformance__c; status = d.compliancequest__Status__c; open = DISP_OPEN.contains(status);
        } else {
            compliancequest__SQX_Action__c a = action(recordId);
            it.id = a.Id; it.name = a.Name; it.title = a.compliancequest__Title__c; it.assigneeId = a.compliancequest__SQX_User__c;
            it.assignee = a.compliancequest__SQX_User__r == null ? null : a.compliancequest__SQX_User__r.Name; it.due = a.compliancequest__Due_Date__c;
            ncId = a.compliancequest__SQX_Nonconformance__c; status = a.compliancequest__Status__c; open = status == 'Open';
        }
        CqGuard.require(CqGuard.REMIND_REASSIGN, ncId, null);   // the Analyst role and the NC owner
        if (!open) { throw new AuraHandledException(it.name + ' is ' + status + ', so it can no longer be changed here.'); }
        return it;
    }

    static compliancequest__SQX_Containment__c containment(Id recordId) {
        if (recordId == null || recordId.getSObjectType() != compliancequest__SQX_Containment__c.SObjectType) { throw new AuraHandledException('Pick a containment.'); }
        return [SELECT Id, Name, compliancequest__Title__c, compliancequest__Status__c, compliancequest__Due_Date__c, compliancequest__SQX_Nonconformance__c,
                       compliancequest__SQX_User__c, compliancequest__SQX_User__r.Name
                FROM compliancequest__SQX_Containment__c WHERE Id = :recordId WITH USER_MODE];
    }

    /** One disposition, for the checks before it is completed, reminded or reassigned (system mode for the fields; sharing applies). */
    static compliancequest__SQX_Disposition__c disposition(Id recordId) {
        if (recordId == null || recordId.getSObjectType() != compliancequest__SQX_Disposition__c.SObjectType) { throw new AuraHandledException('Pick a disposition.'); }
        List<compliancequest__SQX_Disposition__c> d = [SELECT Id, Name, compliancequest__Status__c, compliancequest__Due_Date__c, compliancequest__SQX_Nonconformance__c,
                       compliancequest__Lot_Number__c, compliancequest__Disposition_Quantity__c, compliancequest__Remaining_Disposition_Quantity__c,
                       compliancequest__SQX_User__c, compliancequest__SQX_User__r.Name
                FROM compliancequest__SQX_Disposition__c WHERE Id = :recordId WITH SYSTEM_MODE];
        if (d.isEmpty()) { throw new AuraHandledException('That disposition is not shared with you.'); }
        return d[0];
    }
    static String num(Decimal v) { return v == null ? '0' : v.stripTrailingZeros().toPlainString(); }

    static Boolean isOwner(compliancequest__SQX_Nonconformance__c nc) {
        // the owner, or an administrator standing in for the owner
        return nc.OwnerId == UserInfo.getUserId() || CqAccess.isAdmin();
    }

    static Id notifyTypeId() {
        String typeName = NOTIFY_TYPE;   // a local for the dynamic query's bind
        for (SObject t : Database.query('SELECT Id FROM CustomNotificationType WHERE DeveloperName = :typeName LIMIT 1')) { return t.Id; }
        return null;
    }

    static compliancequest__SQX_Nonconformance__c nc(Id recordId) {
        if (recordId == null || recordId.getSObjectType() != compliancequest__SQX_Nonconformance__c.SObjectType) { throw new AuraHandledException('This page works on a CQ nonconformance.'); }
        compliancequest__SQX_Nonconformance__c nc = (compliancequest__SQX_Nonconformance__c) CqRead.first([
                SELECT Id, Name, OwnerId, Owner.Name, compliancequest__NC_Title__c, compliancequest__Record_Stage__c, compliancequest__Lot_Number__c,
                       compliancequest__SQX_Part__r.compliancequest__Part_Number__c, compliancequest__SQX_Investigation__c, compliancequest__Status__c,
                       compliancequest__Resolution__c, compliancequest__Closure_Comment__c, compliancequest__Close_Date__c,
                       compliancequest__SQX_CAPA__c, compliancequest__SQX_CAPA__r.Name
                FROM compliancequest__SQX_Nonconformance__c WHERE Id = :recordId WITH SYSTEM_MODE], List<compliancequest__SQX_Nonconformance__c>.class);
        if (nc == null) { throw new AuraHandledException('This nonconformance could not be found, or it is not shared with you.'); }
        return nc;
    }

    static compliancequest__SQX_Action__c action(Id actionId) {
        if (actionId == null || actionId.getSObjectType() != compliancequest__SQX_Action__c.SObjectType) { throw new AuraHandledException('Pick a correction.'); }
        return [SELECT Id, Name, compliancequest__Title__c, compliancequest__Status__c, compliancequest__Due_Date__c, compliancequest__SQX_Nonconformance__c,
                       compliancequest__SQX_User__c, compliancequest__SQX_User__r.Name, compliancequest__Verification_Required__c,
                       compliancequest__SQX_Verification_User__c, compliancequest__SQX_Verification_User__r.Name, compliancequest__Verified_Date__c
                FROM compliancequest__SQX_Action__c WHERE Id = :actionId WITH USER_MODE];
    }
}
