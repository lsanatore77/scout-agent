/**
 * CqQmHome: the Quality Management home (decided with Lou 25 Nov 2026; mockup "Triage Inbox Mockup", board Home).
 *
 * The Nonconformance card has one line for each role the person has: Triage (a triage queue member who can own NCs:
 * how many wait, how many are theirs) and My NCs (the NCs they own past triage: how many, how many overdue). Someone
 * with neither sees the NCs they reported. Each line opens its view of the Triage Inbox.
 *
 * Needs You lists records, not workflow tasks: the person's NCs that are overdue, then due soon, then (for a triager)
 * the NCs that have waited longest for triage. Waiting for Your Approval comes from CqApprovals.
 *
 * Card 5A (Lou, 29 Nov; mockup "NC Assignments Mockups"): the card shows one number, what is waiting on the person
 * (owned NCs, work assigned to them, NCs to close, and the triage queue for a triager), with overdue and what they
 * reported still open under it. Open Inbox goes to the first view with something in it (defaultView). Needs You also
 * lists NCs ready for them to close, and assigned work that is overdue or due soon (CqMyWork).
 * Board 7 (Lou, 29 Nov): the owner's own NCs in Verification too, Sent back by the closer (with the reason) and Ready to
 * close when the owner can close it; both first, with the closer's asks.
 */
