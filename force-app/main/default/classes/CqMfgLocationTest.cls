@IsTest
private class CqMfgLocationTest {
    @TestSetup static void access() { CqTestAccess.grant(); }   /* fresh orgs: see CqTestAccess */

    static compliancequest__SQX_Complaint__c complaint(String lotNumber) {
        String country;
        for (Schema.PicklistEntry e : compliancequest__SQX_Complaint__c.compliancequest__Country_of_Origin__c.getDescribe().getPicklistValues()) { if (e.isActive()) { country = e.getValue(); break; } }
        compliancequest__SQX_Complaint__c c = new compliancequest__SQX_Complaint__c(compliancequest__Complaint_Title__c = 'Where made',
            compliancequest__Description__c = 'Cracked housing.', compliancequest__Country_of_Origin__c = country,
            compliancequest__Lot_Number__c = lotNumber);
        insert c;
        return c;
    }

    @IsTest
    static void showsWhatTheLotSaysWhenTheComplaintHasNothing() {
        Date d = Date.today().addDays(-90);
        insert new compliancequest__SQX_Lot_Info__c(Name = 'MFG-LOT-1', compliancequest__Manufacturing_Date__c = d);
        compliancequest__SQX_Complaint__c c = complaint('MFG-LOT-1');   // typed only: found by its number

        Test.startTest();
        CqMfgLocation.Made m = CqMfgLocation.load(c.Id);
        System.assertEquals('MFG-LOT-1', m.lotName);
        System.assertEquals(null, m.made, 'nothing on the complaint');
        System.assertEquals(d, m.whenMade, 'no batch, so the lot\'s own date');
        System.assert(m.whenFromLot);
        System.assertEquals(null, m.differs);

        c.compliancequest__Manufacturing_Date__c = d.addDays(-1);   // set elsewhere, not from the triage screen
        update c;
        m = CqMfgLocation.load(c.Id);
        System.assertEquals(d.addDays(-1), m.whenMade, 'the complaint\'s own date comes first');
        System.assert(!m.whenFromLot);
        System.assert(m.differs != null && m.differs.contains('the lot says'), 'a different date is pointed out');
        Test.stopTest();
    }

    @IsTest
    static void showsTheComplaintsManufacturingLocation() {
        compliancequest__SQX_Location__c plant = new compliancequest__SQX_Location__c(Name = 'Z Plant', compliancequest__Location_Type__c = 'Manufacturing');
        insert plant;
        compliancequest__SQX_Complaint__c c = complaint(null);

        Test.startTest();
        CqMfgLocation.Made m = CqMfgLocation.load(c.Id);
        System.assertEquals(null, m.lotName, 'no lot');
        System.assertEquals(null, m.whenMade);
        String f = CqMfgLocation.fieldName();
        if (f == null) {
            System.assert(!m.locationAvailable, 'no Site Scorecard here, so no location');
        } else {
            c.put(f, plant.Id);
            update c;
            m = CqMfgLocation.load(c.Id);
            System.assert(m.locationAvailable);
            System.assertEquals('Z Plant', m.whereName);
            System.assert(!m.whereFromLot);
        }
        Test.stopTest();
    }
}
