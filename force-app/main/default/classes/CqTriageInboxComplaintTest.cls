@IsTest
private class CqTriageInboxComplaintTest {
    // the complaints in the Inbox (Lou, 7 Dec 2026): My Records by CQ stage, Waiting for Triage from complaint queues
    static compliancequest__SQX_Complaint__c complaint() {
        String country;
        for (Schema.PicklistEntry e : compliancequest__SQX_Complaint__c.compliancequest__Country_of_Origin__c.getDescribe().getPicklistValues()) { if (e.isActive()) { country = e.getValue(); break; } }
        compliancequest__SQX_Complaint__c c = new compliancequest__SQX_Complaint__c(compliancequest__Complaint_Title__c = 'Inbox complaint',
            compliancequest__Description__c = 'Cracked connector.', compliancequest__Country_of_Origin__c = country);
        insert c;
        return c;
    }

    @IsTest
    static void myComplaintsAreGroupedByStage() {
        compliancequest__SQX_Complaint__c c = complaint();
        String stage = [SELECT compliancequest__Record_Stage__c FROM compliancequest__SQX_Complaint__c WHERE Id = :c.Id].compliancequest__Record_Stage__c;
        CqTriageInbox.Row r;
        for (CqTriageInbox.Row x : CqTriageInbox.load().mine) { if (x.id == c.Id) { r = x; } }
        System.assertNotEquals(null, r, 'the owner sees the complaint');
        System.assert(r.complaint);
        System.assertEquals(stage, r.stage, 'grouped by its CQ stage');
        System.assertNotEquals(null, r.status);
        System.assertNotEquals(null, r.primary);
        System.assertEquals('Product History Review', CqTriageInbox.stepKind('Product_History_Review'));
        CqTriageInbox.Row a = new CqTriageInbox.Row(); a.complaint = true; a.stage = 'Triage';
        CqTriageInbox.Row b = new CqTriageInbox.Row(); b.complaint = true; b.stage = 'Closure Review';
        System.assert(CqTriageInbox.order(a) < CqTriageInbox.order(b), 'CQ order');
    }

    @IsTest
    static void complaintQueuesAndTaking() {
        compliancequest__SQX_Complaint__c c = complaint();
        CqTriageInbox.complaintQueuesOverride = new Set<Id>();
        System.assert(CqTriageInbox.myComplaintQueues().isEmpty());
        System.assert(CqTriageInbox.waitingComplaints(new Map<Id, String>()).isEmpty());
        CqTriageInbox.Taken t = CqTriageInbox.takeComplaint(c.Id);
        System.assert(t.ok, 'a complaint you own is already yours');
        try { CqTriageInbox.takeComplaint(null); System.assert(false); } catch (AuraHandledException e) { System.assert(true); }
        List<QueueSobject> qs = [SELECT QueueId FROM QueueSobject WHERE SobjectType = 'compliancequest__SQX_Complaint__c' LIMIT 1];
        if (!qs.isEmpty()) {
            CqTriageInbox.complaintQueuesOverride = new Set<Id>{ qs[0].QueueId };
            System.assertEquals(1, CqTriageInbox.myComplaintQueues().size());
            System.assertNotEquals(null, CqTriageInbox.waitingComplaints(CqTriageInbox.myComplaintQueues()));
        }
    }
}
