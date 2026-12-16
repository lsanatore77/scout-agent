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
    public class Dup {
        @AuraEnabled public Id id; @AuraEnabled public String name; @AuraEnabled public String line;
        @AuraEnabled public String status; @AuraEnabled public Boolean fromCq = false; @AuraEnabled public Boolean sameLot = false;
        @AuraEnabled public Boolean samePart = false; @AuraEnabled public Integer score = 0;
        // the table's columns (Possible Duplicates); line stays for the pickers
        @AuraEnabled public String title; @AuraEnabled public String customer; @AuraEnabled public String part;
        @AuraEnabled public String lot; @AuraEnabled public Date aware; @AuraEnabled public String partName;
    }
    /** Field Action Review on the complaint, as on an NC: CQ.AI suggests, the person decides. Saved as soon as it is chosen. */
    public class FieldAction {
        @AuraEnabled public String status;          // null, 'Not Needed', 'Sent for Review'
        @AuraEnabled public String reason; @AuraEnabled public String setBy; @AuraEnabled public Datetime setOn;
        @AuraEnabled public String suggestion; @AuraEnabled public String suggestionWhy;
        @AuraEnabled public Id reviewId; @AuraEnabled public String reviewName; @AuraEnabled public String reviewStatus;
        @AuraEnabled public String reviewOutcome; @AuraEnabled public Id faId; @AuraEnabled public String faName;
        @AuraEnabled public Boolean enabled = false;   // off until Field Action Settings > Field Action Review in Triage is on
    }
    public class View {
        @AuraEnabled public FieldAction fa = new FieldAction();
        @AuraEnabled public Id complaintId; @AuraEnabled public String name; @AuraEnabled public String title;
        @AuraEnabled public String description; @AuraEnabled public Id partId; @AuraEnabled public String partName;
        @AuraEnabled public String partNumber; @AuraEnabled public String lot; @AuraEnabled public Id accountId;
        @AuraEnabled public String accountName; @AuraEnabled public String stage; @AuraEnabled public String status;
        @AuraEnabled public Date awareDate; @AuraEnabled public String owner; @AuraEnabled public String resolution;
        @AuraEnabled public String complaintType; @AuraEnabled public String suggestResolution; @AuraEnabled public String suggestType;
        @AuraEnabled public String suggestWhy; @AuraEnabled public Boolean injury = false; @AuraEnabled public Boolean canWork = false;
        @AuraEnabled public List<Related> related = new List<Related>();
        // step 1: possible duplicates, and the complaint it was marked a duplicate of
        @AuraEnabled public List<Dup> dups = new List<Dup>();
        @AuraEnabled public Id parentId; @AuraEnabled public String parentName;
        // step 2: the complaint's Product History Review (CQ creates it when triage is completed)
        @AuraEnabled public Id phrId; @AuraEnabled public String phrName; @AuraEnabled public String phrStatus;
        @AuraEnabled public String phrOwner; @AuraEnabled public Integer phrPending = 0; @AuraEnabled public Integer phrAdded = 0;
        @AuraEnabled public Boolean phrSummary = false; @AuraEnabled public Boolean phrComplete = false;
        @AuraEnabled public String standsOut;
        // step 3: the complaint's investigation
        @AuraEnabled public Id invId; @AuraEnabled public String invName; @AuraEnabled public String invStatus;
        @AuraEnabled public String invOwner; @AuraEnabled public String invConclusion; @AuraEnabled public Integer invCauses = 0;
        @AuraEnabled public Integer invPlans = 0; @AuraEnabled public Boolean invComplete = false;
        @AuraEnabled public String invTaskStatus; @AuraEnabled public Integer invCount = 0;
    }

    @AuraEnabled
    public static View getView(Id recordId) {
        List<compliancequest__SQX_Complaint__c> rows = [
            SELECT Id, Name, compliancequest__Complaint_Title__c, compliancequest__Description__c, compliancequest__SQX_Part__c,
                compliancequest__SQX_Part__r.Name, compliancequest__SQX_Part__r.compliancequest__Part_Number__c,
                compliancequest__Lot_Number__c, compliancequest__SQX_Account__c, compliancequest__SQX_Account__r.Name,
                compliancequest__Record_Stage__c, compliancequest__Status__c, compliancequest__Aware_Date__c, Owner.Name, OwnerId,
                compliancequest__Resolution__c, compliancequest__Complaint_Record_Type__c,
                compliancequest__SQX_Parent_Complaint__c, compliancequest__SQX_Parent_Complaint__r.Name,
                Field_Action_Review__c, Field_Action_Review_Reason__c, Field_Action_Review_By__r.Name, Field_Action_Review_On__c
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
        v.parentId = c.compliancequest__SQX_Parent_Complaint__c; v.parentName = c.compliancequest__SQX_Parent_Complaint__r?.Name;
        v.canWork = (c.OwnerId == UserInfo.getUserId() || CqAccess.isAdmin())
            && c.compliancequest__Status__c != 'Closed' && c.compliancequest__Status__c != 'Void';
        suggest(v, (c.compliancequest__Complaint_Title__c == null ? '' : c.compliancequest__Complaint_Title__c) + ' '
            + (c.compliancequest__Description__c == null ? '' : c.compliancequest__Description__c));
        if (String.isNotBlank(v.lot)) { v.related = related(c.Id, v.lot); }
        v.dups = findDups(c, 5);
        history(v);
        v.fa = fieldAction(c, v);
        return v;
    }

    /** Field Action Review: CQ.AI's suggestion, the decision saved on the complaint, and the review it opened. Same shape as the NC's. */
    @TestVisible
    static FieldAction fieldAction(compliancequest__SQX_Complaint__c c, View v) {
        FieldAction fa = new FieldAction();
        fa.enabled = CqTriageController.reviewOn();
        fa.status = c.Field_Action_Review__c; fa.reason = c.Field_Action_Review_Reason__c;
        fa.setBy = c.Field_Action_Review_By__r?.Name; fa.setOn = c.Field_Action_Review_On__c;
        Integer sameLot = 0;
        for (Related r : v.related) { if (r.kind == 'Complaint') { sameLot++; } }
        if (v.complaintType == 'Adverse Event' || v.injury) {
            fa.suggestion = 'Send for Review';
            fa.suggestionWhy = 'Someone was hurt or could have been, and the product is with a customer.';
        } else if (sameLot > 0) {
            fa.suggestion = 'Send for Review';
            fa.suggestionWhy = 'Lot ' + v.lot + ' has another complaint open (' + sameLot + '), so the same product has reached more than one customer.';
        } else if (String.isBlank(v.lot)) {
            fa.suggestion = 'Not Needed';
            fa.suggestionWhy = 'No lot is recorded, so shipments can\'t be matched to this complaint: add the lot to see how far it reached.';
        } else {
            List<CqLotShipments.Consignee> sent = CqLotShipments.customers(new Set<String>{ v.lot });
            if (sent.size() > 1) {
                fa.suggestion = 'Send for Review';
                fa.suggestionWhy = 'Lot ' + v.lot + ' shipped to ' + sent.size() + ' customers, so product from it is in the field beyond this complaint.';
            } else {
                fa.suggestion = 'Not Needed';
                fa.suggestionWhy = 'No other complaint on lot ' + v.lot + ', and it did not ship to more than one customer.';
            }
        }
        if (Schema.sObjectType.Field_Action_Review__c.isAccessible()) {
            for (Field_Action_Review__c r : [SELECT Id, Name, Status__c, Outcome__c, Field_Action__c, Field_Action__r.Name
                                             FROM Field_Action_Review__c WHERE Complaint__c = :c.Id WITH SYSTEM_MODE ORDER BY CreatedDate DESC LIMIT 1]) {
                fa.reviewId = r.Id; fa.reviewName = r.Name; fa.reviewStatus = r.Status__c; fa.reviewOutcome = r.Outcome__c;
                fa.faId = r.Field_Action__c; fa.faName = r.Field_Action__r?.Name;
            }
        }
        return fa;
    }

    /** Saves the Field Action Review choice. Send for Review opens a review for this complaint; Not Needed withdraws one still open. */
    @AuraEnabled
    public static View setFieldAction(Id recordId, String decision, String reason) {
        if (decision != null && decision != 'Not Needed' && decision != 'Sent for Review') { throw new AuraHandledException('Unknown decision: ' + decision); }
        if (decision == 'Sent for Review' && String.isBlank(reason)) { throw new AuraHandledException('A reason is required to send for review.'); }
        if (!CqTriageController.reviewOn()) { throw new AuraHandledException('Field Action Review is turned off in triage.'); }
        View now = getView(recordId);
        if (!now.canWork) { throw new AuraHandledException('Only the complaint\'s owner, or an administrator, can decide this.'); }
        try {
            update new compliancequest__SQX_Complaint__c(Id = recordId, Field_Action_Review__c = decision,
                Field_Action_Review_Reason__c = decision == 'Sent for Review' ? reason : null,
                Field_Action_Review_By__c = decision == null ? null : UserInfo.getUserId(),
                Field_Action_Review_On__c = decision == null ? null : Datetime.now());
        } catch (DmlException e) {
            throw new AuraHandledException('CQ did not save it: ' + e.getDmlMessage(0));
        }
        // the review is the Field Actions module's own record: read and written in system mode, as on the NC
        List<Field_Action_Review__c> open = [SELECT Id FROM Field_Action_Review__c WHERE Complaint__c = :recordId AND Status__c IN ('New', 'In Review') WITH SYSTEM_MODE];
        if (decision == 'Sent for Review') {
            if (open.isEmpty()) {
                insert as system new Field_Action_Review__c(
                    Title__c = ('Review: ' + now.name + (String.isBlank(now.title) ? '' : ' ' + now.title)).left(255),
                    Status__c = 'New', Complaint__c = recordId, Reason_for_Review__c = reason,
                    Requested_By__c = UserInfo.getUserId(), Requested_On__c = Datetime.now(), Due_Date__c = Date.today().addDays(5),
                    Part__c = now.partId, Lot_Number__c = now.lot);
            } else {
                open[0].Reason_for_Review__c = reason;
                update as system open[0];
            }
        } else if (!open.isEmpty()) {
            for (Field_Action_Review__c r : open) { r.Status__c = 'Withdrawn'; r.Outcome_Rationale__c = 'Withdrawn from the complaint before a decision.'; }
            update as system open;
        }
        return getView(recordId);
    }


    /** Possible duplicates: CQ's similar-records service first, then our own search of part, lot, customer and wording. */
    @TestVisible
    static List<Dup> findDups(compliancequest__SQX_Complaint__c c, Integer maxRows) {
        Set<Id> cqIds = new Set<Id>();
        try {
            cqext.CQSS_Generalized_Search_Index_Retrieval.CQSS_Search_Input i = new cqext.CQSS_Generalized_Search_Index_Retrieval.CQSS_Search_Input();
            i.objectApiName = 'compliancequest__SQX_Complaint__c'; i.recordId = c.Id;
            i.searchTextList = new List<String>{ (c.compliancequest__Complaint_Title__c == null ? '' : c.compliancequest__Complaint_Title__c) };
            List<cqext.CQSS_Generalized_Search_Index_Retrieval.CQSS_Search_Response> rs =
                cqext.CQSS_Generalized_Search_Index_Retrieval.getSearchIndexResults(new List<cqext.CQSS_Generalized_Search_Index_Retrieval.CQSS_Search_Input>{ i });
            if (rs != null) { for (cqext.CQSS_Generalized_Search_Index_Retrieval.CQSS_Search_Response r : rs) { if (r != null && r.ids != null) { for (String x : r.ids) { try { cqIds.add((Id) x); } catch (Exception e) { } } } } }
        } catch (Exception e) { /* CQ's service is not set up here: our own search still runs */ }
        cqIds.remove(c.Id);
        Set<String> words = new Set<String>();
        for (String w : ((c.compliancequest__Complaint_Title__c == null ? '' : c.compliancequest__Complaint_Title__c).toLowerCase().split('[^a-z0-9]+'))) { if (w.length() > 3) { words.add(w); } }
        String lot = c.compliancequest__Lot_Number__c; Id part = c.compliancequest__SQX_Part__c; Id acct = c.compliancequest__SQX_Account__c;
        List<Dup> out = new List<Dup>();
        for (compliancequest__SQX_Complaint__c o : [
                SELECT Id, Name, compliancequest__Complaint_Title__c, compliancequest__Status__c, compliancequest__Lot_Number__c,
                    compliancequest__SQX_Part__c, compliancequest__SQX_Part__r.Name, compliancequest__SQX_Part__r.compliancequest__Part_Number__c,
                    compliancequest__SQX_Account__c, compliancequest__SQX_Account__r.Name, compliancequest__Aware_Date__c
                FROM compliancequest__SQX_Complaint__c
                WHERE Id != :c.Id AND compliancequest__Status__c != 'Void'
                    AND (Id IN :cqIds OR (compliancequest__Lot_Number__c != null AND compliancequest__Lot_Number__c = :lot)
                        OR (compliancequest__SQX_Part__c != null AND compliancequest__SQX_Part__c = :part))
                ORDER BY CreatedDate DESC LIMIT 50]) {
            Dup d = new Dup(); d.id = o.Id; d.name = o.Name; d.status = o.compliancequest__Status__c;
            d.fromCq = cqIds.contains(o.Id);
            d.sameLot = lot != null && o.compliancequest__Lot_Number__c == lot;
            d.samePart = part != null && o.compliancequest__SQX_Part__c == part;
            Integer hit = 0;
            for (String w : words) { if ((o.compliancequest__Complaint_Title__c == null ? '' : o.compliancequest__Complaint_Title__c).toLowerCase().contains(w)) { hit++; } }
            d.score = (d.fromCq ? 5 : 0) + (d.sameLot ? 3 : 0) + (d.samePart ? 2 : 0) + (acct != null && o.compliancequest__SQX_Account__c == acct ? 1 : 0) + hit;
            List<String> bits = new List<String>();
            if (o.compliancequest__SQX_Account__r != null) { bits.add(o.compliancequest__SQX_Account__r.Name); }
            if (o.compliancequest__SQX_Part__r != null) { bits.add(o.compliancequest__SQX_Part__r.Name); }
            if (String.isNotBlank(o.compliancequest__Lot_Number__c)) { bits.add('Lot ' + o.compliancequest__Lot_Number__c); }
            if (o.compliancequest__Aware_Date__c != null) { bits.add(o.compliancequest__Aware_Date__c.format()); }
            d.line = String.join(bits, ' · ') + (String.isBlank(o.compliancequest__Complaint_Title__c) ? '' : ' — ' + o.compliancequest__Complaint_Title__c);
            d.title = o.compliancequest__Complaint_Title__c;
            d.customer = o.compliancequest__SQX_Account__r == null ? null : o.compliancequest__SQX_Account__r.Name;
            // the part number keeps the column narrow, as in the header; the full name shows on hover
            d.partName = o.compliancequest__SQX_Part__r == null ? null : o.compliancequest__SQX_Part__r.Name;
            d.part = o.compliancequest__SQX_Part__r == null ? null
                : (String.isNotBlank(o.compliancequest__SQX_Part__r.compliancequest__Part_Number__c) ? o.compliancequest__SQX_Part__r.compliancequest__Part_Number__c : d.partName);
            d.lot = o.compliancequest__Lot_Number__c; d.aware = o.compliancequest__Aware_Date__c;
            if (d.score >= 3 || d.fromCq) { out.add(d); }
        }
        for (Integer a = 1; a < out.size(); a++) { Dup k = out[a]; Integer b = a - 1; while (b >= 0 && out[b].score < k.score) { out[b + 1] = out[b]; b--; } out[b + 1] = k; }
        while (out.size() > maxRows) { out.remove(out.size() - 1); }
        return out;
    }

    /** The picker's search box: complaints by number or title. */
    @AuraEnabled
    public static List<Dup> searchComplaints(Id recordId, String term) {
        String t = '%' + String.escapeSingleQuotes(String.isBlank(term) ? '' : term.trim()) + '%';
        List<Dup> out = new List<Dup>();
        for (compliancequest__SQX_Complaint__c o : [
                SELECT Id, Name, compliancequest__Complaint_Title__c, compliancequest__Status__c, compliancequest__Lot_Number__c, compliancequest__SQX_Account__r.Name
                FROM compliancequest__SQX_Complaint__c
                WHERE Id != :recordId AND (Name LIKE :t OR compliancequest__Complaint_Title__c LIKE :t OR compliancequest__Lot_Number__c LIKE :t)
                ORDER BY CreatedDate DESC LIMIT 10]) {
            Dup d = new Dup(); d.id = o.Id; d.name = o.Name; d.status = o.compliancequest__Status__c;
            d.line = (o.compliancequest__SQX_Account__r == null ? '' : o.compliancequest__SQX_Account__r.Name + ' · ')
                + (String.isBlank(o.compliancequest__Lot_Number__c) ? '' : 'Lot ' + o.compliancequest__Lot_Number__c + ' · ') + o.compliancequest__Complaint_Title__c;
            out.add(d);
        }
        return out;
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
            v.standsOut = 'On ' + v.name + ': lot ' + v.lot + ' also has ' + (r.kind == 'Complaint' ? 'another complaint' : 'an open quality record') + ', '
                + r.name + (String.isBlank(r.title) ? '' : ' (' + r.title + ')') + '.';
        }
        // the investigation: CQ's Investigation task on the complaint names it; else the complaint's Primary Investigation;
        // else the newest Complaint Investigation linked to the complaint
        for (compliancequest__SQX_Complaint_Task__c t : [
                SELECT Id, compliancequest__Status__c, compliancequest__SQX_Investigation__c FROM compliancequest__SQX_Complaint_Task__c
                WHERE compliancequest__SQX_Complaint__c = :v.complaintId AND compliancequest__Task_Type__c = 'Investigation'
                ORDER BY CreatedDate DESC LIMIT 1]) {
            v.invTaskStatus = t.compliancequest__Status__c; v.invId = t.compliancequest__SQX_Investigation__c;
        }
        if (v.invId == null) {
            for (compliancequest__SQX_Complaint__c c : [
                    SELECT compliancequest__SQX_Primary_Investigation__c FROM compliancequest__SQX_Complaint__c WHERE Id = :v.complaintId LIMIT 1]) {
                v.invId = c.compliancequest__SQX_Primary_Investigation__c;
            }
        }
        Schema.RecordTypeInfo rti = Schema.SObjectType.compliancequest__SQX_Investigation__c.getRecordTypeInfosByDeveloperName().get('Complaint_Investigation');
        Id complaintInvType = rti == null ? null : rti.getRecordTypeId();
        List<compliancequest__SQX_Investigation__c> linked = [
            SELECT Id, Name, compliancequest__Status__c, RecordTypeId FROM compliancequest__SQX_Investigation__c
            WHERE compliancequest__SQX_Complaint__c = :v.complaintId ORDER BY CreatedDate DESC];
        v.invCount = linked.size();
        if (v.invId == null) {
            for (compliancequest__SQX_Investigation__c i : linked) {
                if (complaintInvType != null && i.RecordTypeId == complaintInvType) { v.invId = i.Id; break; }
            }
            if (v.invId == null && !linked.isEmpty()) { v.invId = linked[0].Id; }
        }
        for (compliancequest__SQX_Investigation__c i : linked) {
            if (i.Id == v.invId) { v.invName = i.Name; v.invStatus = i.compliancequest__Status__c; }
        }
        if (v.invId != null && v.invName == null) {
            for (compliancequest__SQX_Investigation__c i : [SELECT Name, compliancequest__Status__c FROM compliancequest__SQX_Investigation__c WHERE Id = :v.invId LIMIT 1]) {
                v.invName = i.Name; v.invStatus = i.compliancequest__Status__c;
            }
        }
        if (v.invId != null) {
            for (compliancequest__SQX_Investigation__c i : [SELECT Owner.Name, compliancequest__Conclusion__c, compliancequest__Status__c
                                                            FROM compliancequest__SQX_Investigation__c WHERE Id = :v.invId LIMIT 1]) {
                v.invOwner = i.Owner.Name; v.invConclusion = i.compliancequest__Conclusion__c;
                v.invComplete = i.compliancequest__Status__c == 'Completed';
            }
            v.invCauses = [SELECT COUNT() FROM compliancequest__SQX_Root_Cause__c WHERE compliancequest__SQX_Investigation__c = :v.invId];
            v.invPlans = [SELECT COUNT() FROM compliancequest__SQX_Action_Plan__c WHERE compliancequest__SQX_Investigation__c = :v.invId];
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
            Related r = new Related(); r.id = n.Id; r.name = n.Name; r.kind = 'Quality record';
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
    public static View saveDecision(Id recordId, String resolution, String complaintType, Id duplicateOf) {
        if (!RESOLUTIONS.contains(resolution)) { throw new AuraHandledException('Choose what this record is.'); }
        if (resolution == 'Complaint' && !TYPES.contains(complaintType)) { throw new AuraHandledException('Choose what kind of problem it is.'); }
        if (resolution == 'Duplicate' && (duplicateOf == null || duplicateOf == recordId)) { throw new AuraHandledException('Choose which complaint this is a duplicate of.'); }
        View now = getView(recordId);
        if (!now.canWork) { throw new AuraHandledException('Only the complaint\'s owner, or an administrator, can decide this.'); }
        compliancequest__SQX_Complaint__c c = new compliancequest__SQX_Complaint__c(Id = recordId,
            compliancequest__Resolution__c = resolution,
            compliancequest__Complaint_Record_Type__c = resolution == 'Complaint' ? complaintType : null,
            compliancequest__SQX_Parent_Complaint__c = resolution == 'Duplicate' ? duplicateOf : null);
        try {
            update c;
        } catch (DmlException e) {
            throw new AuraHandledException('CQ did not save it: ' + e.getDmlMessage(0));
        }
        return getView(recordId);
    }
}
