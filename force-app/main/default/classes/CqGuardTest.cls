@IsTest
private class CqGuardTest {
    @TestSetup static void access() { CqTestAccess.grant(); }   /* fresh orgs: see CqTestAccess */

    @IsTest
    static void namedDispositionerOnly() {
        User analyst = CqRoleUsers.make(CqRoleUsers.ANALYST);
        User other = CqRoleUsers.make(CqRoleUsers.ANALYST);
        System.runAs(analyst) {
            CqGuard.Decision mine = CqGuard.check(CqGuard.COMPLETE_DISPOSITION, 'NC-1', CqGuard.DISP_INV, other.Id, new Set<Id>{ analyst.Id });
            System.assert(mine.allowed, 'the named dispositioner may complete it');
            CqGuard.Decision nobody = CqGuard.check(CqGuard.COMPLETE_DISPOSITION, 'NC-1', CqGuard.DISP_INV, other.Id, new Set<Id>());
            System.assert(nobody.allowed, 'nobody named: any Analyst may complete it');
            CqGuard.Decision notMine = CqGuard.check(CqGuard.COMPLETE_DISPOSITION, 'NC-1', CqGuard.DISP_INV, analyst.Id, new Set<Id>{ other.Id });
            System.assert(!notMine.allowed, 'someone else is the dispositioner, even for the NC owner');
            System.assert(notMine.reason.startsWith('Only Role Analyst can complete the disposition on NC-1'), notMine.reason);
            CqGuard.Decision late = CqGuard.check(CqGuard.COMPLETE_DISPOSITION, 'NC-1', CqGuard.IMPLEMENT_STAGE, other.Id, new Set<Id>{ analyst.Id });
            System.assert(!late.allowed, 'not from Implement on');
            System.assert(late.reason.contains('only before Implement'), late.reason);
        }
    }

    @IsTest
    static void roleDecides() {
        User contributor = CqRoleUsers.make(CqRoleUsers.CONTRIBUTOR);
        System.runAs(contributor) {
            CqGuard.Decision d = CqGuard.check(CqGuard.COMPLETE_DISPOSITION, 'NC-1', CqGuard.DISP_INV, null, new Set<Id>{ contributor.Id });
            System.assert(!d.allowed, 'a Contributor cannot disposition, even when named');
            System.assertEquals('You need the Analyst role to complete the disposition. Ask your administrator.', d.reason);
            System.assert(CqGuard.check(CqGuard.COMPLETE_CORRECTION, 'NC-1', CqGuard.IMPLEMENT_STAGE, null, new Set<Id>{ contributor.Id }).allowed);
            System.assert(!CqGuard.check(CqGuard.CLOSE, 'NC-1', CqGuard.VERIFICATION, null, null).allowed);
        }
    }

    @IsTest
    static void approverClosesWithoutOwning() {
        User approver = CqRoleUsers.make(CqRoleUsers.APPROVER);
        User analyst = CqRoleUsers.make(CqRoleUsers.ANALYST);
        Id owner = UserInfo.getUserId();
        System.runAs(approver) {
            System.assert(CqGuard.check(CqGuard.CLOSE, 'NC-1', CqGuard.VERIFICATION, owner, null).allowed, 'the Approver closes, owner or not');
            CqGuard.Decision early = CqGuard.check(CqGuard.CLOSE, 'NC-1', CqGuard.IMPLEMENT_STAGE, owner, null);
            System.assert(!early.allowed && early.reason.contains('only in Verification'), early.reason);
        }
        System.runAs(analyst) {
            CqGuard.Decision d = CqGuard.check(CqGuard.CLOSE, 'NC-1', CqGuard.VERIFICATION, analyst.Id, null);
            System.assertEquals('You need the Approver role to close this NC. Ask your administrator.', d.reason, 'owning it is not enough');
        }
    }

    @IsTest
    static void verifyByAnalystOrNamed() {
        User a = CqRoleUsers.make(CqRoleUsers.ANALYST);
        User b = CqRoleUsers.make(CqRoleUsers.ANALYST);
        User c = CqRoleUsers.make(CqRoleUsers.CONTRIBUTOR);
        System.runAs(a) {
            System.assert(CqGuard.check(CqGuard.VERIFY, 'NC-1', CqGuard.IMPLEMENT_STAGE, null, new Set<Id>()).allowed, 'nobody named: any Analyst verifies');
            System.assert(!CqGuard.check(CqGuard.VERIFY, 'NC-1', CqGuard.IMPLEMENT_STAGE, null, new Set<Id>{ b.Id }).allowed, 'someone else is named');
        }
        System.runAs(c) {
            System.assert(!CqGuard.check(CqGuard.VERIFY, 'NC-1', CqGuard.IMPLEMENT_STAGE, null, new Set<Id>{ c.Id }).allowed, 'a Contributor cannot verify');
        }
    }

    @IsTest
    static void ownerOnlyAndAdmin() {
        User analyst = CqRoleUsers.make(CqRoleUsers.ANALYST);
        Id admin = UserInfo.getUserId();
        System.runAs(analyst) {
            System.assert(CqGuard.check(CqGuard.REMIND_REASSIGN, 'NC-1', CqGuard.IMPLEMENT_STAGE, analyst.Id, null).allowed);
            CqGuard.Decision d = CqGuard.check(CqGuard.REMIND_REASSIGN, 'NC-1', CqGuard.IMPLEMENT_STAGE, admin, null);
            System.assert(!d.allowed, 'only the NC owner reminds and reassigns');
            System.assert(d.reason.startsWith('Only the NC owner'), d.reason);
        }
        // the running test user is an administrator: every person rule passes, the stage still applies
        CqAccess.forceAdmin = true;
        System.assert(CqGuard.check(CqGuard.COMPLETE_DISPOSITION, 'NC-1', CqGuard.DISP_INV, null, new Set<Id>{ analyst.Id }).allowed);
        System.assert(!CqGuard.check(CqGuard.COMPLETE_DISPOSITION, 'NC-1', CqGuard.CLOSED, null, null).allowed);
        Boolean refused = false;
        try { CqGuard.ruleFor('nope'); } catch (IllegalArgumentException e) { refused = true; }
        System.assert(refused);
    }
}
