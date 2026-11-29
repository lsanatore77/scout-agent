/**
 * Serial numbers on an NC (board 15, Lou 29 Nov 2026).
 *
 * A part marked Serialized is scoped by unit, not by a typed quantity. The ERP says which serial numbers make up each lot
 * (Lot Unit, Lot_Unit__c: a stand-in for the ERP in dev, read only here). On Impact the triager scans, types, pastes or
 * ticks the units that have the problem; they are kept as NC Units (NC_Unit__c) on the NC's lot line, and the lot's
 * quantity on CQ's Impacted Product becomes their count. A serial the ERP does not know for the lot can be added anyway
 * with a reason (Not in the ERP). A unit with a disposition stays.
 *
 * Containment and Disposition work only with these units.
 */
public with sharing class CqNcUnits {
    public static final Integer MAX_UNITS = 2000;

    public class Unit {
        @AuraEnabled public Id id;                      // the ERP's Lot Unit; null for a unit added that the ERP does not know
        @AuraEnabled public String serial;
        @AuraEnabled public String status;              // In Stock, Shipped... (the ERP)
        @AuraEnabled public String place;               // the location, or the customer it was shipped to
        @AuraEnabled public Boolean picked = false;     // on this NC's lot
        @AuraEnabled public Boolean decided = false;    // has a disposition: it stays
        @AuraEnabled public Boolean notInErp = false;
        @AuraEnabled public String reason;              // why a unit not in the ERP was added
        @AuraEnabled public String otherNc;             // another NC this unit is on
    }
    public class Units {
        @AuraEnabled public String lot;
        @AuraEnabled public Integer total = 0;          // the lot's units in the ERP
        @AuraEnabled public Datetime asOf;              // when the ERP last reported them
        @AuraEnabled public Boolean editable = true;
        @AuraEnabled public Boolean more = false;       // the lot has more units than are listed
        @AuraEnabled public List<Unit> units = new List<Unit>();
    }
    public class Manual { public String serial; public String reason; }

    // ------------------------------------------------------------ Impact: which lots are serialized, and their counts

    /** Marks the serialized lots on Impact with their units, the lot's size in the ERP, and where the units are. */
    public static void annotate(CqTriageImpact.Impact x) {
        Set<Id> parts = new Set<Id>();
        if (x.partId != null) { parts.add(x.partId); }
        for (CqTriageImpact.Lot l : x.lots) { if (l.partId != null) { parts.add(l.partId); } }
        if (parts.isEmpty()) { return; }
        Set<Id> serialized = new Set<Id>();
        for (compliancequest__SQX_Part__c p : [SELECT Id, Serialized__c FROM compliancequest__SQX_Part__c WHERE Id IN :parts WITH SYSTEM_MODE]) {
            if (p.Serialized__c == true) { serialized.add(p.Id); }
        }
        x.serialized = x.partId != null && serialized.contains(x.partId);
        Set<Id> ids = new Set<Id>();
        Set<String> names = new Set<String>();
        for (CqTriageImpact.Lot l : x.lots) {
            l.serialized = l.partId != null && serialized.contains(l.partId);
            if (!l.serialized) { continue; }
            l.units = 0;
            if (l.id != null) { ids.add(l.id); }
            if (String.isNotBlank(l.lot)) { names.add(l.lot.trim()); }
        }
        if (names.isEmpty()) { return; }
        Map<String, Integer> inErp = new Map<String, Integer>();
        for (AggregateResult r : [SELECT Lot_Number__c lot, COUNT(Id) n FROM Lot_Unit__c WHERE Lot_Number__c IN :names
                WITH SYSTEM_MODE GROUP BY Lot_Number__c]) {
            inErp.put(key((String) r.get('lot')), (Integer) r.get('n'));
        }
        Map<Id, Integer> picked = new Map<Id, Integer>();
        Map<Id, Map<String, Integer>> placesBy = new Map<Id, Map<String, Integer>>();
        if (!ids.isEmpty()) {
            for (NC_Unit__c u : [SELECT Impacted_Lot__c, Lot_Unit__r.Status__c FROM NC_Unit__c WHERE Impacted_Lot__c IN :ids WITH SYSTEM_MODE]) {
                picked.put(u.Impacted_Lot__c, (picked.containsKey(u.Impacted_Lot__c) ? picked.get(u.Impacted_Lot__c) : 0) + 1);
                if (u.Lot_Unit__r == null || String.isBlank(u.Lot_Unit__r.Status__c)) { continue; }
                if (!placesBy.containsKey(u.Impacted_Lot__c)) { placesBy.put(u.Impacted_Lot__c, new Map<String, Integer>()); }
                Map<String, Integer> m = placesBy.get(u.Impacted_Lot__c);
                m.put(u.Lot_Unit__r.Status__c, (m.containsKey(u.Lot_Unit__r.Status__c) ? m.get(u.Lot_Unit__r.Status__c) : 0) + 1);
            }
        }
        for (CqTriageImpact.Lot l : x.lots) {
            if (!l.serialized) { continue; }
            l.lotUnits = inErp.containsKey(key(l.lot)) ? inErp.get(key(l.lot)) : 0;
            if (l.id == null) { continue; }
            l.units = picked.containsKey(l.id) ? picked.get(l.id) : 0;
            Map<String, Integer> m = placesBy.get(l.id);
            if (m == null || m.isEmpty()) { continue; }
            l.whereFrom = 'ERP';
            if (m.size() == 1) { l.whereIs = new List<String>(m.keySet())[0]; l.whereSplit = null; continue; }
            List<String> parts2 = new List<String>();
            for (String s : CqTriageImpact.PLACES) { if (m.containsKey(s)) { parts2.add(s + ' ' + m.get(s)); } }
            for (String s : m.keySet()) { if (!CqTriageImpact.PLACES.contains(s)) { parts2.add(s + ' ' + m.get(s)); } }
            l.whereIs = 'Mixed';
            l.whereSplit = String.join(parts2, ' · ');
        }
    }

    // ------------------------------------------------------------ the units pop-up

    /** The lot's units from the ERP, with the ones on this NC ticked; units added that the ERP does not know come first. */
    @AuraEnabled
    public static Units getUnits(Id recordId, Id impactedId, String lot) {
        compliancequest__SQX_Nonconformance__c nc = ncOf(recordId);
        Units out = new Units();
        out.lot = impactedId == null ? (lot == null ? null : lot.trim()) : lotOf(recordId, impactedId).compliancequest__Lot_Number__c;
        if (String.isBlank(out.lot)) { throw new AuraHandledException('Enter the lot number.'); }
        out.editable = !CqNcLots.LOCKED.contains(nc.compliancequest__Record_Stage__c);
        String lotName = out.lot;

        Map<Id, NC_Unit__c> mine = new Map<Id, NC_Unit__c>();
        List<NC_Unit__c> manual = new List<NC_Unit__c>();
        if (impactedId != null) {
            for (NC_Unit__c u : [SELECT Id, Lot_Unit__c, Serial_Number__c, Disposition__c, Not_In_ERP_Reason__c FROM NC_Unit__c
                    WHERE Impacted_Lot__c = :impactedId WITH SYSTEM_MODE ORDER BY Serial_Number__c]) {
                if (u.Lot_Unit__c != null) { mine.put(u.Lot_Unit__c, u); } else { manual.add(u); }
            }
        }
        for (NC_Unit__c u : manual) {
            Unit x = new Unit();
            x.serial = u.Serial_Number__c; x.picked = true; x.notInErp = true; x.reason = u.Not_In_ERP_Reason__c;
            x.decided = u.Disposition__c != null;
            out.units.add(x);
        }
        out.total = [SELECT COUNT() FROM Lot_Unit__c WHERE Lot_Number__c = :lotName WITH SYSTEM_MODE];
        List<Lot_Unit__c> erp = [SELECT Id, Name, Status__c, Location__r.Name, Customer__r.Name, As_Of__c FROM Lot_Unit__c
            WHERE Lot_Number__c = :lotName WITH SYSTEM_MODE ORDER BY Name LIMIT :MAX_UNITS];
        out.more = out.total > erp.size();
        Set<Id> erpIds = new Set<Id>();
        for (Lot_Unit__c u : erp) { erpIds.add(u.Id); }
        // a picked unit beyond the list still shows
        Set<Id> missing = new Set<Id>(mine.keySet());
        missing.removeAll(erpIds);
        if (!missing.isEmpty()) {
            erp.addAll([SELECT Id, Name, Status__c, Location__r.Name, Customer__r.Name, As_Of__c FROM Lot_Unit__c WHERE Id IN :missing WITH SYSTEM_MODE]);
            erpIds.addAll(missing);
        }
        Map<Id, String> elsewhere = new Map<Id, String>();
        for (NC_Unit__c u : [SELECT Lot_Unit__c, Nonconformance__r.Name FROM NC_Unit__c WHERE Lot_Unit__c IN :erpIds
                AND Nonconformance__c != :recordId WITH SYSTEM_MODE]) {
            if (u.Nonconformance__r != null && !elsewhere.containsKey(u.Lot_Unit__c)) { elsewhere.put(u.Lot_Unit__c, u.Nonconformance__r.Name); }
        }
        for (Lot_Unit__c u : erp) {
            Unit x = new Unit();
            x.id = u.Id; x.serial = u.Name; x.status = u.Status__c;
            x.place = u.Customer__r != null ? u.Customer__r.Name : (u.Location__r != null ? u.Location__r.Name : null);
            x.picked = mine.containsKey(u.Id);
            x.decided = x.picked && mine.get(u.Id).Disposition__c != null;
            x.otherNc = elsewhere.get(u.Id);
            if (u.As_Of__c != null && (out.asOf == null || u.As_Of__c > out.asOf)) { out.asOf = u.As_Of__c; }
            out.units.add(x);
        }
        return out;
    }

    /** The lot the ERP has a serial number in, or null when the ERP does not know it. */
    @AuraEnabled
    public static String findSerial(String serial) {
        if (String.isBlank(serial)) { return null; }
        String s = serial.trim();
        List<Lot_Unit__c> u = [SELECT Lot_Number__c FROM Lot_Unit__c WHERE Name = :s WITH SYSTEM_MODE LIMIT 1];
        return u.isEmpty() ? null : u[0].Lot_Number__c;
    }

    /**
     * Saves the units on one lot: the ERP units ticked (lotUnitIds) and the ones added that the ERP does not know
     * (manualJson: [{serial, reason}]). A lot not stored yet (impactedId null) is stored with them. The lot's quantity on
     * CQ's Impacted Product becomes the count. Returns the lot line's Id.
     */
    @AuraEnabled
    public static Id saveUnits(Id recordId, Id impactedId, String lot, List<Id> lotUnitIds, String manualJson) {
        compliancequest__SQX_Nonconformance__c nc = ncOf(recordId);
        CqTriageImpact.requireEdit(nc);
        Set<Id> want = new Set<Id>();
        if (lotUnitIds != null) { for (Id i : lotUnitIds) { if (i != null) { want.add(i); } } }
        Map<String, Manual> manual = new Map<String, Manual>();
        if (String.isNotBlank(manualJson)) {
            for (Manual m : (List<Manual>) JSON.deserialize(manualJson, List<Manual>.class)) {
                if (m == null || String.isBlank(m.serial)) { continue; }
                if (String.isBlank(m.reason)) { throw new AuraHandledException('Say why ' + m.serial.trim() + ' is added when the ERP does not have it.'); }
                manual.put(key(m.serial), m);
            }
        }
        Integer count = want.size() + manual.size();
        if (count == 0) { throw new AuraHandledException('Pick at least one unit.'); }

        String lotName = impactedId == null ? (lot == null ? null : lot.trim()) : lotOf(recordId, impactedId).compliancequest__Lot_Number__c;
        if (String.isBlank(lotName)) { throw new AuraHandledException('Enter the lot number.'); }
        Map<Id, Lot_Unit__c> erp = new Map<Id, Lot_Unit__c>([SELECT Id, Name, Lot_Number__c FROM Lot_Unit__c WHERE Id IN :want WITH SYSTEM_MODE]);
        for (Id i : want) {
            Lot_Unit__c u = erp.get(i);
            if (u == null || !CqNcLots.same(u.Lot_Number__c, lotName)) { throw new AuraHandledException('A picked unit is not in lot ' + lotName + '.'); }
            if (manual.containsKey(key(u.Name))) { manual.remove(key(u.Name)); count--; }   // typed, but the ERP has it after all
        }

        // the lot's quantity first: a lot not stored yet is stored with it, as when a quantity is typed
        impactedId = CqTriageImpact.saveLot(recordId, impactedId, lotName, count);

        List<NC_Unit__c> drop = new List<NC_Unit__c>(), upd = new List<NC_Unit__c>(), add = new List<NC_Unit__c>();
        Set<Id> haveErp = new Set<Id>();
        Set<String> haveManual = new Set<String>();
        for (NC_Unit__c h : [SELECT Id, Lot_Unit__c, Serial_Number__c, Disposition__c, Not_In_ERP_Reason__c FROM NC_Unit__c
                WHERE Impacted_Lot__c = :impactedId WITH SYSTEM_MODE]) {
            Boolean keep = h.Lot_Unit__c != null ? want.contains(h.Lot_Unit__c) : manual.containsKey(key(h.Serial_Number__c));
            if (!keep) {
                if (h.Disposition__c != null) { throw new AuraHandledException(h.Serial_Number__c + ' has a disposition, so it stays.'); }
                drop.add(h);
                continue;
            }
            if (h.Lot_Unit__c != null) { haveErp.add(h.Lot_Unit__c); continue; }
            haveManual.add(key(h.Serial_Number__c));
            String r = manual.get(key(h.Serial_Number__c)).reason.trim().left(255);
            if (r != h.Not_In_ERP_Reason__c) { upd.add(new NC_Unit__c(Id = h.Id, Not_In_ERP_Reason__c = r)); }
        }
        for (Id i : want) {
            if (!haveErp.contains(i)) {
                add.add(new NC_Unit__c(Nonconformance__c = recordId, Impacted_Lot__c = impactedId, Lot_Unit__c = i, Serial_Number__c = erp.get(i).Name));
            }
        }
        for (String k : manual.keySet()) {
            if (haveManual.contains(k)) { continue; }
            Manual m = manual.get(k);
            add.add(new NC_Unit__c(Nonconformance__c = recordId, Impacted_Lot__c = impactedId, Serial_Number__c = m.serial.trim().left(80),
                Not_In_ERP_Reason__c = m.reason.trim().left(255)));
        }
        // our own records: written in system mode once the checks above pass, so no object permission is needed
        if (!drop.isEmpty()) { delete as system drop; }
        if (!upd.isEmpty()) { update as system upd; }
        if (!add.isEmpty()) { insert as system add; }
        return impactedId;
    }

    // ------------------------------------------------------------ helpers

    static compliancequest__SQX_Nonconformance__c ncOf(Id recordId) {
        // a with-sharing read: only an NC the user can see
        List<compliancequest__SQX_Nonconformance__c> rows = [SELECT Id, compliancequest__Record_Stage__c FROM compliancequest__SQX_Nonconformance__c WHERE Id = :recordId];
        if (rows.isEmpty()) { throw new AuraHandledException('This page works on a nonconformance.'); }
        return rows[0];
    }
    static compliancequest__SQX_NC_Impacted_Product__c lotOf(Id recordId, Id impactedId) {
        List<compliancequest__SQX_NC_Impacted_Product__c> ip = [SELECT Id, compliancequest__Lot_Number__c FROM compliancequest__SQX_NC_Impacted_Product__c
            WHERE Id = :impactedId AND compliancequest__SQX_Nonconformance__c = :recordId WITH SYSTEM_MODE];
        if (ip.isEmpty()) { throw new AuraHandledException('That lot is not on this NC.'); }
        return ip[0];
    }
    static String key(String s) { return s == null ? null : s.trim().toUpperCase(); }
}
