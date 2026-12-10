/**
 * Triage, step 1: Impact (Lou, 28 Nov 2026; board "Lots on an NC"). Replaces the Containment step.
 *
 * The lots that have the problem, how many units of each, and the containment holding each one. People only ever see
 * "lot": each one is a CQ Impacted Product (part, lot, quantity), which Disposition works from later. The NC's own lot
 * (the reported one) is always first and cannot be removed here; when the NC has a lot that is not stored yet (no
 * quantity was known when it was saved, CqNcLots), it is shown as pending, and the triager enters its quantity.
 *
 * A containment made for one lot is linked to it (our Lot field on CQ's containment, Impacted_Lot__c); one made for all
 * lots has no lot and shows on every row.
 *
 * CQ.AI suggests other lots to check: other lots of the same part that share a supplier lot or a sterilization load with
 * one of this NC's lots, have a complaint reporting the same problem (a telling word shared with the NC's title and
 * description), or were made within 10 days of one. Only real matches from
 * CQ's lot records and complaints are shown; a reason with no data behind it never appears.
 *
 * Board 11 (Lou, 29 Nov):
 *  - Where Is It? on each lot (our Where_Is_It__c on CQ's Impacted Product): In Stock, In Production, At Receiving, Shipped,
 *    In Finished Goods, Unknown. It drives the containment suggestions. Blank until said; when the Lot Stock or Lot Shipment
 *    records know something, that is offered (whereFrom = 'lot records') until the triager picks.
 *  - A containment opens in our pop-up to be changed (updateContainment) or removed (removeContainment: a Draft one is
 *    deleted, a started one is voided through CQ's own void action, so the record stays).
 *  - Other NCs on These Lots: every other NC with one of these lots, open first, newest first. Possibly Related marks one to
 *    look at without saying it is the same problem; kept on this NC (Possibly_Related__c, Ids) and shown on the other NC's
 *    list too.
 *
 * Board 15 (Lou, 29 Nov): a lot of a serialized part (Serialized on the part) is scoped by serial number. Its quantity is the
 * count of units picked from the ERP's units of the lot (CqNcUnits), and Where Is It? comes from where those units are.
 */
