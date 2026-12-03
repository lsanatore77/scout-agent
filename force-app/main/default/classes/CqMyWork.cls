/**
 * CqMyWork: the person's own NC work beyond the NCs they own (mockup "NC Assignments Mockups", boards 5 and 6, 29 Nov).
 *
 * assigned(): the open dispositions, corrections, containments and investigations named to the person, soonest due first.
 * Test Dallas (28 Nov) had a disposition waiting on NC-000199 but Quality Home said "0 open": it counted owned NCs only.
 * Work on an NC the person owns is left out, since My Records already lists that NC (Lou, 29 Nov: all kinds, not only
 * investigations), and so are containments on an NC still in Draft or Triage, which are finished from Implement on.
 *
 * reported(): the NCs the person reported, open first, then closed, newest first in each. What the Quality Home
 * Reported arrow opens (it opened Salesforce's standard Nonconformance list).
 *
 * toClose(): the NCs an owner sent to the person to close (CqCloseFlow), oldest ask first.
 * work(): all three at once, for the Inbox.
 *
 * Reads go through the shared read: sharing applies, and a field the person can't see comes back blank.
 */
public with sharing class CqMyWork {
    public static final Set<String> ITEM_DONE = new Set<String>{ 'Complete', 'Completed', 'Closed', 'Void' };
    public static final Integer MAX_ROWS = 200;
    static final Set<String> EARLY = new Set<String>{ 'Draft', 'Triage' };   // NC stages where a containment is not worked yet

    public class Item {
        @AuraEnabled public Id id; @AuraEnabled public String name; @AuraEnabled public String kind;   // Disposition, Correction, Containment, Investigation
        @AuraEnabled public String title;
        @AuraEnabled public Id ncId; @AuraEnabled public String ncName; @AuraEnabled public String ncTitle;
        @AuraEnabled public Date due; @AuraEnabled public Integer dueDays;   // negative = overdue
        @AuraEnabled public String status;
        @AuraEnabled public String part; @AuraEnabled public String ncOwner;   // the Inbox's Assigned to You table (board 9)
        @AuraEnabled public Boolean complaint = false;   // an investigation on a complaint: ncId, ncName, ncTitle and ncOwner are the complaint's (Lou, 3 Dec)
    }
    public class Counts {
        @AuraEnabled public Integer dispositions = 0; @AuraEnabled public Integer corrections = 0;
        @AuraEnabled public Integer containments = 0; @AuraEnabled public Integer investigations = 0;
        @AuraEnabled public Integer overdue = 0; @AuraEnabled public Integer total = 0;
    }
    public class Reported {
        @AuraEnabled public Id id; @AuraEnabled public String name; @AuraEnabled public String title; @AuraEnabled public String part;
        @AuraEnabled public Date reported; @AuraEnabled public String stageLabel; @AuraEnabled public String owner;
        @AuraEnabled public Boolean open = true;
    }

    public class ToClose {
        @AuraEnabled public Id id; @AuraEnabled public String name; @AuraEnabled public String title; @AuraEnabled public String part;
        @AuraEnabled public String owner; @AuraEnabled public Datetime askedOn; @AuraEnabled public String note;
    }
    public class Work {
        @AuraEnabled public List<Item> assigned = new List<Item>();
        @AuraEnabled public List<ToClose> toClose = new List<ToClose>();
        @AuraEnabled public List<Reported> reported = new List<Reported>();
    }

    /** The Inbox's three personal views in one call. */
    @AuraEnabled
    public static Work work() {
        Work w = new Work();
        w.assigned = assigned(); w.toClose = toClose(); w.reported = reported();
        return w;
    }

    /** The NCs waiting for the running user to close them (the owner named them closer), oldest ask first. */
    @AuraEnabled
    public static List<ToClose> toClose() {
        Id me = UserInfo.getUserId();
        List<ToClose> out = new List<ToClose>();
        for (compliancequest__SQX_Nonconformance__c n : (List<compliancequest__SQX_Nonconformance__c>) CqRead.rows([
                SELECT Id, Name, compliancequest__NC_Title__c, Owner.Name, Closer_Asked_On__c, Closer_Note__c,
                       compliancequest__SQX_Part__r.Name, compliancequest__SQX_Part__r.compliancequest__Part_Number__c
                FROM compliancequest__SQX_Nonconformance__c WHERE Closer__c = :me AND compliancequest__Status__c = 'Complete'
                WITH SYSTEM_MODE ORDER BY Closer_Asked_On__c ASC NULLS LAST LIMIT 200], List<compliancequest__SQX_Nonconformance__c>.class)) {
            ToClose t = new ToClose();
            t.id = n.Id; t.name = n.Name; t.title = n.compliancequest__NC_Title__c; t.owner = n.Owner?.Name;
            String pn = n.compliancequest__SQX_Part__r?.compliancequest__Part_Number__c;
            t.part = String.isNotBlank(pn) ? pn : n.compliancequest__SQX_Part__r?.Name;
            t.askedOn = n.Closer_Asked_On__c; t.note = n.Closer_Note__c;
            out.add(t);
        }
        return out;
    }

    /** The open work named to the running user, soonest due first (no due date last). */
    @AuraEnabled
    public static List<Item> assigned() {
        Id me = UserInfo.getUserId();
        List<Item> out = new List<Item>();
        for (compliancequest__SQX_Disposition__c d : (List<compliancequest__SQX_Disposition__c>) CqRead.rows([
                SELECT Id, Name, compliancequest__Lot_Number__c, compliancequest__Status__c, compliancequest__Due_Date__c,
                       compliancequest__SQX_Nonconformance__c, compliancequest__SQX_Nonconformance__r.Name, compliancequest__SQX_Nonconformance__r.compliancequest__NC_Title__c,
                       compliancequest__SQX_Nonconformance__r.OwnerId, compliancequest__SQX_Nonconformance__r.Owner.Name,
                       compliancequest__SQX_Nonconformance__r.compliancequest__SQX_Part__r.Name, compliancequest__SQX_Nonconformance__r.compliancequest__SQX_Part__r.compliancequest__Part_Number__c,
                       compliancequest__SQX_Nonconformance__r.compliancequest__Record_Stage__c
                FROM compliancequest__SQX_Disposition__c WHERE compliancequest__SQX_User__c = :me AND compliancequest__Status__c NOT IN :ITEM_DONE
                WITH SYSTEM_MODE ORDER BY compliancequest__Due_Date__c NULLS LAST LIMIT 200], List<compliancequest__SQX_Disposition__c>.class)) {
            if (mine(d.compliancequest__SQX_Nonconformance__r, me)) { continue; }
            out.add(item(d.Id, d.Name, 'Disposition', d.compliancequest__Lot_Number__c == null ? null : 'Lot ' + d.compliancequest__Lot_Number__c,
                d.compliancequest__SQX_Nonconformance__c, d.compliancequest__SQX_Nonconformance__r, d.compliancequest__Due_Date__c, d.compliancequest__Status__c));
        }
        for (compliancequest__SQX_Action__c a : (List<compliancequest__SQX_Action__c>) CqRead.rows([
                SELECT Id, Name, compliancequest__Title__c, compliancequest__Status__c, compliancequest__Due_Date__c,
                       compliancequest__SQX_Nonconformance__c, compliancequest__SQX_Nonconformance__r.Name, compliancequest__SQX_Nonconformance__r.compliancequest__NC_Title__c,
                       compliancequest__SQX_Nonconformance__r.OwnerId, compliancequest__SQX_Nonconformance__r.Owner.Name,
                       compliancequest__SQX_Nonconformance__r.compliancequest__SQX_Part__r.Name, compliancequest__SQX_Nonconformance__r.compliancequest__SQX_Part__r.compliancequest__Part_Number__c,
                       compliancequest__SQX_Nonconformance__r.compliancequest__Record_Stage__c
                FROM compliancequest__SQX_Action__c WHERE compliancequest__SQX_User__c = :me AND compliancequest__SQX_Nonconformance__c != null
                AND compliancequest__Status__c NOT IN :ITEM_DONE AND compliancequest__Status__c != null
                WITH SYSTEM_MODE ORDER BY compliancequest__Due_Date__c NULLS LAST LIMIT 200], List<compliancequest__SQX_Action__c>.class)) {
            if (mine(a.compliancequest__SQX_Nonconformance__r, me)) { continue; }
            out.add(item(a.Id, a.Name, 'Correction', a.compliancequest__Title__c,
                a.compliancequest__SQX_Nonconformance__c, a.compliancequest__SQX_Nonconformance__r, a.compliancequest__Due_Date__c, a.compliancequest__Status__c));
        }
        for (compliancequest__SQX_Containment__c k : (List<compliancequest__SQX_Containment__c>) CqRead.rows([
                SELECT Id, Name, compliancequest__Title__c, compliancequest__Status__c, compliancequest__Due_Date__c,
                       compliancequest__SQX_Nonconformance__c, compliancequest__SQX_Nonconformance__r.Name, compliancequest__SQX_Nonconformance__r.compliancequest__NC_Title__c,
                       compliancequest__SQX_Nonconformance__r.OwnerId, compliancequest__SQX_Nonconformance__r.Owner.Name,
                       compliancequest__SQX_Nonconformance__r.compliancequest__SQX_Part__r.Name, compliancequest__SQX_Nonconformance__r.compliancequest__SQX_Part__r.compliancequest__Part_Number__c,
                       compliancequest__SQX_Nonconformance__r.compliancequest__Record_Stage__c
                FROM compliancequest__SQX_Containment__c WHERE compliancequest__SQX_User__c = :me AND compliancequest__SQX_Nonconformance__c != null
                AND compliancequest__Status__c NOT IN :ITEM_DONE
                WITH SYSTEM_MODE ORDER BY compliancequest__Due_Date__c NULLS LAST LIMIT 200], List<compliancequest__SQX_Containment__c>.class)) {
            if (mine(k.compliancequest__SQX_Nonconformance__r, me) || EARLY.contains(k.compliancequest__SQX_Nonconformance__r?.compliancequest__Record_Stage__c)) { continue; }
            out.add(item(k.Id, k.Name, 'Containment', k.compliancequest__Title__c,
                k.compliancequest__SQX_Nonconformance__c, k.compliancequest__SQX_Nonconformance__r, k.compliancequest__Due_Date__c, k.compliancequest__Status__c));
        }
        for (compliancequest__SQX_Investigation__c i : (List<compliancequest__SQX_Investigation__c>) CqRead.rows([
                SELECT Id, Name, compliancequest__Status__c, compliancequest__SQX_Nonconformance__c,
                       compliancequest__SQX_Nonconformance__r.Name, compliancequest__SQX_Nonconformance__r.compliancequest__NC_Title__c,
                       compliancequest__SQX_Nonconformance__r.OwnerId, compliancequest__SQX_Nonconformance__r.Owner.Name,
                       compliancequest__SQX_Nonconformance__r.compliancequest__SQX_Part__r.Name, compliancequest__SQX_Nonconformance__r.compliancequest__SQX_Part__r.compliancequest__Part_Number__c,
                       compliancequest__SQX_Nonconformance__r.compliancequest__Due_Date_Investigation__c,
                       compliancequest__SQX_Nonconformance__r.compliancequest__Record_Stage__c
                FROM compliancequest__SQX_Investigation__c WHERE OwnerId = :me AND compliancequest__SQX_Nonconformance__c != null
                AND compliancequest__Status__c NOT IN :ITEM_DONE
                WITH SYSTEM_MODE ORDER BY CreatedDate LIMIT 200], List<compliancequest__SQX_Investigation__c>.class)) {
            if (mine(i.compliancequest__SQX_Nonconformance__r, me)) { continue; }
            out.add(item(i.Id, i.Name, 'Investigation', null, i.compliancequest__SQX_Nonconformance__c, i.compliancequest__SQX_Nonconformance__r,
                i.compliancequest__SQX_Nonconformance__r?.compliancequest__Due_Date_Investigation__c, i.compliancequest__Status__c));
        }
        // investigations on complaints named to the person (not the ones on a complaint they own: My Records lists those)
        for (compliancequest__SQX_Investigation__c i : (List<compliancequest__SQX_Investigation__c>) CqRead.rows([
                SELECT Id, Name, compliancequest__Status__c, compliancequest__SQX_Complaint__c, compliancequest__SQX_Complaint__r.Name,
                       compliancequest__SQX_Complaint__r.compliancequest__Complaint_Title__c, compliancequest__SQX_Complaint__r.OwnerId,
                       compliancequest__SQX_Complaint__r.Owner.Name,
                       compliancequest__SQX_Complaint__r.compliancequest__SQX_Part__r.Name,
                       compliancequest__SQX_Complaint__r.compliancequest__SQX_Part__r.compliancequest__Part_Number__c
                FROM compliancequest__SQX_Investigation__c WHERE OwnerId = :me AND compliancequest__SQX_Complaint__c != null
                AND compliancequest__Status__c NOT IN :ITEM_DONE
                WITH SYSTEM_MODE ORDER BY CreatedDate LIMIT 200], List<compliancequest__SQX_Investigation__c>.class)) {
            compliancequest__SQX_Complaint__c c = i.compliancequest__SQX_Complaint__r;
            if (c != null && c.OwnerId == me) { continue; }
            Item it = new Item();
            it.id = i.Id; it.name = i.Name; it.kind = 'Investigation'; it.complaint = true; it.ncId = i.compliancequest__SQX_Complaint__c;
            it.ncName = c?.Name; it.ncTitle = c?.compliancequest__Complaint_Title__c; it.ncOwner = c?.Owner?.Name; it.status = i.compliancequest__Status__c;
            String pn = c?.compliancequest__SQX_Part__r?.compliancequest__Part_Number__c;
            it.part = String.isNotBlank(pn) ? pn : c?.compliancequest__SQX_Part__r?.Name;
            out.add(it);
        }
        List<ItemSort> s = new List<ItemSort>();
        for (Item x : out) { s.add(new ItemSort(x)); }
        s.sort();
        out.clear();
        for (ItemSort x : s) { if (out.size() < MAX_ROWS) { out.add(x.i); } }
        return out;
    }

    /**
     * Whether the running user has an open disposition on this NC (Draft, Open or In Approval, named to them). The NC page in
     * Disposition / Investigate opens on Disposition then, since dispositions come first (Lou, 29 Nov).
     */
    @AuraEnabled
    public static Boolean hasOpenDisposition(Id ncId) {
        if (ncId == null) { return false; }
        Id me = UserInfo.getUserId();
        Set<String> open = new Set<String>{ 'Draft', 'Open', 'In Approval' };
        return [SELECT COUNT() FROM compliancequest__SQX_Disposition__c WHERE compliancequest__SQX_Nonconformance__c = :ncId
                AND compliancequest__SQX_User__c = :me AND compliancequest__Status__c IN :open WITH SYSTEM_MODE] > 0;
    }

    /** What the Quality Home line says: how many of each, and how many are overdue. */
    public static Counts count(List<Item> items) {
        Counts c = new Counts();
        for (Item i : items) {
            if (i.kind == 'Disposition') { c.dispositions++; }
            else if (i.kind == 'Correction') { c.corrections++; }
            else if (i.kind == 'Containment') { c.containments++; }
            else if (i.kind == 'Investigation') { c.investigations++; }
            if (i.dueDays != null && i.dueDays < 0) { c.overdue++; }
            c.total++;
        }
        return c;
    }

    /** The NCs the running user reported: open first, then closed, newest first in each. */
    @AuraEnabled
    public static List<Reported> reported() {
        Id me = UserInfo.getUserId();
        List<Reported> open = new List<Reported>(), closed = new List<Reported>();
        for (compliancequest__SQX_Nonconformance__c n : (List<compliancequest__SQX_Nonconformance__c>) CqRead.rows([
                SELECT Id, Name, compliancequest__NC_Title__c, compliancequest__Record_Stage__c, compliancequest__Status__c, CreatedDate,
                       compliancequest__SQX_Part__r.Name, compliancequest__SQX_Part__r.compliancequest__Part_Number__c, Owner.Name
                FROM compliancequest__SQX_Nonconformance__c WHERE CreatedById = :me
                WITH SYSTEM_MODE ORDER BY CreatedDate DESC LIMIT 200], List<compliancequest__SQX_Nonconformance__c>.class)) {
            Reported r = new Reported();
            r.id = n.Id; r.name = n.Name; r.title = n.compliancequest__NC_Title__c;
            String pn = n.compliancequest__SQX_Part__r?.compliancequest__Part_Number__c;
            r.part = String.isNotBlank(pn) ? pn : n.compliancequest__SQX_Part__r?.Name;
            r.reported = n.CreatedDate?.date();
            r.stageLabel = CqTriageInbox.stageLabel(n.compliancequest__Record_Stage__c);
            r.owner = n.Owner?.Name;
            r.open = !CqTriageInbox.DONE.contains(n.compliancequest__Status__c) && n.compliancequest__Record_Stage__c != 'Closed';
            if (r.open) { open.add(r); } else { closed.add(r); }
        }
        open.addAll(closed);
        return open;
    }

    // ------------------------------------------------------------ helpers

    /** The person owns the NC: My Records lists it already. */
    static Boolean mine(compliancequest__SQX_Nonconformance__c nc, Id me) { return nc != null && nc.OwnerId == me; }

    static Item item(Id id, String name, String kind, String title, Id ncId, compliancequest__SQX_Nonconformance__c nc, Date due, String status) {
        Item i = new Item();
        i.id = id; i.name = name; i.kind = kind; i.title = title; i.ncId = ncId;
        i.ncName = nc?.Name; i.ncTitle = nc?.compliancequest__NC_Title__c;
        i.due = due; i.dueDays = due == null ? null : CqTriageInbox.today().daysBetween(due);
        i.status = status;
        String pn = nc?.compliancequest__SQX_Part__r?.compliancequest__Part_Number__c;
        i.part = String.isNotBlank(pn) ? pn : nc?.compliancequest__SQX_Part__r?.Name;
        i.ncOwner = nc?.Owner?.Name;
        return i;
    }
    class ItemSort implements Comparable {
        Item i;
        ItemSort(Item i) { this.i = i; }
        public Integer compareTo(Object o) {
            Item b = ((ItemSort) o).i;
            Integer da = i.dueDays == null ? 100000 : i.dueDays, db = b.dueDays == null ? 100000 : b.dueDays;
            if (da != db) { return da - db; }
            return (i.name == null ? '' : i.name).compareTo(b.name == null ? '' : b.name);
        }
    }
}
