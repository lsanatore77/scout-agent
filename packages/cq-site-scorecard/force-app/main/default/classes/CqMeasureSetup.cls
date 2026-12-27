/**
 * CqMeasureSetup: the six Complaint measures for the Site Scorecard (Lou, 21 Dec 2026). loadDefaults() adds the ones
 * that are missing and never changes a measure that is already there, so an admin's changes stay.
 * The first four are from Lou's Measures spreadsheet (Complaint Management); five and six were added for CQ.AI.
 * The scorecard is its own package (Lou, 22 Dec 2026). Measure six reads the Record Quality scores from CQ.AI Workspaces,
 * so it is only added when that object is in the org; the other five need only ComplianceQuest.
 */
public with sharing class CqMeasureSetup {

    static final String COMPLAINT = 'compliancequest__SQX_Complaint__c';
    // Lookups only (Lou, 22 Dec 2026). Where it was made comes from the lot (Lou, 26 Dec 2026): complaint -> lot -> its batch
    // record -> the batch's CQ Location -> Site, so the batch record is the one place it is kept. The lot's Batch__c link is
    // a CQ.AI Workspaces field; without it, the complaint's own Manufacturing Location is used instead.
    static final String VIA_LOT = 'compliancequest__SQX_Lot_Info__r.Batch__r.cqext__CQEBR_Location__r.Quality_Site__c';
    static final String VIA_COMPLAINT_FIELD = 'Manufacturing_Location__r.Quality_Site__c';
    static final String MFG_SITE = siteFromComplaint();
    static final String VIA_COMPLAINT = 'compliancequest__SQX_Complaint__r.' + MFG_SITE;

    /** The path from a complaint to its Site: through the lot's batch when that link exists in this org. */
    @TestVisible
    static String siteFromComplaint() { return lotHasBatch() ? VIA_LOT : VIA_COMPLAINT_FIELD; }

    @TestVisible
    static Boolean lotHasBatch() {
        Map<String, Schema.SObjectField> fs = Schema.SObjectType.compliancequest__SQX_Lot_Info__c.fields.getMap();
        List<String> parts = String.valueOf(CqMeasureSetup.class).split('\\.');
        String ns = parts.size() > 1 ? parts[0].toLowerCase() + '__' : '';
        return fs.containsKey(ns + 'batch__c') || fs.containsKey('batch__c');
    }

    public static List<Quality_Measure__c> defaults() {
        List<Quality_Measure__c> ms = new List<Quality_Measure__c>();
        ms.add(base('Complaint_Count', '# of Complaints', 1, 'Count', 'complaints',
            'Complaints per manufacturing site per month, by aware date. Void complaints are left out.',
            COMPLAINT, 'compliancequest__Aware_Date__c', MFG_SITE, 'compliancequest__Status__c != \'Void\''));
        Quality_Measure__c rate = base('Complaint_Reportable_Rate', '% Reportable', 2, 'Rate', '%',
            'Reportable complaints (CQ\'s Reportable flag) as a percentage of all complaints that month.',
            COMPLAINT, 'compliancequest__Aware_Date__c', MFG_SITE, 'compliancequest__Status__c != \'Void\'');
        rate.Numerator_Filter__c = 'compliancequest__Reportable__c = true';
        ms.add(rate);
        Quality_Measure__c cycle = base('Complaint_Cycle_Time', 'Cycle Time', 3, 'Average Time', 'days',
            'Average days from open to closure, for complaints closed that month.',
            COMPLAINT, 'compliancequest__Close_Date__c', MFG_SITE, 'compliancequest__Status__c != \'Void\'');
        cycle.Start_Field__c = 'compliancequest__Open_Date__c'; cycle.End_Field__c = 'compliancequest__Close_Date__c';
        ms.add(cycle);
        Quality_Measure__c late = base('Complaint_Late_MDR', 'Late MDRs', 4, 'Late Count', 'reports',
            'Regulatory reports due that month that were submitted after the due date, or are past due and not submitted.',
            'compliancequest__SQX_Regulatory_Report__c', 'compliancequest__Due_Date__c', VIA_COMPLAINT, null);
        late.Due_Field__c = 'compliancequest__Due_Date__c'; late.Done_Field__c = 'compliancequest__Submitted_Date__c';
        ms.add(late);
        Quality_Measure__c decide = base('Complaint_Decision_Time', 'Aware to Reportability Decision', 5, 'Average Time', 'days',
            'Average days from the complaint\'s aware date to its first reportability decision tree run.',
            'compliancequest__SQX_Decision_Tree__c', 'compliancequest__Run_Date__c', VIA_COMPLAINT, 'compliancequest__Is_Archived__c = false');
        decide.Start_Field__c = 'compliancequest__SQX_Complaint__r.compliancequest__Aware_Date__c'; decide.End_Field__c = 'compliancequest__Run_Date__c';
        decide.One_Per_Field__c = 'compliancequest__SQX_Complaint__c'; decide.One_Per_Keep__c = 'First';
        ms.add(decide);
        if (!hasRecordQuality()) { return ms; }   // the sixth needs the CQ.AI Workspaces Record Quality scores
        Quality_Measure__c quality = base('Complaint_Record_Quality', 'Average Record Quality', 6, 'Average Value', 'points',
            'Average CQ.AI Record Quality score at triage (the latest score of each complaint). Higher is better.',
            'Quality_Score__c', 'Scored_On__c', 'Complaint__r.' + MFG_SITE, 'Stage__c = \'Triage\' AND Record_Kind__c = \'Complaint\'');
        quality.Value_Field__c = 'Score__c'; quality.Direction__c = 'Higher is better'; quality.Min_SD__c = 2;
        quality.One_Per_Field__c = 'Record_Id__c'; quality.One_Per_Keep__c = 'Latest';
        ms.add(quality);
        return ms;
    }

    /** True when the CQ.AI Workspaces Record Quality object (Quality_Score__c) is in this org. Read by name, so the
     *  scorecard compiles and installs without Workspaces. Both packages use the same namespace. */
    @TestVisible
    static Boolean hasRecordQuality() {
        Map<String, Schema.SObjectType> all = Schema.getGlobalDescribe();
        List<String> parts = String.valueOf(CqMeasureSetup.class).split('\\.');
        String ns = parts.size() > 1 ? parts[0].toLowerCase() + '__' : '';
        return all.containsKey(ns + 'quality_score__c') || all.containsKey('quality_score__c');
    }

    static Quality_Measure__c base(String key, String name, Integer order, String kind, String unit, String description,
                                   String obj, String dateField, String siteField, String filter) {
        return new Quality_Measure__c(Measure_Key__c = key, Name = name, Order__c = order, Kind__c = kind, Unit__c = unit,
            Description__c = description, Solution__c = 'Complaint Management', Active__c = true, Direction__c = 'Higher is worse',
            Model__c = 'Standard Deviation', Weight__c = 50, Lookback_Months__c = 12, Min_History_Months__c = 6, Min_SD__c = 1,
            Source_Object__c = obj, Date_Field__c = dateField, Site_Field__c = siteField, Filter__c = filter);
    }

    /** Adds the default measures that are not there yet. Returns how many it added. */
    public static Integer loadDefaults() {
        Set<String> have = new Set<String>();
        for (Quality_Measure__c m : [SELECT Measure_Key__c FROM Quality_Measure__c]) { have.add(m.Measure_Key__c); }
        List<Quality_Measure__c> add = new List<Quality_Measure__c>();
        for (Quality_Measure__c m : defaults()) { if (!have.contains(m.Measure_Key__c)) { add.add(m); } }
        insert add;
        return add.size();
    }
}