public with sharing class CqQmHome {
    public static final Integer NEEDS_MAX = 8;
    public static final Integer LONG_WAIT_DAYS = 3;

    public class Stat {
        @AuraEnabled public Integer n; @AuraEnabled public String label; @AuraEnabled public Boolean warn = false;
        Stat(Integer n, String label, Boolean warn) { this.n = n; this.label = label; this.warn = warn == true; }
    }
    public class Line {
        @AuraEnabled public String key; @AuraEnabled public String role; @AuraEnabled public String view;
        @AuraEnabled public List<Stat> stats = new List<Stat>();
    }
    public class Need {
        @AuraEnabled public Id id; @AuraEnabled public String name; @AuraEnabled public String title;
        @AuraEnabled public String why; @AuraEnabled public Boolean warn = false;
        @AuraEnabled public String detail;   // a line under the title: the closer's reason, when sent back
        Integer rank; Integer weight;
    }
    public class Home {
        @AuraEnabled public List<Line> nc = new List<Line>();
        @AuraEnabled public List<Need> needs = new List<Need>();
        @AuraEnabled public String roleLine;
        @AuraEnabled public Boolean triager = false;
        @AuraEnabled public Integer waitingOnYou = 0;    // card 5A: the one number
        @AuraEnabled public Integer overdue = 0;
        @AuraEnabled public Integer reportedOpen = 0;
        @AuraEnabled public String defaultView;          // the Inbox view Open Inbox goes to
        // the Complaints card (Lou, 3 Dec): complaints you own plus investigations on complaints named to you
        @AuraEnabled public Integer complaintsWaiting = 0;
        @AuraEnabled public Integer complaintsUndecided = 0;
        @AuraEnabled public String complaintsView;       // the Inbox view the Complaints card opens
        // the Field Action card (Lou, 3 Dec): reviews named to the person that are not decided yet
        @AuraEnabled public Integer faWaiting = 0;
        @AuraEnabled public Integer faOverdue = 0;
    }

    @AuraEnabled
    public static Home load() {
        Home h = new Home();
        Map<Id, String> qs = CqTriageInbox.myQueues();
        Boolean canOwn = CqTriageInbox.canOwn(UserInfo.getUserId());
        h.triager = !qs.isEmpty() && canOwn;
        List<CqTriageInbox.Row> waiting = h.triager ? CqTriageInbox.waitingRows(qs) : new List<CqTriageInbox.Row>();
        List<CqTriageInbox.Row> mine = new List<CqTriageInbox.Row>();
        Integer complaintsOwned = 0;
        for (CqTriageInbox.Row r : CqTriageInbox.mineRows()) {
            if (r.complaint) {
                complaintsOwned++;
                if (r.status == 'Needs a decision') { h.complaintsUndecided++; }
            } else { mine.add(r); }
        }

        Integer mineTriage = 0, minePast = 0, overdue = 0;
        for (CqTriageInbox.Row r : mine) {
            if (r.stage == 'Triage') { mineTriage++; } else { minePast++; }
            if (r.dueDays != null && r.dueDays < 0) { overdue++; }
        }
        if (h.triager) {
            Line l = new Line(); l.key = 'triage'; l.role = 'Triage'; l.view = 'waiting';
            l.stats.add(new Stat(waiting.size(), 'waiting', false));
            l.stats.add(new Stat(mineTriage, 'yours', false));
            h.nc.add(l);
        }
        if (minePast > 0 || (!h.triager && mineTriage > 0)) {
            Line l = new Line(); l.key = 'mine'; l.role = 'My NCs'; l.view = 'mine';
            l.stats.add(new Stat(h.triager ? minePast : mine.size(), h.triager ? 'past triage' : 'open', false));
            if (overdue > 0) { l.stats.add(new Stat(overdue, 'overdue', true)); }
            h.nc.add(l);
        }
        Id me = UserInfo.getUserId();
        Integer reportedOpen = [SELECT COUNT() FROM compliancequest__SQX_Nonconformance__c
                                WHERE CreatedById = :me AND compliancequest__Status__c NOT IN :CqTriageInbox.DONE];
        if (h.nc.isEmpty()) {
            Line l = new Line(); l.key = 'reported'; l.role = 'Reported by You'; l.view = 'reported';
            l.stats.add(new Stat(reportedOpen, 'open', false));
            h.nc.add(l);
        }
        // card 5A: what is waiting on the person, and where Open Inbox goes
        List<CqMyWork.Item> assigned = new List<CqMyWork.Item>();
        Integer complaintWork = 0;
        for (CqMyWork.Item i : CqMyWork.assigned()) { if (i.complaint) { complaintWork++; } else { assigned.add(i); } }
        if (Schema.sObjectType.Field_Action_Review__c.isAccessible()) {
            for (Field_Action_Review__c fr : [SELECT Overdue__c FROM Field_Action_Review__c
                                              WHERE Reviewer__c = :UserInfo.getUserId() AND Status__c IN ('New', 'In Review', 'Escalated', 'With Committee')]) {
                h.faWaiting++;
                if (fr.Overdue__c == true) { h.faOverdue++; }
            }
        }
        h.complaintsWaiting = complaintsOwned + complaintWork;
        h.complaintsView = complaintsOwned > 0 ? 'mine' : 'assigned';
        CqMyWork.Counts ac = CqMyWork.count(assigned);
        List<CqMyWork.ToClose> toClose = CqMyWork.toClose();
        Set<Id> mineIds = new Set<Id>();
        for (CqTriageInbox.Row r : mine) { mineIds.add(r.id); }
        Integer queue = h.triager ? waiting.size() : 0;
        h.waitingOnYou = queue + mineIds.size() + ac.total + toClose.size();
        h.overdue = overdue + ac.overdue;
        h.reportedOpen = reportedOpen;
        h.defaultView = queue > 0 ? 'waiting' : ac.total > 0 ? 'assigned' : !toClose.isEmpty() ? 'toclose' : !mineIds.isEmpty() ? 'mine' : 'reported';
        h.roleLine = h.triager
            ? 'You triage nonconformances in ' + String.join(sorted(qs.values()), ', ') + '.'
            : 'Report a problem any time from Report a Nonconformance.';

        // Needs You: overdue first (most overdue), then due soon (soonest), then the longest waits for triage
        List<Need> needs = new List<Need>();
        for (CqTriageInbox.Row r : mine) {
            if (r.closeState == 'sentBack') {
                Need n = need(r, r.status, true, -1, 0); n.detail = r.sentBackReason == null ? null : '"' + r.sentBackReason + '"';
                needs.add(n); continue;
            }
            if (r.closeState == 'ready') { needs.add(need(r, 'Ready to close', false, -1, 1)); continue; }
            if (r.dueDays == null) {
                if (r.stage == 'Triage' && r.old) { needs.add(need(r, r.status, true, 2, -r.waitDays)); }
                continue;
            }
            if (r.dueDays < 0) { needs.add(need(r, r.status, true, 0, r.dueDays)); }
            else if (r.dueDays <= CqTriageInbox.SOON_DAYS) { needs.add(need(r, r.status, r.dueDays == 0, 1, r.dueDays)); }
        }
        for (CqTriageInbox.Row r : waiting) {
            if (r.waitDays >= LONG_WAIT_DAYS) { needs.add(need(r, 'Waiting for triage ' + r.waiting, r.old, 2, -r.waitDays)); }
        }
        // NCs an owner asked them to close come first; then their assigned work that is overdue or due soon
        for (CqMyWork.ToClose t : toClose) {
            Need n = new Need(); n.id = t.id; n.name = t.name; n.title = t.title + (t.owner == null ? '' : ' · asked by ' + t.owner);
            n.why = 'Ready to close'; n.rank = -1; n.weight = 1;
            needs.add(n);
        }
        for (CqMyWork.Item i : assigned) {
            if (i.dueDays == null || i.dueDays > CqTriageInbox.SOON_DAYS) { continue; }
            Need n = new Need(); n.id = i.id; n.name = i.name;
            n.title = (i.title == null ? '' : i.title + ' · ') + i.ncName;
            n.why = i.kind + (i.dueDays < 0 ? ' overdue ' + (-i.dueDays) + (i.dueDays == -1 ? ' day' : ' days') : i.dueDays == 0 ? ' due today' : ' due in ' + i.dueDays + (i.dueDays == 1 ? ' day' : ' days'));
            n.warn = i.dueDays <= 0; n.rank = i.dueDays < 0 ? 0 : 1; n.weight = i.dueDays;
            needs.add(n);
        }
        List<NeedSort> s = new List<NeedSort>();
        for (Need n : needs) { s.add(new NeedSort(n)); }
        s.sort();
        for (NeedSort x : s) { if (h.needs.size() < NEEDS_MAX) { h.needs.add(x.n); } }
        return h;
    }

    private static Need need(CqTriageInbox.Row r, String why, Boolean warn, Integer rank, Integer weight) {
        Need n = new Need();
        n.id = r.id; n.name = r.name; n.title = r.title; n.why = why; n.warn = warn == true; n.rank = rank; n.weight = weight;
        return n;
    }
    private class NeedSort implements Comparable {
        Need n;
        NeedSort(Need n) { this.n = n; }
        public Integer compareTo(Object o) {
            Need b = ((NeedSort) o).n;
            if (n.rank != b.rank) { return n.rank - b.rank; }
            return n.weight - b.weight;
        }
    }
    private static List<String> sorted(List<String> l) { List<String> c = new List<String>(l); c.sort(); return c; }
}
