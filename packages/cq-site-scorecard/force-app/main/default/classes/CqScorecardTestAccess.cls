/**
 * CqScorecardTestAccess: gives the running test user the Site Scorecard permission sets (Lou, 22 Dec 2026).
 *
 * The scorecard reads and writes as the user (field access is checked), so in a fresh org, such as the one the package
 * build runs its tests in, the running admin sees none of its fields until these sets are assigned. In dev the admin
 * already has them. It is the scorecard's own copy of CqTestAccess, so the scorecard does not need CQ.AI Workspaces.
 *
 *     @TestSetup static void access() { CqScorecardTestAccess.grant(); }
 */
@IsTest
public class CqScorecardTestAccess {
    public static final List<String> SETS = new List<String>{ 'CQAI_Scorecard_Viewer', 'CQAI_Scorecard_Manager' };

    static String ns() {
        List<String> parts = String.valueOf(CqScorecardTestAccess.class).split('\\.');
        return parts.size() > 1 ? parts[0] : null;
    }

    public static void grant() {
        Id me = UserInfo.getUserId();
        Set<Id> have = new Set<Id>();
        for (PermissionSetAssignment a : [SELECT PermissionSetId FROM PermissionSetAssignment WHERE AssigneeId = :me]) { have.add(a.PermissionSetId); }
        List<SObject> add = new List<SObject>();
        String prefix = ns();
        for (PermissionSet p : [SELECT Id FROM PermissionSet WHERE Name IN :SETS AND NamespacePrefix = :prefix]) {
            if (have.contains(p.Id)) { continue; }
            SObject a = Schema.getGlobalDescribe().get('PermissionSetAssignment').newSObject();
            a.put('AssigneeId', me); a.put('PermissionSetId', p.Id);
            add.add(a);
        }
        if (add.isEmpty()) { return; }
        System.runAs(new User(Id = me)) { Database.insert(add); }
    }
}
