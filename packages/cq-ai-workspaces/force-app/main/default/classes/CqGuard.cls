/**
 * CqGuard: the shared check for NC tasks (NC Roles Standard, Lou, 28 Nov).
 *
 * Every workspace action asks one question here, for example "may this user complete the disposition on this NC?"
 * The answer comes from the task table below, the one copy of the rule:
 *   1. the user has the task's capability (a custom permission, given by a role), or is an administrator (CqAccess);
 *   2. the NC is in one of the task's stages;
 *   3. where the task says so, the user is the person named on the record (the assignee) or the NC owner.
 * CQ's own rules still apply after this, because every save still goes through CQ.
 *
 * Room to grow: the table can move into custom metadata, and other processes (Complaints, CAPA) add their own tasks,
 * without changing the workspaces that call check() and require().
 */
public with sharing class CqGuard {
    // the person a task needs, besides the capability
    public static final String ANYONE = 'anyone';
    public static final String NAMED = 'named';   // the person named on the record (assignee, dispositioner)
    public static final String OWNER = 'owner';   // the NC owner

    // NC stages (CQ's API values)
    public static final String DRAFT = 'Draft';
    public static final String TRIAGE_STAGE = 'Triage';
    public static final String DISP_INV = 'Disposition_Investigate';
    public static final String IMPLEMENT_STAGE = 'Implement';
    public static final String VERIFICATION = 'Verification';
    public static final String CLOSED = 'Closed';
    static final Map<String, String> STAGE_LABELS = new Map<String, String>{
        DRAFT => 'Draft', TRIAGE_STAGE => 'Triage', DISP_INV => 'Disposition / Investigate',
        IMPLEMENT_STAGE => 'Implement', VERIFICATION => 'Verification', CLOSED => 'Closed' };

    // tasks
    public static final String TRIAGE = 'triage';
    public static final String COMPLETE_DISPOSITION = 'completeDisposition';
    public static final String INVESTIGATE = 'investigate';
    public static final String REMIND_REASSIGN = 'remindReassign';
    public static final String COMPLETE_CORRECTION = 'completeCorrection';
    public static final String VERIFY = 'verify';
    public static final String CLOSE = 'close';

    public class Rule {
        public String task; public String label; public String role;
        public List<String> capabilities; public Set<String> stages; public String person;
        public String stageWords;   // how the message names the stages, when a list of them reads badly
        Rule(String task, String label, String role, List<String> capabilities, List<String> stages, String person) {
            this(task, label, role, capabilities, stages, person, null);
        }
        Rule(String task, String label, String role, List<String> capabilities, List<String> stages, String person, String stageWords) {
            this.task = task; this.label = label; this.role = role; this.capabilities = capabilities;
            this.stages = new Set<String>(stages); this.person = person; this.stageWords = stageWords;
        }
    }

    /** The NC task table. The role is what the message names; the capability is what is checked. */
    static final Map<String, Rule> TABLE = new Map<String, Rule>{
        TRIAGE => new Rule(TRIAGE, 'triage this NC', 'Coordinator', new List<String>{ CqAccess.TRIAGE },
            new List<String>{ DRAFT, TRIAGE_STAGE }, ANYONE),
        // CQ allows a disposition until Implement (its rule on the lot record), so the stages match CQ's
        COMPLETE_DISPOSITION => new Rule(COMPLETE_DISPOSITION, 'complete the disposition', 'Analyst', new List<String>{ CqAccess.DISPOSITION },
            new List<String>{ DRAFT, TRIAGE_STAGE, DISP_INV }, NAMED, 'before Implement'),
        // the investigator (the investigation's owner) or an administrator; others read it (Lou, 29 Nov, option A)
        INVESTIGATE => new Rule(INVESTIGATE, 'work on the investigation', 'Analyst', new List<String>{ 'CQAI_Can_Investigate' },
            new List<String>{ DISP_INV }, NAMED),
        REMIND_REASSIGN => new Rule(REMIND_REASSIGN, 'remind or reassign', 'Analyst', new List<String>{ CqAccess.IMPLEMENT },
            new List<String>{ DISP_INV, IMPLEMENT_STAGE, VERIFICATION }, OWNER),
        COMPLETE_CORRECTION => new Rule(COMPLETE_CORRECTION, 'complete this correction', 'Contributor', new List<String>{ CqAccess.COMPLETE },
            new List<String>{ IMPLEMENT_STAGE }, NAMED),
        // the verifier named on the correction, if any; otherwise any Analyst (verify moved from the owner to Analyst, 28 Nov)
        VERIFY => new Rule(VERIFY, 'verify this correction', 'Analyst', new List<String>{ CqAccess.VERIFY },
            new List<String>{ IMPLEMENT_STAGE, VERIFICATION }, NAMED),
        CLOSE => new Rule(CLOSE, 'close this NC', 'Approver', new List<String>{ CqAccess.CLOSE },
            new List<String>{ VERIFICATION }, ANYONE)
    };

    public class Decision {
        @AuraEnabled public Boolean allowed = false;
        @AuraEnabled public String reason;   // plain words, for the screen; null when allowed
    }

    public static Rule ruleFor(String task) {
        Rule r = TABLE.get(task);
        if (r == null) { throw new IllegalArgumentException('No such task: ' + task); }
        return r;
    }

    /**
     * The decision, from what the caller already knows: the NC's name, its stage (API value) and owner, and the people
     * named on the record for this task (empty when nobody is named, in which case anyone with the capability may act).
     */
    public static Decision check(String task, String ncName, String stage, Id ownerId, Set<Id> namedIds) {
        Rule r = ruleFor(task);
        Decision d = new Decision();
        Id me = UserInfo.getUserId();
        Boolean admin = CqAccess.isAdmin();
        if (!admin) {
            Boolean can = false;
            for (String c : r.capabilities) { if (CqAccess.has(c)) { can = true; } }
            if (!can) { d.reason = 'You need the ' + r.role + ' role to ' + r.label + '. Ask your administrator.'; return d; }
        }
        if (stage != null && !r.stages.contains(stage)) {
            List<String> places = new List<String>();
            for (String s : r.stages) { places.add(STAGE_LABELS.containsKey(s) ? STAGE_LABELS.get(s) : s); }
            d.reason = 'You can ' + r.label + ' only ' + (r.stageWords != null ? r.stageWords : 'in ' + String.join(places, ' or ')) + '. ' + (ncName == null ? 'This NC' : ncName)
                + ' is in ' + (STAGE_LABELS.containsKey(stage) ? STAGE_LABELS.get(stage) : stage) + '.';
            return d;
        }
        if (!admin && r.person == NAMED && namedIds != null && !namedIds.isEmpty() && !namedIds.contains(me)) {
            d.reason = 'Only ' + names(namedIds) + ' can ' + r.label + (ncName == null ? '' : ' on ' + ncName)
                + '. The NC owner can remind or reassign them.';
            return d;
        }
        if (!admin && r.person == OWNER && ownerId != null && ownerId != me) {
            d.reason = 'Only the NC owner, ' + names(new Set<Id>{ ownerId }) + ', can ' + r.label + (ncName == null ? '' : ' on ' + ncName) + '.';
            return d;
        }
        d.allowed = true;
        return d;
    }

    /** Looks up the NC's name, stage and owner, then stops with the plain reason when the user may not do the task. */
    public static void require(String task, Id ncId, Set<Id> namedIds) {
        List<compliancequest__SQX_Nonconformance__c> ncs = [
            SELECT Name, compliancequest__Record_Stage__c, OwnerId FROM compliancequest__SQX_Nonconformance__c WHERE Id = :ncId WITH SYSTEM_MODE];
        if (ncs.isEmpty()) { fail('This nonconformance could not be found.'); }
        Decision d = check(task, ncs[0].Name, ncs[0].compliancequest__Record_Stage__c, ncs[0].OwnerId, namedIds);
        if (!d.allowed) { fail(d.reason); }
    }

    static void fail(String m) {
        AuraHandledException e = new AuraHandledException(m);
        e.setMessage(m);
        throw e;
    }

    static String names(Set<Id> ids) {
        List<String> out = new List<String>();
        for (User u : [SELECT Name FROM User WHERE Id IN :ids WITH SYSTEM_MODE ORDER BY Name]) { out.add(u.Name); }
        return out.isEmpty() ? 'the person named on it' : String.join(out, ' or ');
    }
}
