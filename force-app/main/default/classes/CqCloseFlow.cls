/**
 * CqCloseFlow: who closes an NC (NC Roles Standard, "Closing an NC: the named closer"; mockup "NC Assignments Mockups",
 * boards 3 and 4; agreed with Lou 29 Nov).
 *
 * In Verification the owner either closes it ("I'll Close It", when the owner is an approver) or sends it to an approver
 * who did not work on the NC ("Send to an Approver"). The approver list and who is left off come from CqCloser.
 * The named closer gets a notification, the NC on their Quality Home (To Close), and edit access so CQ's Close can save.
 * The closer signs, or sends it back to the owner with a reason. The owner can remind the closer, or change the closer.
 * An administrator who is neither may close it with a reason (small sites where nobody else can).
 *
 * The closer fields are written here, in system mode, after these checks; people only read them.
 */
public with sharing class CqCloseFlow {
    static final String NOTIFY_TYPE = 'CQ_Task_Custom_Notification';

    public class Candidate {
        @AuraEnabled public Id id; @AuraEnabled public String name; @AuraEnabled public String jobFunction;
        @AuraEnabled public String site; @AuraEnabled public Integer waiting = 0;   // NCs already waiting for them to close
    }
    public class State {
        @AuraEnabled public Id closerId; @AuraEnabled public String closerName;
        @AuraEnabled public Datetime askedOn; @AuraEnabled public String note; @AuraEnabled public String sentBack;
        @AuraEnabled public String ownerName;
        @AuraEnabled public Boolean iAmOwner = false; @AuraEnabled public Boolean iAmCloser = false; @AuraEnabled public Boolean admin = false;
        @AuraEnabled public Boolean ownerIsApprover = false;
        @AuraEnabled public Boolean canSign = false;       // the running user may sign the close now (as owner or named closer)
        @AuraEnabled public Boolean canAdminClose = false; // an administrator who is neither: may close with a reason
        @AuraEnabled public Boolean canSend = false;       // the owner (or an admin) may send it to a closer, change or take it back
        @AuraEnabled public String signBlocker;            // why the named closer may not sign any more (they worked on the NC since)
        @AuraEnabled public List<Candidate> candidates = new List<Candidate>();
        @AuraEnabled public List<String> leftOut = new List<String>();   // approvers who can't close it, each with why ("Lou Admin, the owner")
    }

    /** What the Close section shows and allows, for the running user. */
    @AuraEnabled
    public static State getState(Id ncId) {
        compliancequest__SQX_Nonconformance__c nc = nc(ncId);
        State s = new State();
        Id me = UserInfo.getUserId();
        s.closerId = nc.Closer__c; s.closerName = nc.Closer__r?.Name;
        s.askedOn = nc.Closer_Asked_On__c; s.note = nc.Closer_Note__c; s.sentBack = nc.Closer_Sent_Back__c;
        s.ownerName = nc.Owner?.Name;
        s.iAmOwner = nc.OwnerId == me; s.iAmCloser = nc.Closer__c != null && nc.Closer__c == me;
        s.admin = CqAccess.isAdmin();
        Set<Id> approvers = CqCloser.approverIds();
        s.ownerIsApprover = approvers.contains(nc.OwnerId);
        Boolean ready = nc.compliancequest__Status__c == 'Complete';
        if (ready) {
            if (nc.Closer__c == null) {
                s.canSign = s.iAmOwner && (s.ownerIsApprover || s.admin);   // an administrator who owns it passes, as everywhere
            } else if (s.iAmCloser) {
                s.signBlocker = CqCloser.check(nc.Id, me);
                s.canSign = s.signBlocker == null;
            }
            s.canSend = s.iAmOwner || s.admin;
            s.canAdminClose = s.admin && !s.canSign;
        }
        if (s.canSend) {
            CqCloser.Closers c = CqCloser.forNc(nc.Id);
            s.candidates = candidates(c, nc.OwnerId);
            for (CqCloser.Person p : c.can) { if (p.id == nc.OwnerId) { s.leftOut.add(p.name + ', the owner'); } }
            for (CqCloser.Person p : c.cannot) { s.leftOut.add(p.name + ': ' + p.reason.uncapitalize()); }
        }
        return s;
    }

    /** The approvers who may close this NC, besides the owner, with job function, site and how many NCs they already have to close. */
    public static List<Candidate> candidates(Id ncId, Id ownerId) { return candidates(CqCloser.forNc(ncId), ownerId); }
    static List<Candidate> candidates(CqCloser.Closers c, Id ownerId) {
        List<Candidate> out = new List<Candidate>();
        Set<Id> ids = new Set<Id>();
        for (CqCloser.Person p : c.can) { if (p.id != ownerId) { ids.add(p.id); } }
        if (ids.isEmpty()) { return out; }
        Map<Id, String> jobs = new Map<Id, String>(), sites = new Map<Id, String>();
        personnel(ids, jobs, sites);
        Map<Id, Integer> waiting = new Map<Id, Integer>();
        for (AggregateResult a : [SELECT Closer__c u, COUNT(Id) n FROM compliancequest__SQX_Nonconformance__c
                                  WHERE Closer__c IN :ids AND compliancequest__Status__c = 'Complete' WITH SYSTEM_MODE GROUP BY Closer__c]) {
            waiting.put((Id) a.get('u'), (Integer) a.get('n'));
        }
        for (CqCloser.Person p : c.can) {
            if (!ids.contains(p.id)) { continue; }
            Candidate k = new Candidate();
            k.id = p.id; k.name = p.name; k.jobFunction = jobs.get(p.id); k.site = sites.get(p.id);
            k.waiting = waiting.containsKey(p.id) ? waiting.get(p.id) : 0;
            out.add(k);
        }
        return out;
    }

    /** The owner sends the NC to an approver to close: notification, To Close on their home, and edit access. */
    @AuraEnabled
    public static String send(Id ncId, Id closerId, String note) {
        compliancequest__SQX_Nonconformance__c nc = nc(ncId);
        requireSender(nc);
        if (closerId == null || closerId.getSObjectType() != User.SObjectType) { throw fail('Select the approver who will close it.'); }
        if (closerId == nc.OwnerId) { throw fail('You are the owner: choose I\'ll Close It instead.'); }
        String why = CqCloser.check(nc.Id, closerId);
        if (why != null) { throw fail(why); }
        Id was = nc.Closer__c;
        save(new compliancequest__SQX_Nonconformance__c(Id = nc.Id, Closer__c = closerId, Closer_Asked_On__c = Datetime.now(),
            Closer_Note__c = String.isBlank(note) ? null : note.trim().left(255), Closer_Sent_Back__c = null));
        if (was != null && was != closerId) { new CloserShare().revoke(nc.Id, was); }
        new CloserShare().grant(nc.Id, closerId);
        String closer = userName(closerId);
        notify(nc, closerId, 'Ready to close: ' + nc.Name,
            UserInfo.getName() + ' asks you to close ' + nc.Name + ': ' + nc.compliancequest__NC_Title__c + (String.isBlank(note) ? '' : '. Note: ' + note.trim()));
        return nc.Name + ' sent to ' + closer + ' to close.';
    }

    /** The owner takes it back (to close it themselves, or before picking someone else). */
    @AuraEnabled
    public static String takeBack(Id ncId) {
        compliancequest__SQX_Nonconformance__c nc = nc(ncId);
        requireSender(nc);
        if (nc.Closer__c == null) { return 'Nobody else was asked to close ' + nc.Name + '.'; }
        Id was = nc.Closer__c;
        save(new compliancequest__SQX_Nonconformance__c(Id = nc.Id, Closer__c = null, Closer_Asked_On__c = null, Closer_Note__c = null));
        new CloserShare().revoke(nc.Id, was);
        notify(nc, was, 'No longer yours to close: ' + nc.Name, UserInfo.getName() + ' took ' + nc.Name + ' back. Nothing is needed from you.');
        return nc.Name + ' is back with you.';
    }

    /** The owner nudges the named closer. */
    @AuraEnabled
    public static String remind(Id ncId) {
        compliancequest__SQX_Nonconformance__c nc = nc(ncId);
        requireSender(nc);
        if (nc.Closer__c == null) { throw fail('Nobody has been asked to close ' + nc.Name + '.'); }
        notify(nc, nc.Closer__c, 'Reminder: close ' + nc.Name, UserInfo.getName() + ' asks you to close ' + nc.Name + ': ' + nc.compliancequest__NC_Title__c);
        return 'Reminder sent to ' + nc.Closer__r?.Name + '.';
    }

    /** The named closer sends it back to the owner, saying why. */
    @AuraEnabled
    public static String sendBack(Id ncId, String reason) {
        compliancequest__SQX_Nonconformance__c nc = nc(ncId);
        if (nc.Closer__c == null || nc.Closer__c != UserInfo.getUserId()) { throw fail('Only the person asked to close ' + nc.Name + ' can send it back.'); }
        if (String.isBlank(reason)) { throw fail('Say why it is not ready to close.'); }
        save(new compliancequest__SQX_Nonconformance__c(Id = nc.Id, Closer__c = null, Closer_Asked_On__c = null,
            Closer_Sent_Back__c = (UserInfo.getName() + ', ' + Datetime.now().format('MMM d') + ': ' + reason.trim()).left(255)));
        new CloserShare().revoke(nc.Id, UserInfo.getUserId());
        if (nc.OwnerId.getSObjectType() == User.SObjectType) {
            notify(nc, nc.OwnerId, 'Sent back: ' + nc.Name, UserInfo.getName() + ' did not close ' + nc.Name + ': ' + reason.trim());
        }
        return nc.Name + ' sent back to ' + nc.Owner?.Name + '.';
    }

    /**
     * Stops unless the running user may sign the close now: the owner (an approver) when nobody was asked, the named closer
     * (checked again: still on the list and still not part of the record), or an administrator with a reason.
     * Returns the text the signature records about who closed, or null.
     */
    public static String requireCloser(Id ncId, String adminReason) {
        State s = getState(ncId);
        if (s.canSign) { return s.iAmCloser ? 'as the closer the owner asked' : null; }
        if (s.admin) {
            // standing in for the owner or the named closer: the reason goes with the signature
            if (String.isBlank(adminReason)) { throw fail('Say why you are closing it as administrator.'); }
            return 'as administrator: ' + adminReason.trim().left(200);
        }
        if (s.signBlocker != null) { throw fail(s.signBlocker + ' Ask the owner, ' + s.ownerName + ', to choose another closer.'); }
        if (s.closerId != null) { throw fail(s.closerName + ' was asked to close this NC. The owner can change that.'); }
        if (s.iAmOwner && !s.ownerIsApprover) { throw fail('You need the Approver role to close it yourself. Send it to an approver instead.'); }
        throw fail('Only the owner, ' + s.ownerName + ', or the approver they ask can close this NC.');
    }

    /** After a successful close: the closer's access is no longer needed. */
    public static void closed(Id ncId) {
        compliancequest__SQX_Nonconformance__c nc = nc(ncId);
        if (nc.Closer__c != null && nc.Closer__c != nc.OwnerId) { new CloserShare().revoke(nc.Id, nc.Closer__c); }
    }

    // ------------------------------------------------------------ helpers

    static void requireSender(compliancequest__SQX_Nonconformance__c nc) {
        if (nc.OwnerId != UserInfo.getUserId() && !CqAccess.isAdmin()) { throw fail('Only the owner, ' + nc.Owner?.Name + ', chooses who closes ' + nc.Name + '.'); }
        if (nc.compliancequest__Status__c != 'Complete') { throw fail(nc.Name + ' is not ready to close: every correction has to be done first.'); }
    }

    static void save(compliancequest__SQX_Nonconformance__c change) {
        try {
            Database.update(change, true, AccessLevel.SYSTEM_MODE);
        } catch (DmlException e) {
            throw fail('Not saved: ' + e.getDmlMessage(0));
        }
    }

    /** Job function (CQ Personnel's active job functions) and site (Personnel's site, else the user's division). Blank when not set. */
    static void personnel(Set<Id> users, Map<Id, String> jobs, Map<Id, String> sites) {
        try {
            for (SObject p : Database.query('SELECT Id, compliancequest__SQX_User__c, compliancequest__SQX_Site__r.Name, toLabel(compliancequest__Org_Site__c) '
                    + 'FROM compliancequest__SQX_Personnel__c WHERE compliancequest__SQX_User__c IN :users AND compliancequest__Active__c = true', AccessLevel.SYSTEM_MODE)) {
                Id u = (Id) p.get('compliancequest__SQX_User__c');
                SObject site = p.getSObject('compliancequest__SQX_Site__r');
                String name = site != null ? (String) site.get('Name') : (String) p.get('compliancequest__Org_Site__c');
                if (String.isNotBlank(name)) { sites.put(u, name); }
            }
            Map<Id, List<String>> byUser = new Map<Id, List<String>>();
            for (SObject j : Database.query('SELECT compliancequest__SQX_Personnel__r.compliancequest__SQX_User__c, compliancequest__SQX_Job_Function__r.Name '
                    + 'FROM compliancequest__SQX_Personnel_Job_Function__c WHERE compliancequest__SQX_Personnel__r.compliancequest__SQX_User__c IN :users '
                    + 'AND compliancequest__Active__c = true ORDER BY compliancequest__SQX_Job_Function__r.Name LIMIT 2000', AccessLevel.SYSTEM_MODE)) {
                SObject per = j.getSObject('compliancequest__SQX_Personnel__r');
                SObject jf = j.getSObject('compliancequest__SQX_Job_Function__r');
                if (per == null || jf == null) { continue; }
                Id u = (Id) per.get('compliancequest__SQX_User__c');
                if (!byUser.containsKey(u)) { byUser.put(u, new List<String>()); }
                byUser.get(u).add((String) jf.get('Name'));
            }
            for (Id u : byUser.keySet()) { jobs.put(u, String.join(byUser.get(u), ', ')); }
        } catch (Exception e) { /* CQ Personnel not set up here: the columns stay blank */ }
        try {
            for (SObject u : Database.query('SELECT Id, Division FROM User WHERE Id IN :users')) {
                if (!sites.containsKey(u.Id) && String.isNotBlank((String) u.get('Division'))) { sites.put(u.Id, (String) u.get('Division')); }
            }
        } catch (Exception e) { /* divisions are off in this org */ }
    }

    static void notify(compliancequest__SQX_Nonconformance__c nc, Id userId, String title, String body) {
        String typeName = NOTIFY_TYPE;
        List<SObject> t = Database.query('SELECT Id FROM CustomNotificationType WHERE DeveloperName = :typeName LIMIT 1');
        if (t.isEmpty() || userId == null) { return; }
        Messaging.CustomNotification n = new Messaging.CustomNotification();
        n.setNotificationTypeId(t[0].Id);
        n.setTargetId(nc.Id);
        n.setTitle(title.left(250));
        n.setBody(body.left(750));
        try { n.send(new Set<String>{ String.valueOf(userId) }); } catch (Exception e) { /* the NC still shows on their home */ }
    }

    static compliancequest__SQX_Nonconformance__c nc(Id ncId) {
        if (ncId == null || ncId.getSObjectType() != compliancequest__SQX_Nonconformance__c.SObjectType) { throw fail('This works on a CQ nonconformance.'); }
        List<compliancequest__SQX_Nonconformance__c> rows = [SELECT Id, Name, OwnerId, Owner.Name, compliancequest__NC_Title__c, compliancequest__Status__c,
                compliancequest__Record_Stage__c, Closer__c, Closer__r.Name, Closer_Asked_On__c, Closer_Note__c, Closer_Sent_Back__c
            FROM compliancequest__SQX_Nonconformance__c WHERE Id = :ncId WITH SYSTEM_MODE];
        if (rows.isEmpty()) { throw fail('This nonconformance could not be found, or it is not shared with you.'); }
        return rows[0];
    }
    static String userName(Id userId) {
        List<User> u = [SELECT Name FROM User WHERE Id = :userId WITH SYSTEM_MODE];
        return u.isEmpty() ? 'them' : u[0].Name;
    }
    static AuraHandledException fail(String m) { AuraHandledException e = new AuraHandledException(m); e.setMessage(m); return e; }

    /** Edit access for the named closer, so CQ's Close (run as them) can save. A manual share; taken away when no longer needed. */
    without sharing class CloserShare {
        void grant(Id ncId, Id userId) {
            if (userId == null) { return; }
            List<SObject> have = Database.query('SELECT Id FROM compliancequest__SQX_Nonconformance__Share WHERE ParentId = :ncId AND UserOrGroupId = :userId AND RowCause = \'Manual\'');
            if (!have.isEmpty()) { return; }
            SObject s = Schema.getGlobalDescribe().get('compliancequest__SQX_Nonconformance__Share').newSObject();
            s.put('ParentId', ncId); s.put('UserOrGroupId', userId); s.put('AccessLevel', 'Edit'); s.put('RowCause', 'Manual');
            try { Database.insert(s); } catch (DmlException e) { /* already has edit some other way (CQ's own share, or they own it) */ }
        }
        void revoke(Id ncId, Id userId) {
            if (userId == null) { return; }
            List<SObject> rows = Database.query('SELECT Id FROM compliancequest__SQX_Nonconformance__Share WHERE ParentId = :ncId AND UserOrGroupId = :userId AND RowCause = \'Manual\'');
            if (!rows.isEmpty()) { try { Database.delete(rows); } catch (DmlException e) { /* leave it */ } }
        }
    }
}
