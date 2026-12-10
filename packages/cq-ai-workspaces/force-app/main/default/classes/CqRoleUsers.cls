/**
 * CqRoleUsers: test users who hold one of the standard NC roles (NC Roles Standard, 28 Nov), for limited-user tests.
 *
 *     User analyst = CqRoleUsers.make(CqRoleUsers.ANALYST);
 *     System.runAs(analyst) { CqDispositionWorkspace.getView(ncId); }
 *
 * Each role gets what an admin would assign: CQ.AI Quality Base and CQ Base User for everyone, Contributor for every
 * working role, the role's own CQ.AI group, and the CQ group that goes with it. Users are Standard User profile, like
 * Test Chicago and Test Dallas. Call make() before inserting test data, or inside System.runAs, to avoid mixed DML.
 */
@IsTest
public class CqRoleUsers {
    public static final String CONTRIBUTOR = 'Contributor';
    public static final String COORDINATOR = 'Coordinator';
    public static final String ANALYST = 'Analyst';
    public static final String APPROVER = 'Approver';

    static final Map<String, List<String>> GROUPS = new Map<String, List<String>>{
        CONTRIBUTOR => new List<String>{ 'CQAI_Role_Contributor', 'CQ_NC_Task_Assignee_PSG' },
        COORDINATOR => new List<String>{ 'CQAI_Role_Contributor', 'CQ_NC_Task_Assignee_PSG', 'CQAI_Role_Coordinator', 'CQ_NC_Owner_PSG' },
        ANALYST     => new List<String>{ 'CQAI_Role_Contributor', 'CQ_NC_Task_Assignee_PSG', 'CQAI_Role_Analyst', 'CQ_NC_Owner_PSG' },
        APPROVER    => new List<String>{ 'CQAI_Role_Contributor', 'CQ_NC_Task_Assignee_PSG', 'CQAI_Role_Approver', 'CQ_NC_Approver_PSG' }
    };
    static final List<String> EVERYONE = new List<String>{ 'CQAI_Quality_Base', 'CQ_Base_User_PSG' };

    static Integer made = 0;

    /** A new active user holding the role. */
    public static User make(String role) {
        if (!GROUPS.containsKey(role)) { throw new IllegalArgumentException('No such role: ' + role); }
        SObject u;
        System.runAs(new User(Id = UserInfo.getUserId())) {
            made++;
            String key = role.toLowerCase() + made + '.' + String.valueOf(Crypto.getRandomInteger()).replace('-', '');
            // built and saved generically: the Tooling compile used here refuses User fields and User DML written out by name
            u = Schema.getGlobalDescribe().get('User').newSObject();
            Map<String, Object> f = new Map<String, Object>{
                'LastName' => 'Role ' + role, 'Alias' => ('r' + role).left(5) + made,
                'Email' => key + '@cqai-role-test.example.com', 'Username' => key + '@cqai-role-test.example.com',
                'ProfileId' => [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1].Id,
                'TimeZoneSidKey' => 'America/Chicago', 'LocaleSidKey' => 'en_US', 'EmailEncodingKey' => 'UTF-8', 'LanguageLocaleKey' => 'en_US' };
            for (String k : f.keySet()) { u.put(k, f.get(k)); }
            Database.insert(new List<SObject>{ u });
            List<String> names = new List<String>(EVERYONE);
            names.addAll(GROUPS.get(role));
            List<SObject> psa = new List<SObject>();
            List<PermissionSetGroup> groups = [SELECT Id, DeveloperName, Status FROM PermissionSetGroup WHERE DeveloperName IN :names];
            // In a fresh org (the package build) the groups are still being calculated, and a group must be "Updated" to be assigned.
            List<Id> notReady = new List<Id>();
            for (PermissionSetGroup g : groups) { if (g.Status != 'Updated') { notReady.add(g.Id); } }
            if (!notReady.isEmpty()) { Test.calculatePermissionSetGroup(notReady); }
            for (PermissionSetGroup g : groups) {
                SObject a = Schema.getGlobalDescribe().get('PermissionSetAssignment').newSObject();
                a.put('AssigneeId', u.get('Id')); a.put('PermissionSetGroupId', g.Id);
                psa.add(a);
            }
            Database.insert(psa);
        }
        return (User) u;
    }
}
