/**
 * CqDocRelease: the Release step of document control (Lou, 3 Dec 2026: "an option to manually release the document on a specific
 * date"). After approval a Controlled Document is Pre-Release. The author (or an administrator) chooses the date it becomes Current:
 * today or earlier releases it now; a later date sets the effective date and the document waits in Pre-Release. releaseDue() is run
 * every day by the CQ Document Release job (this class is Schedulable), because CQ's own release run did not release documents in
 * this org (SOP-CAL-006[D] was still Pre-Release three weeks after its effective date).
 */
public with sharing class CqDocRelease implements Schedulable {
    public class State {
        @AuraEnabled public String status; @AuraEnabled public String line; @AuraEnabled public Date effectiveDate;
        @AuraEnabled public Boolean canRelease = false;
    }

    @AuraEnabled
    public static State getState(Id recordId) {
        compliancequest__SQX_Controlled_Document__c d = doc(recordId);
        State s = new State();
        s.status = d.compliancequest__Document_Status__c; s.effectiveDate = d.compliancequest__Effective_Date__c;
        Boolean waiting = s.status == 'Approved' || s.status == 'Pre-Release';
        s.canRelease = waiting && (d.OwnerId == UserInfo.getUserId() || CqAccess.isAdmin());
        if (s.status == 'Draft') { s.line = 'Not released yet. A document is released after every approver has signed.'; }
        else if (s.status == 'Approved') { s.line = 'Approved. Choose the date it becomes Current.'; }
        else if (s.status == 'Pre-Release') {
            s.line = s.effectiveDate != null && s.effectiveDate > Date.today()
                ? 'Approved. It becomes Current on ' + s.effectiveDate.format() + ', or the author can release it now.'
                : 'Approved and waiting to be released. Choose the date it becomes Current.';
        }
        else if (s.status == 'Current') { s.line = 'Current. This is the revision people work from.'; }
        else { s.line = s.status; }
        return s;
    }

    /** Releases the document on the date: today or earlier makes it Current now; a later date keeps it in Pre-Release until then. */
    @AuraEnabled
    public static State release(Id recordId, Date onDate) {
        compliancequest__SQX_Controlled_Document__c d = doc(recordId);
        if (d.OwnerId != UserInfo.getUserId() && !CqAccess.isAdmin()) { throw new AuraHandledException('Only ' + d.Owner.Name + ', the author, can release this document.'); }
        if (d.compliancequest__Document_Status__c != 'Approved' && d.compliancequest__Document_Status__c != 'Pre-Release') {
            throw new AuraHandledException('Only an approved document can be released.');
        }
        Date target = onDate == null ? Date.today() : onDate;
        if (target < Date.today()) { target = Date.today(); }
        compliancequest__SQX_Controlled_Document__c u = new compliancequest__SQX_Controlled_Document__c(Id = recordId, compliancequest__Effective_Date__c = target);
        u.compliancequest__Document_Status__c = target <= Date.today() ? 'Current' : 'Pre-Release';
        try { update u; } catch (DmlException e) { throw new AuraHandledException(e.getDmlMessage(0)); }
        CqDocAudit.note(recordId, d.Name, CqDocAudit.RELEASED, target <= Date.today()
            ? 'Released: now Current, effective ' + target.format()
            : 'Release scheduled: becomes Current on ' + target.format());
        return getState(recordId);
    }

    /** Pre-Release documents whose effective date has come become Current. */
    public static Integer releaseDue() {
        List<compliancequest__SQX_Controlled_Document__c> due = [
            SELECT Id, Name FROM compliancequest__SQX_Controlled_Document__c
            WHERE compliancequest__Document_Status__c = 'Pre-Release' AND compliancequest__Effective_Date__c <= TODAY LIMIT 100];
        for (compliancequest__SQX_Controlled_Document__c d : due) { d.compliancequest__Document_Status__c = 'Current'; }
        if (!due.isEmpty()) { update due; }
        // 100 a run keeps the notes inside the limit on DML statements; any more are released by the next daily run
        for (compliancequest__SQX_Controlled_Document__c d : due) { CqDocAudit.note(d.Id, d.Name, CqDocAudit.RELEASED, 'Released automatically: its effective date came, so it is now Current'); }
        return due.size();
    }

    public void execute(SchedulableContext c) { releaseDue(); }

    static compliancequest__SQX_Controlled_Document__c doc(Id recordId) {
        return [SELECT Id, Name, OwnerId, Owner.Name, compliancequest__Document_Status__c, compliancequest__Effective_Date__c
                FROM compliancequest__SQX_Controlled_Document__c WHERE Id = :recordId];
    }
}
