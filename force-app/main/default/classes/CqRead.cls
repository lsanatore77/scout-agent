/**
 * CqRead: the shared way every CQ.AI workspace reads records (Lou, 28 Nov).
 *
 * A workspace queries WITH SYSTEM_MODE in its own `with sharing` class, so record sharing still decides which rows come
 * back, and passes the rows here. Fields the running user may not read are removed and come back blank (null), so one
 * hidden field (for example a CQ field a Task Assignee cannot see) never fails the whole page. Rows are returned as the
 * typed list asked for:
 *
 *     for (compliancequest__SQX_Disposition__c d : (List<compliancequest__SQX_Disposition__c>) CqRead.rows([
 *             SELECT Id, Name FROM compliancequest__SQX_Disposition__c WHERE ... WITH SYSTEM_MODE],
 *             List<compliancequest__SQX_Disposition__c>.class)) { ... }
 *
 * Saves are not done here: they stay `as user`, so CQ's own rules and the user's edit rights still apply.
 */
public inherited sharing class CqRead {
    /** The rows with every field the user cannot read removed and left null. */
    public static List<SObject> rows(List<SObject> rows, System.Type listType) {
        if (rows == null || rows.isEmpty()) { return (List<SObject>) listType.newInstance(); }
        // stripInaccessible removes the fields; the JSON round trip makes a removed field read as null instead of throwing
        return (List<SObject>) JSON.deserialize(JSON.serialize(Security.stripInaccessible(AccessType.READABLE, rows).getRecords()), listType);
    }

    /** The first row, or null when there is none (the user cannot see it, or it does not exist). */
    public static SObject first(List<SObject> rows, System.Type listType) {
        List<SObject> out = rows(rows, listType);
        return out.isEmpty() ? null : out[0];
    }
}
