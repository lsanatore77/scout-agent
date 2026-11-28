/**
 * CqAccess: the one place CQ.AI asks "may this person do this step?" (Lou, 28 Nov).
 *
 * Each step has a custom permission, given by its CQ.AI permission set (for example CQ.AI NC Close gives CQAI_NC_Close).
 * A permission set can only grant whole Apex classes, and Implement, Complete Corrections, Verify and Close share
 * CqImplementWorkspace, so the class alone cannot keep them apart: these checks do, in the Apex (the real lock) and in
 * the flags the screens use to hide what the person cannot do.
 *
 * An administrator (Modify All Data on the profile) passes every check, so everything works with no configuration.
 * The checks add to the existing ones (the NC owner closes, the assignee completes their own); they never loosen them.
 */
public with sharing class CqAccess {
    public static final String TRIAGE = 'CQAI_NC_Triage';
    public static final String IMPLEMENT = 'CQAI_NC_Implement';
    public static final String COMPLETE = 'CQAI_NC_Complete_Corrections';
    public static final String VERIFY = 'CQAI_NC_Verify';
    public static final String CLOSE = 'CQAI_NC_Close';
    public static final String FIND = 'CQAI_Find_Records';
    public static final String ASK_CQ = 'CQAI_Ask_CQ';
    public static final String ALL_DIVISIONS = 'CQAI_All_Divisions';
    public static final String DISPOSITION = 'CQAI_Can_Disposition';

    /** What each step is called in the message, and the permission set that gives it. */
    static final Map<String, List<String>> NAMES = new Map<String, List<String>>{
        TRIAGE => new List<String>{ 'triage nonconformances', 'CQ.AI NC Triage' },
        IMPLEMENT => new List<String>{ 'manage corrections (remind and reassign)', 'CQ.AI NC Implement' },
        COMPLETE => new List<String>{ 'complete corrections and containments', 'CQ.AI NC Complete Corrections' },
        VERIFY => new List<String>{ 'verify corrections', 'CQ.AI NC Verify' },
        CLOSE => new List<String>{ 'close nonconformances', 'CQ.AI NC Close' },
        FIND => new List<String>{ 'find records', 'CQ.AI Find Records' },
        ASK_CQ => new List<String>{ 'use Ask CQ', 'CQ.AI Ask CQ' },
        ALL_DIVISIONS => new List<String>{ 'see every division', 'CQ.AI All Divisions' },
        DISPOSITION => new List<String>{ 'complete dispositions', 'CQ.AI NC Disposition' }
    };

    static Boolean admin;
    @TestVisible static Boolean forceAdmin;   // tests: run the checks as a non-administrator would

    /** Modify All Data on the profile (dynamic, as in CqFieldActionClose: the field does not compile here). Asked once per request. */
    public static Boolean isAdmin() {
        if (forceAdmin != null) { return forceAdmin; }
        if (admin == null) {
            List<SObject> p = Database.query('SELECT PermissionsModifyAllData FROM Profile WHERE Id = \'' + String.escapeSingleQuotes(UserInfo.getProfileId()) + '\'');
            admin = !p.isEmpty() && (Boolean) p[0].get('PermissionsModifyAllData');
        }
        return admin;
    }

    /** True when the running user may do the step: an administrator, or someone with its custom permission. */
    public static Boolean has(String permission) {
        return isAdmin() || FeatureManagement.checkPermission(permission);
    }

    /** Stops with a plain message when the running user may not do the step. */
    public static void require(String permission) {
        if (has(permission)) { return; }
        List<String> n = NAMES.get(permission);
        String m = n == null
            ? 'You don\'t have permission to do this. Ask your administrator.'
            : 'You don\'t have permission to ' + n[0] + '. Ask your administrator for the ' + n[1] + ' permission set.';
        AuraHandledException e = new AuraHandledException(m);
        e.setMessage(m);   // so getMessage() carries it too (in Apex and tests), not only the screen
        throw e;
    }
}
