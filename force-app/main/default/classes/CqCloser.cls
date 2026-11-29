/**
 * CqCloser: who may close an NC (NC Roles Standard, "Closing an NC: the named closer", Lou 28 Nov).
 *
 * The approver list is everyone with the Approver role (CQ.AI NC Close, given directly or through a permission set group).
 * Anyone who is part of the record is left out: assigned to, completed or verified a correction or containment,
 * investigated, or dispositioned this NC. The NC owner is the one exception and may close their own NC.
 * People left out come back with the reason, so the picker can show why they are missing.
 *
 * CQ keeps who completed or verified as a name (text), so those are matched to users by name, beside the assignee fields.
 * The same check runs again at close (check()), because people can join the record after the closer was picked.
 */
public with sharing class CqCloser {
    public class Person {
        @AuraEnabled public Id id; @AuraEnabled public String name;
        @AuraEnabled public String reason;     // why they can't close; null when they can
        @AuraEnabled public Boolean owner = false;
    }
    public class Closers {
        @AuraEnabled public List<Person> can = new List<Person>();
        @AuraEnabled public List<Person> cannot = new List<Person>();
        @AuraEnabled public Boolean ownerCan = false;    // the owner is on the approver list
        @AuraEnabled public Boolean nobody = false;      // nobody but the owner can, and the owner is not an approver either
    }

    /** The approver list for this NC: who can close it, and who on the list can't, with the reason. */
    @AuraEnabled
    public static Closers forNc(Id ncId) {
        compliancequest__SQX_Nonconformance__c nc = nc(ncId);
        Map<Id, String> part = participants(ncId);
        Closers c = new Closers();
        Set<Id> approvers = approverIds();
        Map<Id, String> names = activeNames(approvers);
        for (Id u : sortedByName(names)) {
            Person p = new Person();
            p.id = u; p.name = names.get(u); p.owner = u == nc.OwnerId;
            if (!p.owner && part.containsKey(u)) { p.reason = part.get(u); c.cannot.add(p); }
            else { c.can.add(p); if (p.owner) { c.ownerCan = true; } }
        }
        c.nobody = c.can.isEmpty();
        return c;
    }

    /** Null when the user may close this NC as its closer; otherwise the plain reason. */
    public static String check(Id ncId, Id userId) {
        compliancequest__SQX_Nonconformance__c nc = nc(ncId);
        if (!approverIds().contains(userId)) { return userName(userId) + ' is not on the approver list (the Approver role).'; }
        if (userId == nc.OwnerId) { return null; }
        String why = participants(ncId).get(userId);
        return why == null ? null : userName(userId) + ' can\'t close ' + nc.Name + ': ' + why.uncapitalize() + '.';
    }

    /** Everyone who is part of the record besides the owner, with what they did (the first reason found). */
    public static Map<Id, String> participants(Id ncId) {
        Map<Id, String> out = new Map<Id, String>();
        Map<String, String> byName = new Map<String, String>();   // completed or verified, kept by CQ as a name

        for (compliancequest__SQX_Action__c a : (List<compliancequest__SQX_Action__c>) CqRead.rows([
                SELECT Name, compliancequest__SQX_User__c, compliancequest__Completed_By__c,
                       compliancequest__SQX_Verification_User__c, compliancequest__Verified_By__c
                FROM compliancequest__SQX_Action__c WHERE compliancequest__SQX_Nonconformance__c = :ncId
                AND compliancequest__Status__c != null WITH SYSTEM_MODE LIMIT 500], List<compliancequest__SQX_Action__c>.class)) {
            add(out, a.compliancequest__SQX_User__c, 'Has correction ' + a.Name);
            add(out, a.compliancequest__SQX_Verification_User__c, 'Verifies correction ' + a.Name);
            addName(byName, a.compliancequest__Completed_By__c, 'Completed correction ' + a.Name);
            addName(byName, a.compliancequest__Verified_By__c, 'Verified correction ' + a.Name);
        }
        for (compliancequest__SQX_Containment__c k : (List<compliancequest__SQX_Containment__c>) CqRead.rows([
                SELECT Name, compliancequest__SQX_User__c, compliancequest__Completed_By__c
                FROM compliancequest__SQX_Containment__c WHERE compliancequest__SQX_Nonconformance__c = :ncId
                AND compliancequest__Status__c != 'Void' WITH SYSTEM_MODE LIMIT 500], List<compliancequest__SQX_Containment__c>.class)) {
            add(out, k.compliancequest__SQX_User__c, 'Has containment ' + k.Name);
            addName(byName, k.compliancequest__Completed_By__c, 'Completed containment ' + k.Name);
        }
        for (compliancequest__SQX_Disposition__c d : (List<compliancequest__SQX_Disposition__c>) CqRead.rows([
                SELECT Name, compliancequest__Lot_Number__c, compliancequest__SQX_User__c, compliancequest__Completed_By__c
                FROM compliancequest__SQX_Disposition__c WHERE compliancequest__SQX_Nonconformance__c = :ncId
                AND compliancequest__Status__c != 'Void' WITH SYSTEM_MODE LIMIT 500], List<compliancequest__SQX_Disposition__c>.class)) {
            String what = d.compliancequest__Lot_Number__c == null ? d.Name : 'lot ' + d.compliancequest__Lot_Number__c;
            add(out, d.compliancequest__SQX_User__c, 'Dispositions ' + what);
            addName(byName, d.compliancequest__Completed_By__c, 'Dispositioned ' + what);
        }
        for (compliancequest__SQX_Investigation__c i : (List<compliancequest__SQX_Investigation__c>) CqRead.rows([
                SELECT Name, OwnerId, compliancequest__Completed_By__c
                FROM compliancequest__SQX_Investigation__c WHERE compliancequest__SQX_Nonconformance__c = :ncId
                WITH SYSTEM_MODE LIMIT 50], List<compliancequest__SQX_Investigation__c>.class)) {
            if (i.OwnerId != null && i.OwnerId.getSObjectType() == User.SObjectType) { add(out, i.OwnerId, 'Investigates ' + i.Name); }
            addName(byName, i.compliancequest__Completed_By__c, 'Investigated ' + i.Name);
        }
        if (!byName.isEmpty()) {
            Set<String> ns = byName.keySet();
            for (User u : [SELECT Id, Name FROM User WHERE Name IN :ns WITH SYSTEM_MODE]) {
                // a completion says more than an assignment, so it replaces one
                String why = byName.get(u.Name.toLowerCase());
                if (!out.containsKey(u.Id) || out.get(u.Id).startsWith('Has ') || out.get(u.Id).startsWith('Dispositions ')
                        || out.get(u.Id).startsWith('Investigates ') || out.get(u.Id).startsWith('Verifies ')) { out.put(u.Id, why); }
            }
        }
        return out;
    }

    /** Active users with CQ.AI NC Close, given by a permission set or through a permission set group. */
    public static Set<Id> approverIds() { return holders(CqAccess.CLOSE); }

    /** Active users holding a CQ.AI custom permission, given by a permission set or through a permission set group. */
    public static Set<Id> holders(String perm) {
        Set<Id> sets = new Set<Id>();
        for (SObject cp : Database.query('SELECT Id FROM CustomPermission WHERE DeveloperName = :perm')) {
            Id cpId = cp.Id;
            for (SObject a : Database.query('SELECT ParentId FROM SetupEntityAccess WHERE SetupEntityId = :cpId')) { sets.add((Id) a.get('ParentId')); }
        }
        Set<Id> out = new Set<Id>();
        if (sets.isEmpty()) { return out; }
        Set<Id> groups = new Set<Id>();
        for (SObject g : Database.query('SELECT PermissionSetGroupId FROM PermissionSetGroupComponent WHERE PermissionSetId IN :sets')) {
            groups.add((Id) g.get('PermissionSetGroupId'));
        }
        String q = 'SELECT AssigneeId FROM PermissionSetAssignment WHERE (PermissionSetId IN :sets'
            + (groups.isEmpty() ? '' : ' OR PermissionSetGroupId IN :groups') + ') AND Assignee.IsActive = true LIMIT 2000';
        for (SObject a : Database.query(q)) { out.add((Id) a.get('AssigneeId')); }
        return out;
    }

    // ------------------------------------------------------------ helpers

    static void add(Map<Id, String> out, Id userId, String why) {
        if (userId != null && !out.containsKey(userId)) { out.put(userId, why); }
    }
    static void addName(Map<String, String> byName, String name, String why) {
        if (String.isNotBlank(name) && !byName.containsKey(name.trim().toLowerCase())) { byName.put(name.trim().toLowerCase(), why); }
    }
    static compliancequest__SQX_Nonconformance__c nc(Id ncId) {
        List<compliancequest__SQX_Nonconformance__c> rows = [SELECT Id, Name, OwnerId FROM compliancequest__SQX_Nonconformance__c WHERE Id = :ncId WITH SYSTEM_MODE];
        if (rows.isEmpty()) { throw new AuraHandledException('This nonconformance could not be found.'); }
        return rows[0];
    }
    static Map<Id, String> activeNames(Set<Id> ids) {
        Map<Id, String> out = new Map<Id, String>();
        for (SObject u : Database.query('SELECT Id, Name FROM User WHERE Id IN :ids AND IsActive = true')) { out.put(u.Id, (String) u.get('Name')); }
        return out;
    }
    static List<Id> sortedByName(Map<Id, String> names) {
        Map<String, Id> byKey = new Map<String, Id>();
        for (Id u : names.keySet()) { byKey.put(names.get(u).toLowerCase() + '|' + u, u); }
        List<String> keys = new List<String>(byKey.keySet());
        keys.sort();
        List<Id> out = new List<Id>();
        for (String k : keys) { out.add(byKey.get(k)); }
        return out;
    }
    static String userName(Id userId) {
        List<User> u = [SELECT Name FROM User WHERE Id = :userId WITH SYSTEM_MODE];
        return u.isEmpty() ? 'This person' : u[0].Name;
    }
}
