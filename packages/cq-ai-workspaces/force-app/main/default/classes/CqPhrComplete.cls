/**
 * CqPhrComplete: Complete Review on a complaint's Product History Review (Lou, 3 Dec). The checklist must be done and the
 * summary written; then, when CQ's policy asks, the person signs (action completephr, kept in the complaint's CQ activity
 * log), and the review is set to Complete with who completed it and when. The review's own record is changed by CQ's
 * rules; the signature and the status change happen in one request, so a refused signature changes nothing.
 */
public with sharing class CqPhrComplete {
    public static final String ACTION = 'completephr';

    public class State {
        @AuraEnabled public Id phrId;
        @AuraEnabled public String phrName;
        @AuraEnabled public Boolean complete = false;
        @AuraEnabled public String blocker;      // what is missing before it can be completed, or null
    }

    static compliancequest__SQX_Product_History_Review__c review(Id complaintId) {
        for (compliancequest__SQX_Product_History_Review__c p : [
                SELECT Id, Name, compliancequest__Status__c, compliancequest__Pending_PHR_Checklist_Count__c,
                    compliancequest__Product_History_Review_Summary__c
                FROM compliancequest__SQX_Product_History_Review__c
                WHERE compliancequest__SQX_Complaint__c = :complaintId ORDER BY CreatedDate DESC LIMIT 1]) {
            return p;
        }
        return null;
    }

    @TestVisible
    static String blockerOf(compliancequest__SQX_Product_History_Review__c p) {
        Integer pending = p.compliancequest__Pending_PHR_Checklist_Count__c == null ? 0 : Integer.valueOf(p.compliancequest__Pending_PHR_Checklist_Count__c);
        if (pending > 0) { return pending + (pending == 1 ? ' checklist item is' : ' checklist items are') + ' still pending.'; }
        if (String.isBlank(p.compliancequest__Product_History_Review_Summary__c)) { return 'The PHR Summary is not written.'; }
        return null;
    }

    @AuraEnabled
    public static State getState(Id complaintId) {
        State s = new State();
        compliancequest__SQX_Product_History_Review__c p = review(complaintId);
        if (p == null) { return s; }
        s.phrId = p.Id; s.phrName = p.Name;
        s.complete = p.compliancequest__Status__c == 'Completed';
        s.blocker = s.complete ? null : blockerOf(p);
        return s;
    }

    @AuraEnabled
    public static String completeReview(Id complaintId, String comment, String password) {
        compliancequest__SQX_Product_History_Review__c p = review(complaintId);
        if (p == null) { throw new AuraHandledException('There is no Product History Review on this complaint.'); }
        if (p.compliancequest__Status__c == 'Completed') { throw new AuraHandledException(p.Name + ' is already complete.'); }
        String why = blockerOf(p);
        if (why != null) { throw new AuraHandledException(p.Name + ' is not ready to complete. ' + why); }
        Savepoint sp = Database.setSavepoint();
        Boolean signed = false;
        try {
            CqComplaintSignable.signing = 'completing Product History Review ' + p.Name;
            signed = CqEsign.sign(complaintId, ACTION, comment, password, true);
        } catch (AuraHandledException e) {
            Database.rollback(sp); throw e;
        }
        try {
            // CQ's rule Prevent_Modification_of_Fields refuses a Status or Completed By change unless an Activity Code says
            // which action made it (Lou, 8 Dec 2026), so the completion names its action
            update as user new compliancequest__SQX_Product_History_Review__c(Id = p.Id, compliancequest__Status__c = 'Completed',
                compliancequest__Activity_Code__c = ACTION,
                compliancequest__Completed_By__c = UserInfo.getName(), compliancequest__Completed_On__c = Date.today());
        } catch (Exception e) {
            Database.rollback(sp);
            throw new AuraHandledException(p.Name + ' was not completed: ' + e.getMessage());
        }
        // a signed completion is already in the complaint's CQ activity log (CqComplaintSignable); an unsigned one is logged here
        if (!signed) {
            try {
                Database.insert(new compliancequest__SQX_Complaint_Record_Activity__c(compliancequest__SQX_Complaint__c = complaintId,
                    compliancequest__Activity_Code__c = ACTION, compliancequest__Type_of_Activity__c = 'edit',
                    compliancequest__Comment_Long__c = ('Completed Product History Review ' + p.Name + '.' + (String.isBlank(comment) ? '' : '\nComment: ' + comment)).left(32768),
                    compliancequest__Modified_By__c = (UserInfo.getName() + ' (' + UserInfo.getUserName() + ')').left(255)), AccessLevel.SYSTEM_MODE);
            } catch (Exception e) { /* the log could not be written; the review is complete */ }
        }
        return p.Name;
    }
}
