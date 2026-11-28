/**
 * CqImplementWorkspace: the NC owner's page on a nonconformance in Implement (Lou, 27 Nov). Every correction on the NC
 * with who has it, when it is due and where it stands; the owner chases what is late (Send Reminder, Reassign) and
 * verifies what is done when CQ asks for verification. An owner who is also an assignee completes their own correction
 * here, through the same code as the assignee's page (CqCorrectionWorkspace), so the checks and the signature are the same.
 *
 * Verify follows CQ's own Verify (CQ_Quick_Action__mdt CQUI_Action_verify): Activity Code 'implementation_verify' with the
 * comment in Verified Comments. Send Back opens CQ's own Reopen. Reassign changes the action's assignee. Send Reminder
 * sends CQ's own task notification (CQ_Task_Custom_Notification) to the assignee: the bell, and the mobile app.
 * In Verification (every correction done, CQ has completed the NC) the owner closes it here: Resolution Effective or
 * Ineffective (the only values CQ allows once the NC is Complete), the closing summary in CQ's Comments, and the owner's
 * signature, through CQ's own Close (Activity Code 'close'). No override: while a correction is open the NC is not
 * Complete and close() refuses. Reopen Implementation and Escalate to CAPA open CQ's own actions.
 *
 * Containments (Lou, 27 Nov): added in Triage, finished here, in Implement and Verification. The assignee completes their
 * own with CQ's own Complete (containment_complete: Containment Summary and Completion Date), signed first when CQ's
 * policy asks (CqContainmentSignable keeps it in the NC's activity). The owner reminds and reassigns as for corrections.
 * CQ refuses to close an NC while a containment is open, so close() checks first and the view lists what is still open.
 *
 * Dispositions (Lou, 28 Nov): made in Triage, one per lot, assigned to the dispositioner Triage picks. Finished here too,
 * while the NC is still open (CQ completes a disposition only then): the dispositioner (CQ's Assignee, with CQ.AI NC
 * Disposition) records the decision and quantity and signs, through CQ's own Complete (Activity Code 'complete'), the
 * same as the Disposition workspace (signature on the NC, CQ's Completing Disposition policy). The NC owner reminds and
 * reassigns, but does not record someone else's decision. An open disposition also blocks close, as CQ's own rule does.
 */
