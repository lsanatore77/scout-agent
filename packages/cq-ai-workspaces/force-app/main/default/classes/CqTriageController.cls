/**
 * CqTriageController: data for the purpose-built triage step on a Nonconformance.
 * Reads CQ's own NC fields, adds CQ.AI suggestions from related records, and saves the
 * Field Action Review decision. Suggestions are rules over CQ data; a person always decides.
 */
public with sharing class CqTriageController {
    public static final Integer REPEAT_DAYS = 90;

    public class Fact {
        @AuraEnabled public String k; @AuraEnabled public String v; @AuraEnabled public Boolean warn;
        public Fact(String k, String v, Boolean warn) { this.k = k; this.v = v; this.warn = warn; }
    }
    public class Card {
        @AuraEnabled public String id; @AuraEnabled public String title; @AuraEnabled public String headline;
        @AuraEnabled public String why; @AuraEnabled public String flag; @AuraEnabled public Boolean isSuggestion;
        @AuraEnabled public List<Fact> facts = new List<Fact>();
    }
    public class FieldAction {
        @AuraEnabled public String status;          // null, 'Not Needed', 'Sent for Review'
        @AuraEnabled public String reason; @AuraEnabled public String setBy; @AuraEnabled public Datetime setOn;
        @AuraEnabled public String suggestion;      // 'Not Needed' or 'Send for Review'
        @AuraEnabled public String suggestionWhy;
        // the Field Action Review that Send for Review created, and where it has got to
        @AuraEnabled public Id reviewId; @AuraEnabled public String reviewName; @AuraEnabled public String reviewStatus;
        @AuraEnabled public String reviewOutcome; @AuraEnabled public Id faId; @AuraEnabled public String faName;
        /** Off (the default, Lou 29 Nov): the card is greyed out until Field Action Settings > Field Action Review in Triage is on. */
        @AuraEnabled public Boolean enabled = false;
    }
    public static Boolean reviewOn() {
        Field_Action_Settings__c s = Field_Action_Settings__c.getOrgDefaults();
        return s != null && s.NC_Field_Action_Review_On__c == true;
    }
    public class Glance {
        @AuraEnabled public String name; @AuraEnabled public String title; @AuraEnabled public String description;
        @AuraEnabled public String partName; @AuraEnabled public String partNumber; @AuraEnabled public String lot;
        @AuraEnabled public Decimal lotQuantity; @AuraEnabled public Decimal defectiveQuantity; @AuraEnabled public Date occurred;
        @AuraEnabled public String status; @AuraEnabled public String triageResult;
        // record header
        @AuraEnabled public Id partId; @AuraEnabled public String ncType; @AuraEnabled public String severity; @AuraEnabled public String owner;
        @AuraEnabled public List<Card> cards = new List<Card>();
        @AuraEnabled public FieldAction fieldAction;
        @AuraEnabled public List<String> gaps = new List<String>();
    }

    @AuraEnabled
    public static Glance getGlance(Id recordId) {
        compliancequest__SQX_Nonconformance__c nc = load(recordId);
        Glance g = new Glance();
        g.name = nc.Name; g.title = nc.compliancequest__NC_Title__c; g.description = CqRichText.toText(nc.compliancequest__Description_RT__c, nc.compliancequest__Description__c);
        g.partName = nc.compliancequest__SQX_Part__r?.Name; g.partNumber = nc.compliancequest__SQX_Part__r?.compliancequest__Part_Number__c;
        g.lot = nc.compliancequest__Lot_Number__c; g.lotQuantity = nc.compliancequest__Lot_Quantity__c;
        g.defectiveQuantity = nc.compliancequest__Defective_Quantity__c; g.occurred = nc.compliancequest__Occurrence_Date__c;
        g.status = nc.compliancequest__Status__c; g.triageResult = nc.compliancequest__Triage_Result__c;
        g.partId = nc.compliancequest__SQX_Part__c; g.severity = nc.compliancequest__Severity__c; g.owner = nc.Owner?.Name;
        List<String> tp = new List<String>();
        if (nc.compliancequest__Type__c != null) { tp.add(nc.compliancequest__Type__c); }
        if (nc.compliancequest__Type_Of_Issue__c != null) { tp.add(nc.compliancequest__Type_Of_Issue__c); }
        g.ncType = tp.isEmpty() ? null : String.join(tp, ' · ');

        // Related records on the same part
        List<compliancequest__SQX_Nonconformance__c> others = new List<compliancequest__SQX_Nonconformance__c>();
        List<compliancequest__SQX_Complaint__c> complaints = new List<compliancequest__SQX_Complaint__c>();
        if (nc.compliancequest__SQX_Part__c != null) {
            Date since = Date.today().addDays(-REPEAT_DAYS);
            others = ((List<compliancequest__SQX_Nonconformance__c>) CqRead.rows([SELECT Id, Name, compliancequest__Lot_Number__c, compliancequest__Status__c, CreatedDate
                      FROM compliancequest__SQX_Nonconformance__c
                      WHERE compliancequest__SQX_Part__c = :nc.compliancequest__SQX_Part__c AND Id != :nc.Id AND CreatedDate >= :since
                      WITH SYSTEM_MODE ORDER BY CreatedDate DESC LIMIT 200], List<compliancequest__SQX_Nonconformance__c>.class));
            complaints = ((List<compliancequest__SQX_Complaint__c>) CqRead.rows([SELECT Id, Name, compliancequest__Lot_Number__c FROM compliancequest__SQX_Complaint__c
                          WHERE compliancequest__SQX_Part__c = :nc.compliancequest__SQX_Part__c WITH SYSTEM_MODE ORDER BY CreatedDate DESC LIMIT 200], List<compliancequest__SQX_Complaint__c>.class));
        }
        Integer sameLot = 0;
        for (compliancequest__SQX_Nonconformance__c o : others) {
            if (g.lot != null && o.compliancequest__Lot_Number__c == g.lot) { sameLot++; }
        }
        List<String> lotComplaints = new List<String>();
        for (compliancequest__SQX_Complaint__c c : complaints) {
            if (g.lot != null && c.compliancequest__Lot_Number__c == g.lot) { lotComplaints.add(c.Name); }
        }

        // 1. Risk: CQ's Severity x Probability, with both inputs suggested by CqTriageRisk
        CqTriageRisk.Risk rr = CqTriageRisk.getRisk(recordId);
        Card risk = new Card(); risk.id = 'risk'; risk.title = 'Risk'; risk.isSuggestion = true;
        risk.headline = rr.level;
        risk.why = rr.escaped ? rr.escapedWhy + '.' : 'Score ' + rr.score + ' of 25. ' + rr.likelihoodWhy + '.';
        risk.facts.add(new Fact('Severity', CqTriageRisk.SEV[rr.severity - 1] + ' · ' + rr.severityWhy, rr.severityAssumed));
        risk.facts.add(new Fact('Likelihood', CqTriageRisk.LIK[rr.likelihood - 1] + ' · ' + rr.likelihoodWhy, rr.likelihood >= 3));
        risk.facts.add(new Fact('Same lot', sameLot + ' other NC(s) on lot ' + (g.lot == null ? '(none)' : g.lot), sameLot > 0));
        risk.facts.add(new Fact('Complaints', complaints.size() + ' on this part, ' + lotComplaints.size() + ' on this lot', !lotComplaints.isEmpty()));
        if (rr.severityAssumed) { g.gaps.add('Severity is assumed Moderate: nothing on the NC, its failure code or the part sets it.'); }
        g.cards.add(risk);

        // 2. Containment: counts the CQ containment records on this NC (CQ's own Has Containment box lags behind them)
        List<compliancequest__SQX_Containment__c> cons = ((List<compliancequest__SQX_Containment__c>) CqRead.rows([
            SELECT Name, compliancequest__Status__c, compliancequest__Is_Complete__c FROM compliancequest__SQX_Containment__c
            WHERE compliancequest__SQX_Nonconformance__c = :nc.Id AND compliancequest__Status__c != 'Void' WITH SYSTEM_MODE ORDER BY CreatedDate LIMIT 50], List<compliancequest__SQX_Containment__c>.class));
        Integer openCons = 0; List<String> conLabels = new List<String>();
        for (compliancequest__SQX_Containment__c c : cons) {
            conLabels.add(c.Name + ' (' + c.compliancequest__Status__c + ')');
            if (c.compliancequest__Is_Complete__c != true) { openCons++; }
        }
        Card cont = new Card(); cont.id = 'cont'; cont.title = 'Containment';
        Boolean contained = nc.compliancequest__Has_Containment__c == true || !cons.isEmpty();
        Boolean allDone = contained && openCons == 0;
        cont.isSuggestion = !contained;
        cont.headline = allDone ? 'Contained' : contained ? 'Containment raised' : g.lot == null ? 'No lot recorded' : 'Hold lot ' + g.lot;
        cont.why = (g.lotQuantity == null ? 'Quantity not recorded' : g.lotQuantity.format() + ' in the lot')
            + (allDone ? ', containment complete.' : contained ? ', ' + openCons + ' containment(s) not yet complete.' : ', no containment recorded.');
        cont.flag = contained ? null : 'No containment on this NC yet.';
        cont.facts.add(new Fact('Lot', g.lot == null ? 'Not set' : g.lot, g.lot == null));
        cont.facts.add(new Fact('Quantity', g.lotQuantity == null ? 'Not set' : g.lotQuantity.format(), g.lotQuantity == null));
        cont.facts.add(new Fact('Containment', !cons.isEmpty() ? String.join(conLabels, ', ') : contained ? 'Recorded in CQ' : 'None recorded', !contained));
        cont.facts.add(new Fact('Hold status', 'Not known (no ERP connection)', true));
        g.gaps.add('No ERP or MES connection: lot hold status, stock location and shipped quantities are not known.');
        g.cards.add(cont);

        // 3. Disposition
        Card disp = new Card(); disp.id = 'disp'; disp.title = 'Disposition'; disp.isSuggestion = false;
        disp.headline = 'Your decision'; disp.why = 'Decided after triage.';
        disp.facts.add(new Fact('Quantity', g.lotQuantity == null ? 'Not set' : g.lotQuantity.format() + ' in lot ' + g.lot, false));
        disp.facts.add(new Fact('Defective', g.defectiveQuantity == null ? 'Not set' : g.defectiveQuantity.format(), g.defectiveQuantity == null));
        if (g.defectiveQuantity == null) { g.gaps.add('Defective quantity is not set on the NC.'); }
        g.cards.add(disp);

        // 4. Investigate: every NC gets its own investigation; related ones can be linked for research (CqTriageLinks)
        CqTriageLinks.Links lk = CqTriageLinks.getLinks(recordId);
        Integer sugLinks = 0; Integer linkedN = 0; String firstSug;
        for (CqTriageLinks.Inv v : lk.items) {
            if (v.linked) { linkedN++; } else if (v.suggested) { sugLinks++; if (firstSug == null) { firstSug = v.name; } }
        }
        Card inv = new Card(); inv.id = 'inv'; inv.title = 'Investigate'; inv.isSuggestion = sugLinks > 0;
        inv.headline = lk.ownName != null ? lk.ownName : 'Required';
        inv.why = sugLinks > 0 ? 'Link ' + firstSug + (sugLinks > 1 ? ' and ' + (sugLinks - 1) + ' more' : '') + ' for research.'
            : linkedN > 0 ? linkedN + ' related investigation(s) linked for research.' : 'No related investigations to link.';
        inv.facts.add(new Fact('This NC', lk.ownName != null ? lk.ownName : 'Its own investigation is not started', lk.ownName == null));
        inv.facts.add(new Fact('Linked for research', String.valueOf(linkedN), false));
        inv.facts.add(new Fact('Other NCs', others.size() + ' on this part in ' + REPEAT_DAYS + ' days', false));
        g.cards.add(inv);

        // Field Action Review
        FieldAction fa = new FieldAction();
        fa.enabled = reviewOn();
        fa.status = nc.Field_Action_Review__c; fa.reason = nc.Field_Action_Review_Reason__c;
        fa.setBy = nc.Field_Action_Review_By__r?.Name; fa.setOn = nc.Field_Action_Review_On__c;
        if (!lotComplaints.isEmpty()) {
            fa.suggestion = 'Send for Review';
            fa.suggestionWhy = 'Lot ' + g.lot + ' has reached customers: ' + String.join(lotComplaints, ', ') + ' reported on the same lot.';
        } else if (g.lot == null) {
            fa.suggestion = 'Not Needed';
            fa.suggestionWhy = 'No lot is recorded on this NC, so complaints and shipments can\'t be matched to it: add the lot to see whether any of it reached customers.';
        } else {
            // the lot's shipments, from Lot Shipment: product in the field is worth a review even before anyone complains
            List<CqLotShipments.Consignee> sent = CqLotShipments.customers(new Set<String>{ g.lot });
            Decimal units = 0;
            for (CqLotShipments.Consignee k : sent) { units += k.units == null ? 0 : k.units; }
            if (!sent.isEmpty()) {
                fa.suggestion = 'Send for Review';
                fa.suggestionWhy = 'No complaints yet, but lot ' + g.lot + ' shipped to ' + sent.size() + ' customer' + (sent.size() == 1 ? '' : 's')
                    + ' (' + units.intValue() + ' unit' + (units == 1 ? '' : 's') + '), so product from it is in the field.';
            } else {
                fa.suggestion = 'Not Needed';
                fa.suggestionWhy = 'No complaints on lot ' + g.lot + ', and no shipments are recorded for it.';
            }
        }
        // Field Actions has its own permission set (Lou, 28 Nov): someone without it triages without the review link
        List<Field_Action_Review__c> revs = !Schema.sObjectType.Field_Action_Review__c.isAccessible() ? new List<Field_Action_Review__c>() : ((List<Field_Action_Review__c>) CqRead.rows([
            SELECT Id, Name, Status__c, Outcome__c, Field_Action__c, Field_Action__r.Name
            FROM Field_Action_Review__c WHERE Nonconformance__c = :nc.Id WITH SYSTEM_MODE ORDER BY CreatedDate DESC LIMIT 1], List<Field_Action_Review__c>.class));
        if (!revs.isEmpty()) {
            fa.reviewId = revs[0].Id; fa.reviewName = revs[0].Name; fa.reviewStatus = revs[0].Status__c; fa.reviewOutcome = revs[0].Outcome__c;
            fa.faId = revs[0].Field_Action__c; fa.faName = revs[0].Field_Action__r?.Name;
        }
        g.fieldAction = fa;
        return g;
    }

    @AuraEnabled
    public static FieldAction setFieldAction(Id recordId, String decision, String reason) {
        if (decision != null && decision != 'Not Needed' && decision != 'Sent for Review') { throw new AuraHandledException('Unknown decision: ' + decision); }
        if (decision == 'Sent for Review' && String.isBlank(reason)) { throw new AuraHandledException('A reason is required to send for review.'); }
        if (!reviewOn()) { throw new AuraHandledException('Field Action Review is turned off in triage.'); }
        compliancequest__SQX_Nonconformance__c nc = new compliancequest__SQX_Nonconformance__c(Id = recordId);
        nc.Field_Action_Review__c = decision;
        nc.Field_Action_Review_Reason__c = decision == 'Sent for Review' ? reason : null;
        nc.Field_Action_Review_By__c = decision == null ? null : UserInfo.getUserId();
        nc.Field_Action_Review_On__c = decision == null ? null : Datetime.now();
        update as user nc;

        // Send for Review opens a Field Action Review for this NC. Any other choice withdraws one that is still open.
        // The review is the Field Actions module's own record: the triager may have no access to it (Test Chicago, 29 Nov:
        // 'sObject type Field_Action_Review__c is not supported'), so it is read and written in system mode once the NC
        // itself has been saved as the user above.
        List<Field_Action_Review__c> open = [SELECT Id FROM Field_Action_Review__c
                                             WHERE Nonconformance__c = :recordId AND Status__c IN ('New', 'In Review') WITH SYSTEM_MODE];
        if (decision == 'Sent for Review') {
            if (open.isEmpty()) {
                compliancequest__SQX_Nonconformance__c src = [
                    SELECT Name, compliancequest__NC_Title__c, compliancequest__SQX_Part__c, compliancequest__Lot_Number__c,
                           compliancequest__Defective_Quantity__c, Triage_Risk__c
                    FROM compliancequest__SQX_Nonconformance__c WHERE Id = :recordId WITH SYSTEM_MODE];
                insert as system new Field_Action_Review__c(
                    Title__c = ('Review: ' + src.Name + (src.compliancequest__NC_Title__c == null ? '' : ' ' + src.compliancequest__NC_Title__c)).left(255),
                    Status__c = 'New', Nonconformance__c = recordId, Reason_for_Review__c = reason,
                    Requested_By__c = UserInfo.getUserId(), Requested_On__c = Datetime.now(), Due_Date__c = Date.today().addDays(5),
                    Part__c = src.compliancequest__SQX_Part__c, Lot_Number__c = src.compliancequest__Lot_Number__c,
                    Quantity_Affected__c = src.compliancequest__Defective_Quantity__c, Risk_Level__c = src.Triage_Risk__c);
            } else {
                open[0].Reason_for_Review__c = reason;
                update as system open[0];
            }
        } else if (!open.isEmpty()) {
            for (Field_Action_Review__c r : open) { r.Status__c = 'Withdrawn'; r.Outcome_Rationale__c = 'Withdrawn from the nonconformance before a decision.'; }
            update as system open;
        }
        return getGlance(recordId).fieldAction;
    }

    /** Whether the running user can triage this NC now, and if not, what the page tells them (Lou, 28 Nov). */
    public class Access {
        @AuraEnabled public Boolean canWork = false;   // owns it, or CQ has shared it with them to edit; never while a queue owns it
        @AuraEnabled public Boolean canTake = false;   // it waits in one of their triage queues and they can own NCs
        @AuraEnabled public String name; @AuraEnabled public String owner;
        @AuraEnabled public Boolean inQueue = false;   // a queue owns it
    }

    /** Someone with the NC Triage set triages an NC they can edit; a queue's NC is taken first (Take Ownership). */
    @AuraEnabled
    public static Access getAccess(Id recordId) {
        compliancequest__SQX_Nonconformance__c nc = ((List<compliancequest__SQX_Nonconformance__c>) CqRead.rows([SELECT Id, Name, OwnerId, Owner.Name, compliancequest__Record_Stage__c
                                                     FROM compliancequest__SQX_Nonconformance__c WHERE Id = :recordId WITH SYSTEM_MODE], List<compliancequest__SQX_Nonconformance__c>.class))[0];
        Access a = new Access();
        a.name = nc.Name; a.owner = nc.Owner?.Name;
        Id me = UserInfo.getUserId();
        a.inQueue = !String.valueOf(nc.OwnerId).startsWith('005');
        if (a.inQueue) {
            a.canTake = nc.compliancequest__Record_Stage__c == 'Triage' && CqTriageInbox.myQueues().containsKey(nc.OwnerId) && CqTriageInbox.canOwn(me);
            return a;
        }
        if (nc.OwnerId == me) { a.canWork = true; return a; }
        // dynamic, as elsewhere: UserRecordAccess does not compile here
        for (SObject r : Database.query('SELECT RecordId, HasEditAccess FROM UserRecordAccess WHERE UserId = :me AND RecordId = :recordId')) {
            a.canWork = (Boolean) r.get('HasEditAccess');
        }
        return a;
    }

    private static compliancequest__SQX_Nonconformance__c load(Id recordId) {
        return ((List<compliancequest__SQX_Nonconformance__c>) CqRead.rows([SELECT Id, Name, compliancequest__NC_Title__c, compliancequest__Description__c, compliancequest__Description_RT__c, compliancequest__Status__c, compliancequest__Triage_Result__c,
                       compliancequest__Defect_Severity__c, compliancequest__Severity__c, compliancequest__Reoccurring__c,
                       compliancequest__Lot_Number__c, compliancequest__Lot_Quantity__c, compliancequest__Defective_Quantity__c, compliancequest__Occurrence_Date__c,
                       compliancequest__Has_Containment__c, compliancequest__SQX_Investigation__c, compliancequest__SQX_Investigation__r.Name,
                       compliancequest__SQX_Part__c, compliancequest__SQX_Part__r.Name, compliancequest__SQX_Part__r.compliancequest__Part_Number__c,
                       Field_Action_Review__c, Field_Action_Review_Reason__c, Field_Action_Review_By__r.Name, Field_Action_Review_On__c,
                       compliancequest__Type__c, compliancequest__Type_Of_Issue__c, Owner.Name
                FROM compliancequest__SQX_Nonconformance__c WHERE Id = :recordId WITH SYSTEM_MODE], List<compliancequest__SQX_Nonconformance__c>.class))[0];
    }
}