public with sharing class CqTriageImpact {
    public static final Integer NEAR_DAYS = 10;
    public static final Integer MAX_SUGGESTIONS = 6;

    public class Ref {
        @AuraEnabled public Id id; @AuraEnabled public String name; @AuraEnabled public String title;
        @AuraEnabled public String description; @AuraEnabled public Date due; @AuraEnabled public String status;
        @AuraEnabled public Id assigneeId; @AuraEnabled public String assigneeName;
    }
    public class OtherNc {
        @AuraEnabled public Id id; @AuraEnabled public String name; @AuraEnabled public String title; @AuraEnabled public String lot;
        @AuraEnabled public String stage; @AuraEnabled public String owner; @AuraEnabled public Date reported;
        @AuraEnabled public Boolean open = true;
        @AuraEnabled public Boolean related = false;      // marked Possibly Related here
        @AuraEnabled public Boolean relatedThere = false; // the other NC marked this one
    }
    public static final List<String> PLACES = new List<String>{ 'In Stock', 'In Production', 'At Receiving', 'Shipped', 'In Finished Goods', 'Unknown' };
    public class Lot {
        @AuraEnabled public Id id;                      // the Impacted Product; null for the pending reported lot
        @AuraEnabled public String lot;
        @AuraEnabled public String part;
        @AuraEnabled public Decimal qty;
        @AuraEnabled public Boolean reported = false;   // the NC's own lot
        @AuraEnabled public Boolean pending = false;    // the NC's own lot, not stored yet: needs a quantity
        @AuraEnabled public Boolean canRemove = false;
        @AuraEnabled public Decimal disposed = 0;
        @AuraEnabled public List<Ref> containments = new List<Ref>();
        @AuraEnabled public String whereIs;             // saved, or offered from the lot records
        @AuraEnabled public String whereFrom;           // 'lot records' while it is only offered; 'ERP' for picked units
        @AuraEnabled public Id partId;
        @AuraEnabled public Boolean serialized = false; // its part is serialized: units are picked, not a quantity typed (board 15)
        @AuraEnabled public Integer units;              // serialized: the units picked on this NC
        @AuraEnabled public Integer lotUnits;           // serialized: the lot's units in the ERP
        @AuraEnabled public String whereSplit;          // serialized, units in several places: In Stock 8 · Shipped 2
    }
    public class Suggestion {
        @AuraEnabled public String lot; @AuraEnabled public String why; @AuraEnabled public String status;
        @AuraEnabled public Integer rank;
    }
    public class Impact {
        @AuraEnabled public List<Lot> lots = new List<Lot>();
        @AuraEnabled public List<Ref> allLots = new List<Ref>();     // containments for every lot
        @AuraEnabled public List<Suggestion> suggestions = new List<Suggestion>();
        @AuraEnabled public String partName; @AuraEnabled public Id partId;
        @AuraEnabled public String reportedLot;
        @AuraEnabled public Boolean editable = true;                 // CQ refuses changes to lots from Implement on
        @AuraEnabled public Decimal defective;
        @AuraEnabled public List<OtherNc> others = new List<OtherNc>();
        @AuraEnabled public List<String> whereOptions = PLACES;
        @AuraEnabled public Boolean serialized = false;              // the NC's part: a lot added here is scoped by serial number
    }

    @AuraEnabled
    public static Impact getImpact(Id recordId) {
        compliancequest__SQX_Nonconformance__c nc = nc(recordId);
        Impact x = new Impact();
        x.partId = nc.compliancequest__SQX_Part__c;
        x.partName = nc.compliancequest__SQX_Part__r == null ? null : partLabel(nc.compliancequest__SQX_Part__r);
        x.reportedLot = String.isBlank(nc.compliancequest__Lot_Number__c) ? null : nc.compliancequest__Lot_Number__c.trim();
        x.defective = nc.compliancequest__Defective_Quantity__c;
        x.editable = !CqNcLots.LOCKED.contains(nc.compliancequest__Record_Stage__c);

        Map<Id, Lot> byId = new Map<Id, Lot>();
        Boolean reportedStored = false;
        for (compliancequest__SQX_NC_Impacted_Product__c ip : ((List<compliancequest__SQX_NC_Impacted_Product__c>) CqRead.rows([
                SELECT Id, compliancequest__Lot_Number__c, compliancequest__Lot_Quantity__c, compliancequest__Total_Quantity_Disposed__c,
                       compliancequest__SQX_Impacted_Part__c, compliancequest__SQX_Impacted_Part__r.Name, compliancequest__SQX_Impacted_Part__r.compliancequest__Part_Number__c
                FROM compliancequest__SQX_NC_Impacted_Product__c WHERE compliancequest__SQX_Nonconformance__c = :recordId
                WITH SYSTEM_MODE ORDER BY CreatedDate, Name], List<compliancequest__SQX_NC_Impacted_Product__c>.class))) {
            Lot l = new Lot();
            l.id = ip.Id; l.lot = ip.compliancequest__Lot_Number__c; l.qty = ip.compliancequest__Lot_Quantity__c;
            l.partId = ip.compliancequest__SQX_Impacted_Part__c == null ? x.partId : ip.compliancequest__SQX_Impacted_Part__c;
            l.part = ip.compliancequest__SQX_Impacted_Part__r == null ? x.partName : partLabel(ip.compliancequest__SQX_Impacted_Part__r);
            l.disposed = ip.compliancequest__Total_Quantity_Disposed__c == null ? 0 : ip.compliancequest__Total_Quantity_Disposed__c;
            l.reported = x.reportedLot != null && CqNcLots.same(l.lot, x.reportedLot) && !reportedStored;
            if (l.reported) { reportedStored = true; }
            l.canRemove = x.editable && !l.reported && l.disposed == 0;
            byId.put(l.id, l);
            x.lots.add(l);
        }
        if (x.reportedLot != null && !reportedStored) {
            Lot p = new Lot();
            p.lot = x.reportedLot; p.part = x.partName; p.reported = true; p.pending = true; p.partId = x.partId;
            p.qty = nc.compliancequest__Defective_Quantity__c != null && nc.compliancequest__Defective_Quantity__c > 0 ? nc.compliancequest__Defective_Quantity__c : null;
            x.lots.add(p);   // put first below
        }
        // the reported lot first, then the others in the order they were added
        List<Lot> ordered = new List<Lot>();
        for (Lot l : x.lots) { if (l.reported) { ordered.add(l); } }
        for (Lot l : x.lots) { if (!l.reported) { ordered.add(l); } }
        x.lots = ordered;

        for (compliancequest__SQX_Containment__c c : ((List<compliancequest__SQX_Containment__c>) CqRead.rows([SELECT Id, Name, compliancequest__Title__c, Impacted_Lot__c,
                compliancequest__Description__c, compliancequest__Due_Date__c, compliancequest__Status__c, compliancequest__SQX_User__c, compliancequest__SQX_User__r.Name
                FROM compliancequest__SQX_Containment__c WHERE compliancequest__SQX_Nonconformance__c = :recordId
                AND compliancequest__Status__c != 'Void' WITH SYSTEM_MODE ORDER BY CreatedDate, Name], List<compliancequest__SQX_Containment__c>.class))) {
            Ref r = new Ref(); r.id = c.Id; r.name = c.Name; r.title = c.compliancequest__Title__c;
            r.description = c.compliancequest__Description__c; r.due = c.compliancequest__Due_Date__c; r.status = c.compliancequest__Status__c;
            r.assigneeId = c.compliancequest__SQX_User__c; r.assigneeName = c.compliancequest__SQX_User__r == null ? null : c.compliancequest__SQX_User__r.Name;
            if (c.Impacted_Lot__c != null && byId.containsKey(c.Impacted_Lot__c)) { byId.get(c.Impacted_Lot__c).containments.add(r); }
            else { x.allLots.add(r); }
        }
        if (x.partId != null) { x.suggestions = suggest(x, words(nc.compliancequest__NC_Title__c + ' ' + nc.compliancequest__Description__c, nc.compliancequest__SQX_Part__r)); }
        whereIs(x, byId.keySet());
        CqNcUnits.annotate(x);
        x.others = others(recordId, x.lots);
        return x;
    }

    // ------------------------------------------------------------ where each lot is (board 11)

    /** Where each lot is: what the triager said, else what the lot records show (shipped, or units in stock). */
    static void whereIs(Impact x, Set<Id> ids) {
        Map<Id, String> said = new Map<Id, String>();
        if (!ids.isEmpty()) {
            for (compliancequest__SQX_NC_Impacted_Product__c ip : [SELECT Id, Where_Is_It__c FROM compliancequest__SQX_NC_Impacted_Product__c
                    WHERE Id IN :ids WITH SYSTEM_MODE]) {
                if (String.isNotBlank(ip.Where_Is_It__c)) { said.put(ip.Id, ip.Where_Is_It__c); }
            }
        }
        Set<String> names = new Set<String>();
        for (Lot l : x.lots) { if (l.lot != null && (l.id == null || !said.containsKey(l.id))) { names.add(l.lot); } }
        Map<String, String> offered = new Map<String, String>();
        if (!names.isEmpty()) {
            try {
                Map<String, CqLotStock.Stock> stock = CqLotStock.forLots(names);
                for (String n : stock.keySet()) { if (stock.get(n).total != null && stock.get(n).total > 0) { offered.put(n.trim().toUpperCase(), 'In Stock'); } }
                Map<String, Decimal> sent = CqLotShipments.totals(names);
                for (String n : sent.keySet()) { if (sent.get(n) != null && sent.get(n) > 0) { offered.put(n.trim().toUpperCase(), 'Shipped'); } }
            } catch (Exception e) {
                offered.clear();   // the lot records are optional: without them nothing is offered
            }
        }
        for (Lot l : x.lots) {
            if (l.id != null && said.containsKey(l.id)) { l.whereIs = said.get(l.id); continue; }
            String k = l.lot == null ? null : l.lot.trim().toUpperCase();
            if (k != null && offered.containsKey(k)) { l.whereIs = offered.get(k); l.whereFrom = 'lot records'; }
        }
    }

    /** Saves where a lot is (blank clears it). The lot must be stored on this NC. */
    @AuraEnabled
    public static void setWhere(Id recordId, Id impactedId, String value) {
        compliancequest__SQX_Nonconformance__c nc = nc(recordId);
        requireEdit(nc);
        String v = String.isBlank(value) ? null : value.trim();
        if (v != null && !PLACES.contains(v)) { throw new AuraHandledException('Choose where the lot is from the list.'); }
        List<compliancequest__SQX_NC_Impacted_Product__c> ip = [SELECT Id FROM compliancequest__SQX_NC_Impacted_Product__c
            WHERE Id = :impactedId AND compliancequest__SQX_Nonconformance__c = :recordId WITH SYSTEM_MODE];
        if (ip.isEmpty()) { throw new AuraHandledException('Save the lot\'s quantity first.'); }
        // our own field: written in system mode once the checks above pass, so no field permission is needed
        Database.SaveResult r = Database.update(new compliancequest__SQX_NC_Impacted_Product__c(Id = impactedId, Where_Is_It__c = v), false, AccessLevel.SYSTEM_MODE);
        if (!r.isSuccess()) { throw new AuraHandledException('It was not saved: ' + r.getErrors()[0].getMessage()); }
    }

    // ------------------------------------------------------------ other NCs on these lots (board 11)

    public static final Integer MAX_OTHERS = 50;

    /** Every other NC with one of these lots (its own lot, or a lot added to it), open first, newest first. */
    public static List<OtherNc> others(Id recordId, List<Lot> lots) {
        Set<String> names = new Set<String>();
        for (Lot l : lots) { if (String.isNotBlank(l.lot)) { names.add(l.lot.trim()); } }
        List<OtherNc> out = new List<OtherNc>();
        if (names.isEmpty()) { return out; }
        Map<Id, String> lotOf = new Map<Id, String>();
        for (compliancequest__SQX_NC_Impacted_Product__c ip : [SELECT compliancequest__SQX_Nonconformance__c, compliancequest__Lot_Number__c
                FROM compliancequest__SQX_NC_Impacted_Product__c WHERE compliancequest__Lot_Number__c IN :names
                AND compliancequest__SQX_Nonconformance__c != :recordId WITH SYSTEM_MODE LIMIT 500]) {
            if (!lotOf.containsKey(ip.compliancequest__SQX_Nonconformance__c)) { lotOf.put(ip.compliancequest__SQX_Nonconformance__c, ip.compliancequest__Lot_Number__c); }
        }
        Set<Id> also = lotOf.keySet();
        Set<String> mine = related(recordId);
        List<OtherNc> openRows = new List<OtherNc>(), closedRows = new List<OtherNc>();
        for (compliancequest__SQX_Nonconformance__c n : (List<compliancequest__SQX_Nonconformance__c>) CqRead.rows([
                SELECT Id, Name, compliancequest__NC_Title__c, compliancequest__Record_Stage__c, compliancequest__Status__c, compliancequest__Lot_Number__c,
                       Owner.Name, CreatedDate
                FROM compliancequest__SQX_Nonconformance__c
                WHERE Id != :recordId AND (compliancequest__Lot_Number__c IN :names OR Id IN :also)
                WITH SYSTEM_MODE ORDER BY CreatedDate DESC LIMIT 200], List<compliancequest__SQX_Nonconformance__c>.class)) {
            OtherNc o = new OtherNc();
            o.id = n.Id; o.name = n.Name; o.title = n.compliancequest__NC_Title__c;
            o.lot = lotOf.containsKey(n.Id) ? lotOf.get(n.Id) : n.compliancequest__Lot_Number__c;
            o.stage = CqTriageInbox.stageLabel(n.compliancequest__Record_Stage__c);
            o.owner = n.Owner == null ? null : n.Owner.Name;
            o.reported = n.CreatedDate == null ? null : n.CreatedDate.date();
            o.open = !CqTriageInbox.DONE.contains(n.compliancequest__Status__c) && n.compliancequest__Record_Stage__c != 'Closed';
            o.related = mine.contains(String.valueOf(n.Id));
            if (o.open) { openRows.add(o); } else { closedRows.add(o); }
        }
        out.addAll(openRows); out.addAll(closedRows);
        while (out.size() > MAX_OTHERS) { out.remove(out.size() - 1); }
        // the other NC marked this one Possibly Related: shown here too
        Map<Id, OtherNc> byId = new Map<Id, OtherNc>();
        for (OtherNc o : out) { byId.put(o.id, o); }
        if (!byId.isEmpty()) {
            Set<Id> ids = byId.keySet();
            String me = String.valueOf(recordId);
            for (compliancequest__SQX_Nonconformance__c n : [SELECT Id, Possibly_Related__c FROM compliancequest__SQX_Nonconformance__c
                    WHERE Id IN :ids WITH SYSTEM_MODE]) {
                if (String.isNotBlank(n.Possibly_Related__c) && n.Possibly_Related__c.contains(me)) { byId.get(n.Id).relatedThere = true; }
            }
        }
        return out;
    }

    /** The NCs this NC marked Possibly Related, as Ids. */
    static Set<String> related(Id recordId) {
        Set<String> out = new Set<String>();
        for (compliancequest__SQX_Nonconformance__c n : [SELECT Possibly_Related__c FROM compliancequest__SQX_Nonconformance__c WHERE Id = :recordId WITH SYSTEM_MODE]) {
            if (String.isNotBlank(n.Possibly_Related__c)) {
                for (String s : n.Possibly_Related__c.split(',')) { if (String.isNotBlank(s)) { out.add(s.trim()); } }
            }
        }
        return out;
    }

    /** Marks another NC Possibly Related (marked = true) or takes the mark off (marked = false). Returns whether it is marked now. */
    @AuraEnabled
    public static Boolean markRelated(Id recordId, Id otherId, Boolean marked) {
        compliancequest__SQX_Nonconformance__c nc = nc(recordId);
        requireEdit(nc);
        if (otherId == null || otherId == recordId) { throw new AuraHandledException('Choose another NC.'); }
        Set<String> ids = related(recordId);
        if (marked == true) { ids.add(String.valueOf(otherId)); } else { ids.remove(String.valueOf(otherId)); }
        List<String> sorted = new List<String>(ids);
        sorted.sort();
        // our own field: written in system mode once the checks above pass
        Database.SaveResult r = Database.update(new compliancequest__SQX_Nonconformance__c(Id = recordId,
            Possibly_Related__c = sorted.isEmpty() ? null : String.join(sorted, ',')), false, AccessLevel.SYSTEM_MODE);
        if (!r.isSuccess()) { throw new AuraHandledException('It was not saved: ' + r.getErrors()[0].getMessage()); }
        return marked == true;
    }

    // ------------------------------------------------------------ a containment: change or remove (board 11)

    /** Changes a containment from our pop-up (title, description, due date, assignee). CQ's own rules apply. */
    @AuraEnabled
    public static void updateContainment(Id recordId, Id containmentId, String title, String description, String dueDate, Id assigneeId) {
        if (String.isBlank(title)) { throw new AuraHandledException('Give the containment a title.'); }
        if (String.isBlank(dueDate)) { throw new AuraHandledException('Set a due date.'); }
        containmentOf(recordId, containmentId);
        try {
            update as user new compliancequest__SQX_Containment__c(Id = containmentId, compliancequest__Title__c = title.trim().left(255),
                compliancequest__Description__c = String.isBlank(description) ? null : description.trim(),
                compliancequest__Due_Date__c = Date.valueOf(dueDate),
                compliancequest__SQX_User__c = assigneeId == null ? UserInfo.getUserId() : assigneeId);
        } catch (DmlException e) {
            throw new AuraHandledException('CQ did not accept the change: ' + e.getDmlMessage(0));
        } catch (SecurityException e) {
            throw new AuraHandledException('CQ did not accept the change: ' + CqSave.DENIED);
        }
    }

    /** Removes a containment: a Draft one is deleted; a started one is voided through CQ's own void action, so it stays on record. */
    @AuraEnabled
    public static void removeContainment(Id recordId, Id containmentId) {
        compliancequest__SQX_Containment__c c = containmentOf(recordId, containmentId);
        if (c.compliancequest__Status__c == 'Completed') { throw new AuraHandledException(c.Name + ' is complete, so it stays.'); }
        try {
            if (c.compliancequest__Status__c == 'Draft') {
                delete as user new compliancequest__SQX_Containment__c(Id = containmentId);
            } else {
                update as user new compliancequest__SQX_Containment__c(Id = containmentId, compliancequest__Activity_Code__c = 'containment_void',
                    compliancequest__Activity_Comment__c = 'Removed in triage by ' + UserInfo.getName() + '.');
            }
        } catch (DmlException e) {
            throw new AuraHandledException('CQ did not remove ' + c.Name + ': ' + e.getDmlMessage(0));
        } catch (SecurityException e) {
            throw new AuraHandledException('CQ did not remove ' + c.Name + ': ' + CqSave.DENIED);
        }
    }

    static compliancequest__SQX_Containment__c containmentOf(Id recordId, Id containmentId) {
        List<compliancequest__SQX_Containment__c> cs = [SELECT Id, Name, compliancequest__Status__c FROM compliancequest__SQX_Containment__c
            WHERE Id = :containmentId AND compliancequest__SQX_Nonconformance__c = :recordId WITH SYSTEM_MODE];
        if (cs.isEmpty()) { throw new AuraHandledException('That containment is not on this NC.'); }
        return cs[0];
    }

    /** Changes on this step need edit access to the NC (an administrator always has it), and the NC before Implement. */
    public static void requireEdit(compliancequest__SQX_Nonconformance__c nc) {
        if (CqNcLots.LOCKED.contains(nc.compliancequest__Record_Stage__c)) { throw new AuraHandledException('Lots can\'t change once the NC is in Implement.'); }
        if (CqAccess.isAdmin()) { return; }
        Id me = UserInfo.getUserId(); Id rid = nc.Id;
        for (SObject r : Database.query('SELECT RecordId, HasEditAccess FROM UserRecordAccess WHERE UserId = :me AND RecordId = :rid')) {
            if ((Boolean) r.get('HasEditAccess')) { return; }
        }
        throw new AuraHandledException('You can\'t change this NC.');
    }

    /** Saves a lot: a new one (impactedId null, lot named), the pending reported lot (its quantity), or a quantity change. */
    @AuraEnabled
    public static Id saveLot(Id recordId, Id impactedId, String lot, Decimal quantity) {
        compliancequest__SQX_Nonconformance__c nc = nc(recordId);
        if (CqNcLots.LOCKED.contains(nc.compliancequest__Record_Stage__c)) { throw new AuraHandledException('Lots can\'t change once the NC is in Implement.'); }
        if (quantity == null || quantity <= 0) { throw new AuraHandledException('Enter how many units have the problem.'); }
        if (quantity.scale() > 2) { throw new AuraHandledException('Enter the quantity with at most two decimal places.'); }
        try {
            if (impactedId != null) {
                compliancequest__SQX_NC_Impacted_Product__c ip = [SELECT Id, compliancequest__SQX_Nonconformance__c FROM compliancequest__SQX_NC_Impacted_Product__c
                    WHERE Id = :impactedId WITH USER_MODE];
                if (ip.compliancequest__SQX_Nonconformance__c != recordId) { throw new AuraHandledException('That lot is not on this NC.'); }
                update as user new compliancequest__SQX_NC_Impacted_Product__c(Id = impactedId, compliancequest__Lot_Quantity__c = quantity);
                syncDefective(recordId);
                return impactedId;
            }
            if (String.isBlank(lot)) { throw new AuraHandledException('Enter the lot number.'); }
            String name = lot.trim().left(80);
            for (compliancequest__SQX_NC_Impacted_Product__c ip : [SELECT compliancequest__Lot_Number__c FROM compliancequest__SQX_NC_Impacted_Product__c
                    WHERE compliancequest__SQX_Nonconformance__c = :recordId WITH USER_MODE]) {
                if (CqNcLots.same(ip.compliancequest__Lot_Number__c, name)) { throw new AuraHandledException('Lot ' + name + ' is already on this NC.'); }
            }
            compliancequest__SQX_NC_Impacted_Product__c ip = new compliancequest__SQX_NC_Impacted_Product__c(compliancequest__SQX_Nonconformance__c = recordId,
                compliancequest__SQX_Impacted_Part__c = nc.compliancequest__SQX_Part__c, compliancequest__Lot_Number__c = name,
                compliancequest__Lot_Quantity__c = quantity);
            insert as user ip;
            syncDefective(recordId);
            return ip.Id;
        } catch (DmlException e) {
            throw new AuraHandledException('CQ did not accept the lot: ' + e.getDmlMessage(0));
        } catch (SecurityException e) {
            throw new AuraHandledException('CQ did not accept the lot: ' + CqSave.DENIED);
        }
    }

    /** Removes a lot added by mistake. Not the NC's own lot, and not a lot with a disposition. */
    @AuraEnabled
    public static void removeLot(Id recordId, Id impactedId) {
        compliancequest__SQX_Nonconformance__c nc = nc(recordId);
        if (CqNcLots.LOCKED.contains(nc.compliancequest__Record_Stage__c)) { throw new AuraHandledException('Lots can\'t change once the NC is in Implement.'); }
        compliancequest__SQX_NC_Impacted_Product__c ip = [SELECT Id, compliancequest__SQX_Nonconformance__c, compliancequest__Lot_Number__c,
                compliancequest__Total_Quantity_Disposed__c FROM compliancequest__SQX_NC_Impacted_Product__c WHERE Id = :impactedId WITH USER_MODE];
        if (ip.compliancequest__SQX_Nonconformance__c != recordId) { throw new AuraHandledException('That lot is not on this NC.'); }
        if (CqNcLots.same(ip.compliancequest__Lot_Number__c, nc.compliancequest__Lot_Number__c)) { throw new AuraHandledException('The reported lot stays on the NC.'); }
        if (ip.compliancequest__Total_Quantity_Disposed__c != null && ip.compliancequest__Total_Quantity_Disposed__c > 0) {
            throw new AuraHandledException('Lot ' + ip.compliancequest__Lot_Number__c + ' has a disposition, so it stays.');
        }
        // its serial numbers go with it (board 15): our own records
        List<NC_Unit__c> units = [SELECT Id FROM NC_Unit__c WHERE Impacted_Lot__c = :impactedId WITH SYSTEM_MODE];
        try {
            delete as user ip;
            if (!units.isEmpty()) { delete as system units; }
            syncDefective(recordId);
        } catch (DmlException e) {
            throw new AuraHandledException('CQ did not remove the lot: ' + e.getDmlMessage(0));
        } catch (SecurityException e) {
            throw new AuraHandledException('CQ did not remove the lot: ' + CqSave.DENIED);
        }
    }

    /**
     * The NC's Defective Quantity is the total across its lots (Lou, 29 Nov: Impact and the rest of triage, such as CQ.AI's
     * disposition suggestion, must agree). Kept in step whenever a lot or its units change; best effort, so a lot is never
     * refused because the NC could not be updated. No lots left: the reported number stays.
     */
    static void syncDefective(Id recordId) {
        List<AggregateResult> rs = [SELECT SUM(compliancequest__Lot_Quantity__c) q FROM compliancequest__SQX_NC_Impacted_Product__c
            WHERE compliancequest__SQX_Nonconformance__c = :recordId WITH SYSTEM_MODE];
        Decimal q = rs.isEmpty() ? null : (Decimal) rs[0].get('q');
        if (q == null || q <= 0) { return; }
        Database.update(new compliancequest__SQX_Nonconformance__c(Id = recordId, compliancequest__Defective_Quantity__c = q), false, AccessLevel.USER_MODE);
    }

    /** Adds a containment for one lot (impactedId) or for every lot (null), straight away. Returns its number. */
    @AuraEnabled
    public static String addContainment(Id recordId, Id impactedId, String title, String description, String dueDate, Id assigneeId) {
        if (recordId == null || String.isBlank(title)) { throw new AuraHandledException('Give the containment a title.'); }
        if (String.isBlank(dueDate)) { throw new AuraHandledException('Set a due date.'); }
        if (impactedId != null) {
            List<compliancequest__SQX_NC_Impacted_Product__c> ip = [SELECT Id FROM compliancequest__SQX_NC_Impacted_Product__c
                WHERE Id = :impactedId AND compliancequest__SQX_Nonconformance__c = :recordId WITH USER_MODE];
            if (ip.isEmpty()) { throw new AuraHandledException('That lot is not on this NC.'); }
        }
        compliancequest__SQX_Containment__c c = new compliancequest__SQX_Containment__c(
            compliancequest__SQX_Nonconformance__c = recordId, Impacted_Lot__c = impactedId,
            compliancequest__Title__c = title.trim().left(255),
            compliancequest__Description__c = String.isBlank(description) ? null : description.trim(),
            compliancequest__Due_Date__c = Date.valueOf(dueDate),
            compliancequest__SQX_User__c = assigneeId == null ? UserInfo.getUserId() : assigneeId);
        try {
            insert as user c;
        } catch (DmlException e) {
            throw new AuraHandledException('CQ did not accept the containment: ' + e.getDmlMessage(0));
        } catch (SecurityException e) {
            throw new AuraHandledException('CQ did not accept the containment: ' + CqSave.DENIED);
        }
        return [SELECT Name FROM compliancequest__SQX_Containment__c WHERE Id = :c.Id WITH USER_MODE].Name;
    }

    // ------------------------------------------------------------ suggested lots

    /** Other lots of the part worth checking, strongest reason first; lots already on the NC are left out. */
    public static List<Suggestion> suggest(Impact x, Set<String> problem) {
        Set<String> mine = new Set<String>();
        for (Lot l : x.lots) { if (l.lot != null) { mine.add(l.lot.trim().toUpperCase()); } }
        if (mine.isEmpty()) { return new List<Suggestion>(); }
        Id partId = x.partId;
        // the shared read: lot fields the user may not see come back blank instead of failing the step
        List<compliancequest__SQX_Lot_Info__c> partLots = !Schema.sObjectType.compliancequest__SQX_Lot_Info__c.isAccessible()
            ? new List<compliancequest__SQX_Lot_Info__c>()
            : (List<compliancequest__SQX_Lot_Info__c>) CqRead.rows(Database.query('SELECT Name, compliancequest__Manufacturing_Date__c, Sterilization_Lot__c,'
                + ' Supplier_Lot__c, Release_Status__c FROM compliancequest__SQX_Lot_Info__c WHERE Part__c = :partId'
                + ' ORDER BY compliancequest__Manufacturing_Date__c DESC NULLS LAST LIMIT 500', AccessLevel.SYSTEM_MODE), List<compliancequest__SQX_Lot_Info__c>.class);
        List<compliancequest__SQX_Lot_Info__c> ours = new List<compliancequest__SQX_Lot_Info__c>();
        for (compliancequest__SQX_Lot_Info__c li : partLots) { if (mine.contains(li.Name.trim().toUpperCase())) { ours.add(li); } }

        Map<String, Suggestion> best = new Map<String, Suggestion>();
        Map<String, compliancequest__SQX_Lot_Info__c> info = new Map<String, compliancequest__SQX_Lot_Info__c>();
        for (compliancequest__SQX_Lot_Info__c li : partLots) {
            String k = li.Name.trim().toUpperCase();
            if (mine.contains(k)) { continue; }
            info.put(k, li);
            for (compliancequest__SQX_Lot_Info__c o : ours) {
                if (String.isNotBlank(li.Supplier_Lot__c) && li.Supplier_Lot__c == o.Supplier_Lot__c) {
                    keep(best, li, 1, 'Same supplier lot ' + li.Supplier_Lot__c + ' as ' + o.Name);
                }
                if (String.isNotBlank(li.Sterilization_Lot__c) && li.Sterilization_Lot__c == o.Sterilization_Lot__c) {
                    keep(best, li, 2, 'Same sterilization load ' + li.Sterilization_Lot__c + ' as ' + o.Name);
                }
                if (li.compliancequest__Manufacturing_Date__c != null && o.compliancequest__Manufacturing_Date__c != null) {
                    Integer d = o.compliancequest__Manufacturing_Date__c.daysBetween(li.compliancequest__Manufacturing_Date__c);
                    if (Math.abs(d) <= NEAR_DAYS && d != 0) {
                        keep(best, li, 4, 'Made ' + Math.abs(d) + (Math.abs(d) == 1 ? ' day ' : ' days ') + (d < 0 ? 'before ' : 'after ') + o.Name);
                    }
                }
            }
        }
        // a complaint on another lot of the part that reports the same problem (shares a telling word with this NC)
        for (compliancequest__SQX_Complaint__c cp : ((List<compliancequest__SQX_Complaint__c>) CqRead.rows([SELECT Name, compliancequest__Lot_Number__c, compliancequest__Complaint_Title__c
                FROM compliancequest__SQX_Complaint__c WHERE compliancequest__SQX_Part__c = :partId AND compliancequest__Lot_Number__c != null
                WITH SYSTEM_MODE ORDER BY CreatedDate DESC LIMIT 500], List<compliancequest__SQX_Complaint__c>.class))) {
            String k = cp.compliancequest__Lot_Number__c.trim().toUpperCase();
            if (mine.contains(k) || (best.containsKey(k) && best.get(k).rank <= 3)) { continue; }
            Set<String> w = words(cp.compliancequest__Complaint_Title__c, null);
            w.retainAll(problem);
            if (w.isEmpty()) { continue; }
            Suggestion s = new Suggestion(); s.lot = cp.compliancequest__Lot_Number__c.trim(); s.rank = 3;
            s.why = 'Complaint ' + cp.Name + ' on this lot: ' + cp.compliancequest__Complaint_Title__c;
            s.status = info.containsKey(k) ? info.get(k).Release_Status__c : null;
            best.put(k, s);
        }
        List<Suggestion> out = best.values();
        List<SugSort> s = new List<SugSort>();
        for (Suggestion x2 : out) { s.add(new SugSort(x2)); }
        s.sort();
        List<Suggestion> top = new List<Suggestion>();
        for (SugSort x3 : s) { if (top.size() < MAX_SUGGESTIONS) { top.add(x3.s); } }
        return top;
    }
    static final Set<String> COMMON = new Set<String>{ 'after', 'befor', 'durin', 'found', 'recei', 'prepa', 'about', 'there', 'which',
        'their', 'units', 'would', 'could', 'while', 'other', 'being', 'where', 'shoul', 'final', 'funct' };
    /** The telling words of a problem: words of five letters or more, cut to their first five (deflate, deflated, deflation),
     *  leaving out common words and the part's own name (every complaint on a balloon catheter says balloon). */
    public static Set<String> words(String text, compliancequest__SQX_Part__c part) {
        Set<String> skip = new Set<String>(COMMON);
        if (part != null) { skip.addAll(raw((part.Name == null ? '' : part.Name) + ' ' + (part.compliancequest__Part_Number__c == null ? '' : part.compliancequest__Part_Number__c))); }
        Set<String> out = raw(text);
        out.removeAll(skip);
        return out;
    }
    static Set<String> raw(String text) {
        Set<String> out = new Set<String>();
        if (String.isBlank(text)) { return out; }
        for (String w : text.toLowerCase().split('[^a-z]+')) { if (w.length() >= 5) { out.add(w.left(5)); } }
        return out;
    }
    static void keep(Map<String, Suggestion> best, compliancequest__SQX_Lot_Info__c li, Integer rank, String why) {
        String k = li.Name.trim().toUpperCase();
        if (best.containsKey(k) && best.get(k).rank <= rank) { return; }
        Suggestion s = new Suggestion(); s.lot = li.Name; s.rank = rank; s.why = why; s.status = li.Release_Status__c;
        best.put(k, s);
    }
    class SugSort implements Comparable {
        Suggestion s;
        SugSort(Suggestion s) { this.s = s; }
        public Integer compareTo(Object o) {
            Suggestion b = ((SugSort) o).s;
            if (s.rank != b.rank) { return s.rank - b.rank; }
            return s.lot.compareTo(b.lot);
        }
    }

    // ------------------------------------------------------------ helpers

    static compliancequest__SQX_Nonconformance__c nc(Id recordId) {
        List<compliancequest__SQX_Nonconformance__c> rows = ((List<compliancequest__SQX_Nonconformance__c>) CqRead.rows([SELECT Id, compliancequest__Lot_Number__c, compliancequest__SQX_Part__c,
                compliancequest__NC_Title__c, compliancequest__Description__c,
                compliancequest__SQX_Part__r.Name, compliancequest__SQX_Part__r.compliancequest__Part_Number__c,
                compliancequest__Defective_Quantity__c, compliancequest__Record_Stage__c
            FROM compliancequest__SQX_Nonconformance__c WHERE Id = :recordId WITH SYSTEM_MODE], List<compliancequest__SQX_Nonconformance__c>.class));
        if (rows.isEmpty()) { throw new AuraHandledException('This page works on a nonconformance.'); }
        return rows[0];
    }
    static String partLabel(compliancequest__SQX_Part__c p) {
        return String.isNotBlank(p.compliancequest__Part_Number__c) ? p.compliancequest__Part_Number__c : p.Name;
    }
}
