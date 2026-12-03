/**
 * CQ.AI Complaint workspace (board 36, Lou 2 Dec): step 1, Is It a Complaint?
 * Reads the complaint with what was reported, suggests CQ's Resolution and Complaint Type by simple rules from the
 * story, lists the other open records on the same lot, and saves the two choices on the complaint.
 * No reportability step for now (Lou, 2 Dec).
 */
public with sharing class CqComplaintWorkspace {
    public static final List<String> RESOLUTIONS = new List<String>{ 'Complaint', 'Inquiry', 'Feedback', 'Duplicate' };
    public static final List<String> TYPES = new List<String>{ 'Product Quality', 'Adverse Event', 'Customer Dissatisfaction' };

    public class Related {
        @AuraEnabled public Id id; @AuraEnabled public String name; @AuraEnabled public String kind;
        @AuraEnabled public String title; @AuraEnabled public String status;
    }
    public class View {
        @AuraEnabled public Id complaintId; @AuraEnabled public String name; @AuraEnabled public String title;
        @AuraEnabled public String description; @AuraEnabled public Id partId; @AuraEnabled public String partName;
        @AuraEnabled public String partNumber; @AuraEnabled public String lot; @AuraEnabled public Id accountId;
        @AuraEnabled public String accountName; @AuraEnabled public String stage; @AuraEnabled public String status;
        @AuraEnabled public Date awareDate; @AuraEnabled public String owner; @AuraEnabled public String resolution;
        @AuraEnabled public String complaintType; @AuraEnabled public String suggestResolution; @AuraEnabled public String suggestType;
        @AuraEnabled public String suggestWhy; @AuraEnabled public Boolean injury = false; @AuraEnabled public Boolean canWork = false;
        @AuraEnabled public List<Related> related = new List<Related>();
        // step 2: the complaint's Product History Review (CQ creates it when triage is completed)
        @AuraEnabled public Id phrId; @AuraEnabled public String phrName; @AuraEnabled public String phrStatus;
        @AuraEnabled public String phrOwner; @AuraEnabled public Integer phrPending = 0; @AuraEnabled public Integer phrAdded = 0;
        @AuraEnabled public Boolean phrSummary = false; @AuraEnabled public Boolean phrComplete = false;
        @AuraEnabled public String standsOut;
        // step 3: the complaint's investigation
        @AuraEnabled public Id invId; @AuraEnabled public String invName; @AuraEnabled public String invStatus;
    }

    @AuraEnabled
    public static View getView(Id recordId) {
        List<compliancequest__SQX_Complaint__c> rows = [
            SELECT Id, Name, compliancequest__Complaint_Title__c, compliancequest__Description__c, compliancequest__SQX_Part__c,
                compliancequest__SQX_Part__r.Name, compliancequest__SQX_Part__r.compliancequest__Part_Number__c,
                compliancequest__Lot_Number__c, compliancequest__SQX_Account__c, compliancequest__SQX_Account__r.Name,
                compliancequest__Record_Stage__c, compliancequest__Status__c, compliancequest__Aware_Date__c, Owner.Name, OwnerId,
                compliancequest__Resolution__c, compliancequest__Complaint_Record_Type__c
            FROM compliancequest__SQX_Complaint__c WHERE Id = :recordId LIMIT 1];
        if (rows.isEmpty()) { throw new AuraHandledException('This complaint was not found, or you cannot see it.'); }
        compliancequest__SQX_Complaint__c c = rows[0];
        View v = new View();
        v.complaintId = c.Id; v.name = c.Name; v.title = c.compliancequest__Complaint_Title__c;
        v.description = c.compliancequest__Description__c; v.partId = c.compliancequest__SQX_Part__c;
        v.partName = c.compliancequest__SQX_Part__r?.Name; v.partNumber = c.compliancequest__SQX_Part__r?.compliancequest__Part_Number__c;
        v.lot = c.compliancequest__Lot_Number__c; v.accountId = c.compliancequest__SQX_Account__c;
        v.accountName = c.compliancequest__SQX_Account__r?.Name; v.stage = c.compliancequest__Record_Stage__c;
        v.status = c.compliancequest__Status__c; v.awareDate = c.compliancequest__Aware_Date__c; v.owner = c.Owner?.Name;
        v.resolution = c.compliancequest__Resolution__c; v.complaintType = c.compliancequest__Complaint_Record_Type__c;
        v.canWork = (c.OwnerId == UserInfo.getUserId() || CqAccess.isAdmin())
            && c.compliancequest__Status__c != 'Closed' && c.compliancequest__Status__c != 'Void';
        suggest(v, (c.compliancequest__Complaint_Title__c == null ? '' : c.compliancequest__Complaint_Title__c) + ' '
            + (c.compliancequest__Description__c == null ? '' : c.compliancequest__Description__c));
        if (String.isNotBlank(v.lot)) { v.related = related(c.Id, v.lot); }
        history(v);
        return v;
    }

    /** Step 2 and 3 facts: where the Product History Review and the investigation stand. Read only. */
    @TestVisible
    static void history(View v) {
        for (compliancequest__SQX_Product_History_Review__c p : [
                SELECT Id, Name, compliancequest__Status__c, Owner.Name, compliancequest__Pending_PHR_Checklist_Count__c,
                    compliancequest__Product_History_Review_Summary__c
                FROM compliancequest__SQX_Product_History_Review__c
                WHERE compliancequest__SQX_Complaint__c = :v.complaintId ORDER BY CreatedDate DESC LIMIT 1]) {
            v.phrId = p.Id; v.phrName = p.Name; v.phrStatus = p.compliancequest__Status__c; v.phrOwner = p.Owner.Name;
            v.phrPending = p.compliancequest__Pending_PHR_Checklist_Count__c == null ? 0 : Integer.valueOf(p.compliancequest__Pending_PHR_Checklist_Count__c);
            v.phrSummary = String.isNotBlank(p.compliancequest__Product_History_Review_Summary__c);
            v.phrComplete = p.compliancequest__Status__c == 'Completed' || p.compliancequest__Status__c == 'Complete';
            v.phrAdded = [SELECT COUNT() FROM PHR_Lead__c WHERE PHR__c = :p.Id AND Added__c = true];
        }
        if (v.related != null && !v.related.isEmpty()) {
            Related r = v.related[0];
            v.standsOut = 'Lot ' + v.lot + ' already has ' + (r.kind == 'Complaint' ? 'another complaint' : 'a nonconformance') + ' open: '
                + r.name + (String.isBlank(r.title) ? '' : ' (' + r.title + ')') + '.';
        }
        for (compliancequest__SQX_Complaint__c c : [
                SELECT compliancequest__SQX_Primary_Investigation__c, compliancequest__SQX_Primary_Investigation__r.Name,
                    compliancequest__SQX_Primary_Investigation__r.compliancequest__Status__c
                FROM compliancequest__SQX_Complaint__c WHERE Id = :v.complaintId LIMIT 1]) {
            v.invId = c.compliancequest__SQX_Primary_Investigation__c;
            v.invName = c.compliancequest__SQX_Primary_Investigation__r?.Name;
            v.invStatus = c.compliancequest__SQX_Primary_Investigation__r?.compliancequest__Status__c;
        }
    }

    /** CQ.AI Suggests, by rule for now: what the record is, what kind of problem, and why. */
    @TestVisible
    static void suggest(View v, String story) {
        String s = ' ' + story.toLowerCase() + ' ';
        Boolean noInjury = s.contains('no patient injury') || s.contains('no injury') || s.contains('not used on patient')
            || s.contains('no harm') || s.contains('not injured');
        Boolean hurt = !noInjury && (s.contains('injur') || s.contains('harm') || s.contains('death') || s.contains('died')
            || s.contains('hospitali') || s.contains('burn') || s.contains('bleed'));
        Boolean service = s.contains('late delivery') || s.contains('delivered late') || s.contains('wrong item') || s.contains('invoice')
            || s.contains('billing') || s.contains('rude') || s.contains('shipping') || s.contains('backorder');
        Boolean question = s.contains('?') || s.contains('how do ') || s.contains('how to ') || s.contains('can you tell') || s.contains('question');
        Boolean failed = s.contains('fail') || s.contains('did not') || s.contains('didn') || s.contains('not work') || s.contains('broke')
            || s.contains('crack') || s.contains('leak') || s.contains('separat') || s.contains('slow') || s.contains('open on receipt')
            || s.contains('defect') || s.contains('damag') || s.contains('missing') || s.contains('deflat') || s.contains('contamin');
        v.injury = hurt;
        if (hurt) {
            v.suggestResolution = 'Complaint'; v.suggestType = 'Adverse Event';
            v.suggestWhy = 'The report says someone was hurt, so it is a complaint about an adverse event.';
        } else if (failed) {
            v.suggestResolution = 'Complaint'; v.suggestType = 'Product Quality';
            v.suggestWhy = 'The device did not perform as intended' + (noInjury ? '; no one was hurt.' : '.');
        } else if (service) {
            v.suggestResolution = 'Complaint'; v.suggestType = 'Customer Dissatisfaction';
            v.suggestWhy = 'The report is about delivery or service, not the device working.';
        } else if (question) {
            v.suggestResolution = 'Inquiry'; v.suggestType = null;
            v.suggestWhy = 'The report asks a question and describes no problem with the product.';
        } else {
            v.suggestResolution = null; v.suggestType = null;
            v.suggestWhy = 'The report does not say clearly what went wrong. Read it and decide.';
        }
    }

    static List<Related> related(Id complaintId, String lot) {
        List<Related> out = new List<Related>();
        for (compliancequest__SQX_Nonconformance__c n : [
                SELECT Id, Name, compliancequest__NC_Title__c, compliancequest__Status__c FROM compliancequest__SQX_Nonconformance__c
                WHERE compliancequest__Lot_Number__c = :lot AND compliancequest__Status__c NOT IN ('Closed', 'Void')
                ORDER BY CreatedDate DESC LIMIT 5]) {
            Related r = new Related(); r.id = n.Id; r.name = n.Name; r.kind = 'Nonconformance';
            r.title = n.compliancequest__NC_Title__c; r.status = n.compliancequest__Status__c; out.add(r);
        }
        for (compliancequest__SQX_Complaint__c c : [
                SELECT Id, Name, compliancequest__Complaint_Title__c, compliancequest__Status__c FROM compliancequest__SQX_Complaint__c
                WHERE compliancequest__Lot_Number__c = :lot AND Id != :complaintId AND compliancequest__Status__c NOT IN ('Closed', 'Void')
                ORDER BY CreatedDate DESC LIMIT 5]) {
            Related r = new Related(); r.id = c.Id; r.name = c.Name; r.kind = 'Complaint';
            r.title = c.compliancequest__Complaint_Title__c; r.status = c.compliancequest__Status__c; out.add(r);
        }
        return out;
    }

    /** Saves step 1: CQ's Resolution and Complaint Type on the complaint. */
    @AuraEnabled
    public static View saveDecision(Id recordId, String resolution, String complaintType) {
        if (!RESOLUTIONS.contains(resolution)) { throw new AuraHandledException('Choose what this record is.'); }
        if (resolution == 'Complaint' && !TYPES.contains(complaintType)) { throw new AuraHandledException('Choose what kind of problem it is.'); }
        View now = getView(recordId);
        if (!now.canWork) { throw new AuraHandledException('Only the complaint\'s owner, or an administrator, can decide this.'); }
        compliancequest__SQX_Complaint__c c = new compliancequest__SQX_Complaint__c(Id = recordId,
            compliancequest__Resolution__c = resolution,
            compliancequest__Complaint_Record_Type__c = resolution == 'Complaint' ? complaintType : null);
        try {
            update c;
        } catch (DmlException e) {
            throw new AuraHandledException('CQ did not save it: ' + e.getDmlMessage(0));
        }
        return getView(recordId);
    }
}