public with sharing class CqImplementWorkspace {
    public static final String VERIFY = 'implementation_verify';
    public static final String CLOSE = 'close';
    public static final String CONTAIN = 'containment_complete';
    static final Set<String> CN_DONE = new Set<String>{ 'Completed', 'Void' };
    static final Set<String> RESOLUTIONS = new Set<String>{ 'Effective', 'Ineffective' };
    static final String NOTIFY_TYPE = 'CQ_Task_Custom_Notification';
    public static final String DISP_COMPLETE = 'complete';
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
        @AuraEnabled public List<Row> rows = new List<Row>();
        @AuraEnabled public Boolean canNotify = false;    // CQ's task notification type is in the org
        @AuraEnabled public String status; @AuraEnabled public String resolution; @AuraEnabled public String closeComment;
        @AuraEnabled public Date closedOn; @AuraEnabled public Id capaId; @AuraEnabled public String capaName;
        @AuraEnabled public Boolean canClose = false;     // Complete (in Verification), the running user owns it, and may close (CqAccess)
        @AuraEnabled public Boolean mayImplement = false; // may remind and reassign (CQ.AI NC Implement)
        @AuraEnabled public Boolean mayComplete = false;  // may complete their own corrections and containments (CQ.AI NC Complete Corrections)
        @AuraEnabled public Boolean closed = false;
        @AuraEnabled public List<Containment> containments = new List<Containment>();
        @AuraEnabled public List<Blocker> openBeforeClose = new List<Blocker>();
        @AuraEnabled public List<Disposition> dispositions = new List<Disposition>();
        @AuraEnabled public Boolean mayDisposition = false;   // may complete their own dispositions (CQ.AI NC Disposition)
        @AuraEnabled public Boolean dispApproval = false;     // Triage chose disposition approval: CQ's Disposition tab handles it
        @AuraEnabled public List<String> dispTypes = CqDispositionWorkspace.DISPOSITION_TYPES;
    }
    public class Result { @AuraEnabled public String message; @AuraEnabled public Boolean signed = false; }

    @AuraEnabled
    public static View getView(Id recordId) {
        compliancequest__SQX_Nonconformance__c nc = nc(recordId);
        View v = new View();
        v.ncId = nc.Id; v.ncName = nc.Name; v.ncTitle = nc.compliancequest__NC_Title__c;
        v.stageKey = nc.compliancequest__Record_Stage__c;
        v.partNumber = nc.compliancequest__SQX_Part__r == null ? null : nc.compliancequest__SQX_Part__r.compliancequest__Part_Number__c;
        v.lot = nc.compliancequest__Lot_Number__c; v.owner = nc.Owner.Name;
        v.isOwner = isOwner(nc);
        v.status = nc.compliancequest__Status__c; v.resolution = nc.compliancequest__Resolution__c; v.closeComment = nc.compliancequest__Closure_Comment__c;
        v.closedOn = nc.compliancequest__Close_Date__c; v.capaId = nc.compliancequest__SQX_CAPA__c;
        v.capaName = nc.compliancequest__SQX_CAPA__r == null ? null : nc.compliancequest__SQX_CAPA__r.Name;
        v.closed = nc.compliancequest__Status__c == 'Closed';
        v.canClose = v.isOwner && nc.compliancequest__Status__c == 'Complete' && CqAccess.has(CqAccess.CLOSE);
        v.mayImplement = CqAccess.has(CqAccess.IMPLEMENT);
        v.mayComplete = CqAccess.has(CqAccess.COMPLETE);
        Boolean mayVerify = CqAccess.has(CqAccess.VERIFY);
        for (compliancequest__SQX_Nonconformance__c s : [SELECT toLabel(compliancequest__Record_Stage__c) FROM compliancequest__SQX_Nonconformance__c WHERE Id = :nc.Id WITH USER_MODE]) {
            v.stage = s.compliancequest__Record_Stage__c;
        }
        if (nc.compliancequest__SQX_Investigation__c != null) {
            for (compliancequest__SQX_Root_Cause__c r : [
                    SELECT compliancequest__SQX_Root_Cause_Code__r.Name, toLabel(compliancequest__Category__c), compliancequest__Description__c
                    FROM compliancequest__SQX_Root_Cause__c WHERE compliancequest__SQX_Investigation__c = :nc.compliancequest__SQX_Investigation__c
                    WITH USER_MODE ORDER BY CreatedDate LIMIT 1]) {
                String head = r.compliancequest__SQX_Root_Cause_Code__r != null ? r.compliancequest__SQX_Root_Cause_Code__r.Name : r.compliancequest__Category__c;
                v.rootCause = String.isNotBlank(r.compliancequest__Description__c) ? r.compliancequest__Description__c.stripHtmlTags().left(200) : head;
            }
        }
        Id me = UserInfo.getUserId();
        Map<Id, Row> byId = new Map<Id, Row>();
        for (compliancequest__SQX_Action__c a : [
                SELECT Id, Name, compliancequest__Title__c, compliancequest__Description__c, compliancequest__Plan_Type__c, compliancequest__Status__c,
                       compliancequest__Due_Date__c, compliancequest__Completion_Date__c, compliancequest__Completed_By__c, compliancequest__Remark__c,
                       compliancequest__Activity_Comment__c, compliancequest__SQX_User__c, compliancequest__SQX_User__r.Name,
                       compliancequest__Verification_Required__c, compliancequest__SQX_Verification_User__c, compliancequest__SQX_Verification_User__r.Name,
                       compliancequest__Verified_Date__c, compliancequest__Verified_By__c, compliancequest__Verified_Comments__c
                FROM compliancequest__SQX_Action__c
                WHERE compliancequest__SQX_Nonconformance__c = :nc.Id AND compliancequest__Status__c != null
                WITH USER_MODE ORDER BY compliancequest__Due_Date__c NULLS LAST, Name LIMIT 200]) {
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
            // the named verifier verifies; with nobody named, the NC owner does
            r.canVerify = mayVerify && r.toVerify && (r.verifierId != null ? r.verifierId == me : v.isOwner);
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
        v.mayDisposition = CqAccess.has(CqAccess.DISPOSITION);
        v.dispApproval = dispApproval(nc.Id);
        v.openBeforeClose = blockers(v);
        v.canNotify = notifyTypeId() != null;
        return v;
    }

    static List<Containment> containments(Id ncId, Id me) {
        List<Containment> out = new List<Containment>();
        Map<Id, Containment> byId = new Map<Id, Containment>();
        for (compliancequest__SQX_Containment__c c : [
                SELECT Id, Name, compliancequest__Title__c, compliancequest__Description__c, compliancequest__Status__c, compliancequest__Due_Date__c,
                       compliancequest__Completion_Date__c, compliancequest__Completed_By__c, compliancequest__Containment_Summary__c,
                       compliancequest__SQX_User__c, compliancequest__SQX_User__r.Name
                FROM compliancequest__SQX_Containment__c WHERE compliancequest__SQX_Nonconformance__c = :ncId
                WITH USER_MODE ORDER BY compliancequest__Due_Date__c NULLS LAST, Name LIMIT 100]) {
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
    static List<Disposition> dispositions(Id ncId, Id me) {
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

    static Boolean dispApproval(Id ncId) {
        try {
            for (compliancequest__SQX_Nonconformance__c n : [SELECT compliancequest__Disposition_Approval__c FROM compliancequest__SQX_Nonconformance__c WHERE Id = :ncId WITH USER_MODE]) {
                return n.compliancequest__Disposition_Approval__c == true;
            }
        } catch (QueryException e) { /* not readable: treated as no approval; CQ still enforces its own */ }
        return false;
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

    /**
     * The dispositioner completes their disposition: the decision, how many units, when, and why (Use As Is needs a reason),
     * signed first when CQ's Completing Disposition policy asks (on the NC, as the Disposition workspace signs). Saved through
     * CQ's own Complete; if CQ does not complete it, nothing stays. Fewer units than are left leaves a new draft for the rest.
     */
    @AuraEnabled
    public static Result completeDisposition(Id dispositionId, String dispositionType, Decimal quantity, String completedOn,
                                             String justification, String comment, String password) {
        CqAccess.require(CqAccess.DISPOSITION);
        compliancequest__SQX_Disposition__c d = disposition(dispositionId);
        if (d.compliancequest__SQX_User__c != UserInfo.getUserId() && !CqAccess.isAdmin()) {
            throw new AuraHandledException('Only ' + (d.compliancequest__SQX_User__r == null ? 'the dispositioner' : d.compliancequest__SQX_User__r.Name) + ' can complete ' + d.Name + '.');
        }
        String status = d.compliancequest__Status__c;
        if (status == 'In Approval') { throw new AuraHandledException(d.Name + ' is waiting for approval. Finish it from CQ\'s Disposition tab once it is approved.'); }
        if (!DISP_OPEN.contains(status)) { throw new AuraHandledException(d.Name + ' is ' + status + ', so it can no longer be changed here.'); }
        compliancequest__SQX_Nonconformance__c nc = nc(d.compliancequest__SQX_Nonconformance__c);
        if (nc.compliancequest__Status__c != 'Open') {
            throw new AuraHandledException(nc.Name + ' is ' + nc.compliancequest__Status__c + '. CQ completes a disposition only while the NC is open: reopen implementation first.');
        }
        if (dispApproval(nc.Id)) { throw new AuraHandledException(nc.Name + ' needs disposition approval, which this page does not do yet. Use CQ\'s Disposition tab.'); }
        if (String.isBlank(dispositionType) || !CqDispositionWorkspace.DISPOSITION_TYPES.contains(dispositionType)) { throw new AuraHandledException('Choose the decision: Scrap, Rework, Return To Vendor or Use As Is.'); }
        Decimal left = d.compliancequest__Remaining_Disposition_Quantity__c != null ? d.compliancequest__Remaining_Disposition_Quantity__c : d.compliancequest__Disposition_Quantity__c;
        if (quantity == null || quantity <= 0) { throw new AuraHandledException('Enter how many units.'); }
        if (left != null && quantity > left) { throw new AuraHandledException(d.Name + ' has ' + num(left) + ' left to dispose, not ' + num(quantity) + '.'); }
        if (dispositionType == CqDispositionWorkspace.USE_AS_IS && String.isBlank(justification)) { throw new AuraHandledException('Use As Is needs a justification.'); }
        Date doneOn;
        try { doneOn = String.isBlank(completedOn) ? Date.today() : Date.valueOf(completedOn); }
        catch (Exception e) { throw new AuraHandledException('Enter the date it was completed.'); }
        if (doneOn > Date.today()) { throw new AuraHandledException('The completion date cannot be in the future.'); }

        Result res = new Result();
        Savepoint sp = Database.setSavepoint();
        String lot = d.compliancequest__Lot_Number__c == null ? '' : ' (lot ' + d.compliancequest__Lot_Number__c + ')';
        CqNcSignable.signing = ('completing ' + d.Name + lot + ': ' + num(quantity) + ' ' + dispositionType).left(1000);
        try {
            res.signed = CqEsign.sign(nc.Id, CqDispositionWorkspace.SIGN_ACTION, comment, password, true);
        } catch (AuraHandledException e) {
            Database.rollback(sp);
            throw e;
        }
        try {
            compliancequest__SQX_Disposition__c up = new compliancequest__SQX_Disposition__c(Id = d.Id,
                compliancequest__Disposition_Type__c = dispositionType, compliancequest__Actual_Quantity_Disposed__c = quantity,
                compliancequest__Disposition_Justification__c = String.isBlank(justification) ? null : justification.trim().left(32768),
                compliancequest__Completed_On__c = doneOn, compliancequest__Completed_By__c = UserInfo.getName().left(80),
                compliancequest__Activity_Code__c = DISP_COMPLETE);
            // fewer units than the draft was made for: the draft becomes this part, the rest gets a new draft below
            if (d.compliancequest__Disposition_Quantity__c != quantity) { up.compliancequest__Disposition_Quantity__c = quantity; }
            update as user up;
        } catch (DmlException e) {
            Database.rollback(sp);
            throw new AuraHandledException(d.Name + ' was not completed: ' + e.getDmlMessage(0));
        } catch (SecurityException e) {
            Database.rollback(sp);
            throw new AuraHandledException(d.Name + ' was not completed: ' + CqSave.DENIED);
        }
        String now = disposition(d.Id).compliancequest__Status__c;
        if (now != 'Complete') {
            Database.rollback(sp);
            throw new AuraHandledException(d.Name + ' was not completed: CQ kept it ' + now + ', so nothing was saved and no signature was recorded. Complete it from CQ\'s Disposition tab for now.');
        }
        res.message = d.Name + ' completed: ' + num(quantity) + ' ' + dispositionType + '.';
        if (left != null && quantity < left) {
            try {
                List<String> rest = CqTriageNext.createDraftDispositions(nc.Id, d.compliancequest__Due_Date__c == null ? Date.today().addDays(CqTriageNext.DISPOSITION_DAYS) : d.compliancequest__Due_Date__c, UserInfo.getUserId());
                if (!rest.isEmpty()) { res.message += ' The ' + num(left - quantity) + ' left ' + (left - quantity == 1 ? 'is' : 'are') + ' in a new disposition.'; }
            } catch (Exception e) { /* completed; a missing draft for the rest is not worth failing over */ }
        }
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
        CqAccess.require(CqAccess.VERIFY);
        compliancequest__SQX_Action__c a = action(actionId);
        compliancequest__SQX_Nonconformance__c nc = nc(a.compliancequest__SQX_Nonconformance__c);
        Boolean waiting = a.compliancequest__Verification_Required__c == 'Yes' && a.compliancequest__Status__c == 'Complete' && a.compliancequest__Verified_Date__c == null;
        if (!waiting) { throw new AuraHandledException(a.Name + ' is not waiting for verification.'); }
        Boolean mineToVerify = a.compliancequest__SQX_Verification_User__c != null ? a.compliancequest__SQX_Verification_User__c == UserInfo.getUserId() : isOwner(nc);
        if (!mineToVerify) {
            throw new AuraHandledException('Only ' + (a.compliancequest__SQX_Verification_User__r == null ? 'the NC owner' : a.compliancequest__SQX_Verification_User__r.Name) + ' can verify ' + a.Name + '.');
        }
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

    /** The owner closes the NC once every correction is done: the resolution, the closing summary, and their signature. */
    @AuraEnabled
    public static Result close(Id recordId, String resolution, String summary, String comment, String password) {
        CqAccess.require(CqAccess.CLOSE);
        compliancequest__SQX_Nonconformance__c nc = nc(recordId);
        if (!isOwner(nc)) { throw new AuraHandledException('Only the NC owner can close ' + nc.Name + '.'); }
        if (nc.compliancequest__Status__c != 'Complete') {
            throw new AuraHandledException(nc.compliancequest__Status__c == 'Closed' ? nc.Name + ' is already closed.' : nc.Name + ' is not ready to close: every correction has to be done first.');
        }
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
                + ' still open. CQ completes a disposition only while the NC is open, so reopen implementation to finish it.');
        }
        if (!RESOLUTIONS.contains(resolution)) { throw new AuraHandledException('Pick Effective or Ineffective.'); }
        if (String.isBlank(summary)) { throw new AuraHandledException('Write the closing summary.'); }
        Result res = new Result();
        Savepoint sp = Database.setSavepoint();
        CqNcSignable.signing = ('closing ' + nc.Name + ' as ' + resolution).left(1000);
        try {
            res.signed = CqEsign.sign(nc.Id, CLOSE, comment, password, true);
        } catch (AuraHandledException e) {
            Database.rollback(sp);
            throw e;
        }
        try {
            update as user new compliancequest__SQX_Nonconformance__c(Id = nc.Id, compliancequest__Activity_Code__c = CLOSE,
                compliancequest__Resolution__c = resolution, compliancequest__Closure_Comment__c = summary.trim().left(32768));
        } catch (DmlException e) {
            Database.rollback(sp);
            throw new AuraHandledException(nc.Name + ' was not closed: ' + e.getDmlMessage(0));
        } catch (SecurityException e) {
            Database.rollback(sp);
            throw new AuraHandledException(nc.Name + ' was not closed: ' + CqSave.DENIED);
        }
        // CQ decides whether the NC is closed; if it did not close it, nothing stays (no signature for a close that did not happen)
        String now = nc(nc.Id).compliancequest__Status__c;
        if (now != 'Closed') {
            Database.rollback(sp);
            throw new AuraHandledException(nc.Name + ' was not closed: CQ kept it ' + now + ', so nothing was saved and no signature was recorded. Close it with CQ\'s Close for now.');
        }
        res.message = nc.Name + ' closed, ' + resolution + '.';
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
        CqAccess.require(CqAccess.IMPLEMENT);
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
        if (!isOwner(nc(ncId))) { throw new AuraHandledException('Only the NC owner can do this.'); }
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
        return [SELECT Id, Name, OwnerId, Owner.Name, compliancequest__NC_Title__c, compliancequest__Record_Stage__c, compliancequest__Lot_Number__c,
                       compliancequest__SQX_Part__r.compliancequest__Part_Number__c, compliancequest__SQX_Investigation__c, compliancequest__Status__c,
                       compliancequest__Resolution__c, compliancequest__Closure_Comment__c, compliancequest__Close_Date__c,
                       compliancequest__SQX_CAPA__c, compliancequest__SQX_CAPA__r.Name
                FROM compliancequest__SQX_Nonconformance__c WHERE Id = :recordId WITH USER_MODE];
    }

    static compliancequest__SQX_Action__c action(Id actionId) {
        if (actionId == null || actionId.getSObjectType() != compliancequest__SQX_Action__c.SObjectType) { throw new AuraHandledException('Pick a correction.'); }
        return [SELECT Id, Name, compliancequest__Title__c, compliancequest__Status__c, compliancequest__Due_Date__c, compliancequest__SQX_Nonconformance__c,
                       compliancequest__SQX_User__c, compliancequest__SQX_User__r.Name, compliancequest__Verification_Required__c,
                       compliancequest__SQX_Verification_User__c, compliancequest__SQX_Verification_User__r.Name, compliancequest__Verified_Date__c
                FROM compliancequest__SQX_Action__c WHERE Id = :actionId WITH USER_MODE];
    }
}
