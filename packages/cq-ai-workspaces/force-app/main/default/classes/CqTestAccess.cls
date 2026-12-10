/**
 * CqTestAccess: what tests need from the org that an admin would set up (10 Dec 2026, first package build with tests).
 *
 * Our code reads and writes as the user (field access is checked), so in a fresh org, such as the one the package build
 * runs its tests in, the running admin sees none of our fields until our permission sets are assigned. In dev the admin
 * already has them. Call from @TestSetup:
 *
 *     @TestSetup static void access() { CqTestAccess.grant(); }
 *
 * joinNcQueue(): CQ's NC flow emails the NC queue when an NC is sent to it, and fails with "0 recipients" when the queue
 * has nobody in it (a fresh org). Adds the running user to the default NC queue.
 * Both run in System.runAs, so they can sit beside other test data without a mixed DML error.
 */
@IsTest
public class CqTestAccess {
    /** Our permission sets that give object and field access (not the custom-permission-only ones, which change behaviour). */
    public static final List<String> SETS = new List<String>{
        'CQAI_Base', 'CQAI_Quality', 'CQAI_Report_a_Problem', 'CQAI_Can_Investigate', 'CQAI_Can_Disposition', 'CQAI_NC_Triage',
        'CQAI_NC_Analyst_Records', 'Field_Actions_User', 'PHR_Lead_Access', 'CqDocComment_Access', 'Serial_Numbers' };

    static String ns() {
        List<String> parts = String.valueOf(CqTestAccess.class).split('\\.');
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

    public static void joinNcQueue() {
        Id q = CqNcAutoTriage.defaultQueue();
        if (q == null) { return; }
        Id me = UserInfo.getUserId();
        if ([SELECT COUNT() FROM GroupMember WHERE GroupId = :q AND UserOrGroupId = :me] > 0) { return; }
        SObject m = Schema.getGlobalDescribe().get('GroupMember').newSObject();
        m.put('GroupId', q); m.put('UserOrGroupId', me);
        System.runAs(new User(Id = me)) { Database.insert(new List<SObject>{ m }); }
    }
}
