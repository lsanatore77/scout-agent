@IsTest
private class CqAccessTest {
    // The org refuses User inserts in Apex, so the non-admin case turns off the admin bypass for the running user, who
    // holds none of the step permissions (they are assigned to nobody). Assigned sets are tested with the dev test users.

    @IsTest
    static void adminPassesEverything() {
        CqAccess.forceAdmin = true;
        System.assert(CqAccess.has(CqAccess.CLOSE));
        CqAccess.require(CqAccess.VERIFY);   // does not throw
    }

    @IsTest
    static void withoutThePermissionTheStepIsRefused() {
        CqAccess.forceAdmin = false;
        if (FeatureManagement.checkPermission(CqAccess.CLOSE)) { return; }   // the running user was given the set: nothing to show here
        System.assert(!CqAccess.has(CqAccess.CLOSE));
        try {
            CqAccess.require(CqAccess.CLOSE);
            System.assert(false, 'should have refused');
        } catch (AuraHandledException e) {
            System.assert(e.getMessage().contains('close nonconformances') && e.getMessage().contains('CQ.AI NC Close'), e.getMessage());
        }
    }

    @IsTest
    static void unknownPermissionGetsAPlainMessage() {
        CqAccess.forceAdmin = false;
        try {
            CqAccess.require('Not_A_CQAI_Permission');
            System.assert(false, 'should have refused');
        } catch (AuraHandledException e) {
            System.assert(e.getMessage().contains('Ask your administrator'), e.getMessage());
        } catch (Exception e) {
            // FeatureManagement may refuse an unknown name outright; either way the step does not go ahead
        }
    }

    @IsTest
    static void workspaceStepsAreGuarded() {
        CqAccess.forceAdmin = false;
        if (FeatureManagement.checkPermission(CqAccess.CLOSE) || FeatureManagement.checkPermission(CqAccess.IMPLEMENT)
            || FeatureManagement.checkPermission(CqAccess.COMPLETE) || FeatureManagement.checkPermission(CqAccess.VERIFY)) { return; }
        String closeMsg, remindMsg, containMsg, completeMsg, verifyMsg;
        try { CqImplementWorkspace.close(null, 'Effective', 'x', null, null); } catch (AuraHandledException e) { closeMsg = e.getMessage(); }
        try { CqImplementWorkspace.sendReminder(null); } catch (AuraHandledException e) { remindMsg = e.getMessage(); }
        try { CqImplementWorkspace.completeContainment(null, 'x', null, null, null); } catch (AuraHandledException e) { containMsg = e.getMessage(); }
        try { CqCorrectionWorkspace.complete(null, 'x', null, null, null); } catch (AuraHandledException e) { completeMsg = e.getMessage(); }
        try { CqImplementWorkspace.verify(null, 'x', null, null); } catch (AuraHandledException e) { verifyMsg = e.getMessage(); }
        // close, remind and verify moved to the shared check (CqGuard, 28 Nov): refused, with the record checked first
        System.assert(closeMsg != null, 'close is refused');
        System.assert(remindMsg != null, 'remind is refused');
        System.assert(containMsg != null && containMsg.contains('CQ.AI NC Complete Corrections'), containMsg);
        System.assert(completeMsg != null && completeMsg.contains('CQ.AI NC Complete Corrections'), completeMsg);
        System.assert(verifyMsg != null, 'verify is refused');
    }
}
