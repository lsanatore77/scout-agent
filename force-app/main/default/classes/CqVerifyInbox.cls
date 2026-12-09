/**
 * Waiting for Your Verification (Lou, 8 Dec 2026): the steps you verify, on the complaints you own that CQ has moved to
 * Verification (every step complete). One row per step that is complete and not yet verified, oldest complete first.
 * Shown on Quality Home (the Verify Complaint tab, where Verify and Send Back work on the row) and in the Inbox (Waiting for
 * Verification). Verified means what the complaint's Verification page counts (CqComplaintSteps): the newest 'verifystep'
 * or 'sendbackstep' row in the complaint's Record Activity naming the step, a 'verifystep' row meaning verified.
 */
public with sharing class CqVerifyInbox {
    public class Item {
        @AuraEnabled public Id id;              // the step
        @AuraEnabled public String step;        // its name: Investigation, Product History Review, FDA
        @AuraEnabled public String kind;        // Investigation, Product History Review, Decision Tree
        @AuraEnabled public String recordName;  // INV-, PHR-
        @AuraEnabled public Integer stepNo;
        @AuraEnabled public String assignee;
        @AuraEnabled public Date completedOn;
        @AuraEnabled public Id complaintId;
        @AuraEnabled public String complaintName;
        @AuraEnabled public String title;
        @AuraEnabled public String part;
    }

    @AuraEnabled
    public static List<Item> mine() {
        Map<Id, compliancequest__SQX_Complaint__c> cs = new Map<Id, compliancequest__SQX_Complaint__c>([
            SELECT Id, Name, compliancequest__Complaint_Title__c, compliancequest__SQX_Part__r.Name
            FROM compliancequest__SQX_Complaint__c
            WHERE OwnerId = :UserInfo.getUserId() AND compliancequest__Record_Stage__c = 'Verification'
                AND compliancequest__Status__c NOT IN ('Closed', 'Void')
            ORDER BY CreatedDate LIMIT 200]);
        List<Item> out = new List<Item>();
        if (cs.isEmpty()) { return out; }

        // the newest verify or send-back row for each step
        Map<String, String> last = new Map<String, String>();
        for (compliancequest__SQX_Complaint_Record_Activity__c a : [SELECT compliancequest__Activity_Code__c, compliancequest__Comment__c
                FROM compliancequest__SQX_Complaint_Record_Activity__c
                WHERE compliancequest__SQX_Complaint__c IN :cs.keySet()
                    AND compliancequest__Activity_Code__c IN (:CqComplaintSteps.VERIFY, :CqComplaintSteps.SEND_BACK)
                    AND compliancequest__Comment__c LIKE 'Step %'
                WITH SYSTEM_MODE ORDER BY CreatedDate ASC, Id ASC]) {
            last.put(a.compliancequest__Comment__c.trim(), a.compliancequest__Activity_Code__c);
        }

        for (compliancequest__SQX_Complaint_Task__c s : [SELECT Id, Name, compliancequest__SQX_Complaint__c, compliancequest__Task_Type__c,
                    compliancequest__Step__c, compliancequest__Completion_Date__c, compliancequest__User_Queue_Name__c, compliancequest__SQX_User__r.Name,
                    compliancequest__SQX_Product_History_Review__r.Name, compliancequest__SQX_Investigation__r.Name,
                    compliancequest__SQX_Regulatory_Report__r.Name
                FROM compliancequest__SQX_Complaint_Task__c
                WHERE compliancequest__SQX_Complaint__c IN :cs.keySet() AND compliancequest__Status__c = 'Complete'
                ORDER BY compliancequest__Completion_Date__c, compliancequest__Step__c, Name]) {
            if (last.get('Step ' + s.Id) == CqComplaintSteps.VERIFY) { continue; }
            compliancequest__SQX_Complaint__c c = cs.get(s.compliancequest__SQX_Complaint__c);
            Item i = new Item();
            i.id = s.Id; i.step = s.Name;
            i.kind = s.compliancequest__Task_Type__c == null ? null : s.compliancequest__Task_Type__c.replace('_', ' ');
            i.recordName = s.compliancequest__SQX_Product_History_Review__r?.Name;
            if (i.recordName == null) { i.recordName = s.compliancequest__SQX_Investigation__r?.Name; }
            if (i.recordName == null) { i.recordName = s.compliancequest__SQX_Regulatory_Report__r?.Name; }
            i.stepNo = s.compliancequest__Step__c == null ? null : s.compliancequest__Step__c.intValue();
            i.assignee = String.isNotBlank(s.compliancequest__User_Queue_Name__c) ? s.compliancequest__User_Queue_Name__c : s.compliancequest__SQX_User__r?.Name;
            i.completedOn = s.compliancequest__Completion_Date__c;
            i.complaintId = c.Id; i.complaintName = c.Name;
            i.title = c.compliancequest__Complaint_Title__c; i.part = c.compliancequest__SQX_Part__r?.Name;
            out.add(i);
        }
        return out;
    }
}
