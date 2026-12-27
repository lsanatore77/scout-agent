/**
 * CqMfgLocation: where and when a complaint's product was made, shown in triage (Lou, 26 Dec 2026). Read only.
 *
 * Both should already be set; a complaint user only sees them and never enters them (Lou, 26 Dec 2026).
 * - Where: the complaint's Manufacturing Location (Manufacturing_Location__c, a lookup to CQ Location). The field belongs
 *   to the CQ.AI Site Scorecard package, so CQ.AI Workspaces reads it by name and shows it only when the scorecard is
 *   installed. Workspaces still installs on its own.
 * - When: CQ's Manufactured Date on the complaint (compliancequest__Manufacturing_Date__c).
 * When the complaint has neither, the lot says: the complaint's lot (its lookup, or else the one lot with the typed lot
 * number and part) leads to its batch record (cqext__CQEBR_Batch__c), which has the CQ Location and the manufactured date
 * (the lot's own manufacturing date when the batch has none). Where the complaint and the lot disagree, it says so.
 */
public with sharing class CqMfgLocation {
    public class Made {
        @AuraEnabled public Boolean locationAvailable = false;   // the Site Scorecard is installed and the user can see the field
        // on the complaint
        @AuraEnabled public String location;                     // CQ Location Id
        @AuraEnabled public String locationName;
        @AuraEnabled public Date made;
        // what the lot says
        @AuraEnabled public String lotName;
        @AuraEnabled public String batchName;
        @AuraEnabled public String lotLocation;
        @AuraEnabled public String lotLocationName;
        @AuraEnabled public Date lotMade;                         // the batch's manufactured date, else the lot's
        // what to show: the complaint's, else the lot's
        @AuraEnabled public String whereName;
        @AuraEnabled public Boolean whereFromLot = false;
        @AuraEnabled public Date whenMade;
        @AuraEnabled public Boolean whenFromLot = false;
        @AuraEnabled public String differs;                       // where the complaint and the lot disagree
    }

    static final String DATE_FIELD = 'compliancequest__Manufacturing_Date__c';

    static String ns() {
        List<String> parts = String.valueOf(CqMfgLocation.class).split('\\.');
        return parts.size() > 1 ? parts[0].toLowerCase() + '__' : '';
    }

    /** The complaint's Manufacturing Location field name, or null when the Site Scorecard is not installed or not visible. */
    public static String fieldName() {
        Map<String, Schema.SObjectField> fs = Schema.SObjectType.compliancequest__SQX_Complaint__c.fields.getMap();
        for (String n : new List<String>{ ns() + 'manufacturing_location__c', 'manufacturing_location__c' }) {
            if (fs.containsKey(n)) {
                Schema.DescribeFieldResult d = fs.get(n).getDescribe();
                return d.isAccessible() ? d.getName() : null;
            }
        }
        return null;
    }

    @AuraEnabled
    public static Made load(Id complaintId) {
        Made m = new Made();
        String f = fieldName();
        String rel = f == null ? null : f.removeEnd('__c') + '__r';
        String soql = 'SELECT Id, ' + DATE_FIELD + ', compliancequest__SQX_Lot_Info__c, compliancequest__Lot_Number__c, compliancequest__SQX_Part__c'
            + (f == null ? '' : ', ' + f + ', ' + rel + '.Name') + ' FROM compliancequest__SQX_Complaint__c WHERE Id = :complaintId';
        SObject c = Database.query(soql);
        m.made = (Date) c.get(DATE_FIELD);
        if (f != null) {
            m.locationAvailable = true;
            Object v = c.get(f);
            m.location = v == null ? null : String.valueOf(v);
            SObject loc = c.getSObject(rel);
            m.locationName = loc == null ? null : (String) loc.get('Name');
        }
        fromLot(m, (Id) c.get('compliancequest__SQX_Lot_Info__c'), (String) c.get('compliancequest__Lot_Number__c'),
                (Id) c.get('compliancequest__SQX_Part__c'), f != null);
        settle(m);
        return m;
    }

    /** What the lot says: the complaint's lot, or the one lot with its typed number (and part, when set). */
    static void fromLot(Made m, Id lotId, String lotNumber, Id partId, Boolean withLocation) {
        List<compliancequest__SQX_Lot_Info__c> lots;
        if (lotId != null) {
            lots = [SELECT Name, compliancequest__Manufacturing_Date__c, Batch__r.Name, Batch__r.cqext__Manufactured_Date__c,
                           Batch__r.cqext__CQEBR_Location__c, Batch__r.cqext__CQEBR_Location__r.Name
                    FROM compliancequest__SQX_Lot_Info__c WHERE Id = :lotId];
        } else if (String.isNotBlank(lotNumber)) {
            String q = 'SELECT Name, compliancequest__Manufacturing_Date__c, Batch__r.Name, Batch__r.cqext__Manufactured_Date__c, '
                + 'Batch__r.cqext__CQEBR_Location__c, Batch__r.cqext__CQEBR_Location__r.Name FROM compliancequest__SQX_Lot_Info__c '
                + 'WHERE Name = :lotNumber' + (partId == null ? '' : ' AND Part__c = :partId') + ' LIMIT 2';
            lots = Database.query(q);
            if (lots.size() != 1) { return; }   // none, or not sure which
        } else {
            return;
        }
        if (lots.isEmpty()) { return; }
        compliancequest__SQX_Lot_Info__c l = lots[0];
        m.lotName = l.Name;
        m.batchName = l.Batch__r?.Name;
        m.lotMade = l.Batch__r?.cqext__Manufactured_Date__c != null ? l.Batch__r.cqext__Manufactured_Date__c : l.compliancequest__Manufacturing_Date__c;
        if (withLocation && l.Batch__r?.cqext__CQEBR_Location__c != null) {
            m.lotLocation = String.valueOf(l.Batch__r.cqext__CQEBR_Location__c);
            m.lotLocationName = l.Batch__r.cqext__CQEBR_Location__r?.Name;
        }
    }

    /** What to show (the complaint's, else the lot's), and where the two disagree. */
    static void settle(Made m) {
        if (m.location != null) { m.whereName = m.locationName; }
        else if (m.lotLocation != null) { m.whereName = m.lotLocationName; m.whereFromLot = true; }
        if (m.made != null) { m.whenMade = m.made; }
        else if (m.lotMade != null) { m.whenMade = m.lotMade; m.whenFromLot = true; }
        List<String> diff = new List<String>();
        if (m.location != null && m.lotLocation != null && m.location != m.lotLocation) {
            diff.add('The complaint says ' + m.locationName + '; the lot says ' + m.lotLocationName + '.');
        }
        if (m.made != null && m.lotMade != null && m.made != m.lotMade) {
            diff.add('The complaint says it was made ' + fmt(m.made) + '; the lot says ' + fmt(m.lotMade) + '.');
        }
        m.differs = diff.isEmpty() ? null : String.join(diff, ' ');
    }

    static String fmt(Date d) { return Datetime.newInstance(d, Time.newInstance(12, 0, 0, 0)).format('MMM d, yyyy'); }
}
