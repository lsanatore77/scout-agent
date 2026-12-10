public with sharing class DigitalThreadBatchService {
private static final Set<String> CLOSED = new Set<String>{ 'closed', 'complete', 'completed', 'void', 'cancelled', 'canceled', 'rejected' };
private static final Integer DUE_SOON_DAYS = 30;
private static final Integer MAX_BOM_LEVELS = 6;
@AuraEnabled(cacheable=true)
public static Map<String, Object> getBatchReview(String batchId) {
Id bid = toId(batchId);
Map<String, Object> out = new Map<String, Object>();
cqext__CQEBR_Batch__c batch = loadBatch(bid);
out.put('batch', batchInfo(batch));
List<Map<String, Object>> steps = loadSteps(bid);
List<Map<String, Object>> equipment = loadEquipment(bid);
List<Map<String, Object>> documents = loadDocuments(bid, equipment);
List<Map<String, Object>> events = loadQualityEvents(bid);
Integer approved = 0;
for (Map<String, Object> s : steps) {
if ((Boolean) s.get('isApproved')) { approved++; }
}
Integer overdue = 0, dueSoon = 0;
for (Map<String, Object> e : equipment) {
String cs = (String) e.get('calibrationStatus');
if (cs == 'Overdue') { overdue++; }
if (cs == 'Due soon') { dueSoon++; }
}
Integer notEffective = 0;
for (Map<String, Object> d : documents) {
if (!(Boolean) d.get('isEffective')) { notEffective++; }
}
List<Map<String, Object>> blocking = new List<Map<String, Object>>();
for (Map<String, Object> ev : events) {
if ((Boolean) ev.get('isOpen')) { blocking.add(ev); }
}
Map<String, Object> summary = new Map<String, Object>{
'stepsTotal' => steps.size(), 'stepsApproved' => approved,
'equipmentTotal' => equipment.size(), 'equipmentOverdue' => overdue, 'equipmentDueSoon' => dueSoon,
'documentsTotal' => documents.size(), 'documentsNotEffective' => notEffective,
'blockingCount' => blocking.size(),
'releaseReady' => blocking.isEmpty() && overdue == 0 && notEffective == 0 && approved == steps.size() && !steps.isEmpty()
};
out.put('summary', summary);
out.put('steps', steps);
out.put('equipment', equipment);
out.put('documents', documents);
out.put('blocking', blocking);
out.put('events', events);
return out;
}
@AuraEnabled(cacheable=true)
public static Map<String, Object> getTraceChain(String batchId) {
Id bid = toId(batchId);
cqext__CQEBR_Batch__c batch = loadBatch(bid);
Map<String, Object> out = new Map<String, Object>();
out.put('batch', batchInfo(batch));
Id productId = batch.cqext__CQEBR_Part__c;
Map<String, Object> product = new Map<String, Object>{ 'id' => productId };
if (batch.cqext__CQEBR_Part__r != null) {
product.put('partNumber', batch.cqext__CQEBR_Part__r.compliancequest__Part_Number__c);
product.put('name', batch.cqext__CQEBR_Part__r.Name);
}
product.put('revision', batch.cqext__Part_Revision__c);
out.put('product', product);
List<Map<String, Object>> rows = buildGenealogyRows(bid, productId, (String) product.get('partNumber'),
(String) product.get('name'), batch.cqext__Part_Revision__c, batch.cqext__Quantity__c);
out.put('rows', rows);
Integer bomLines = 0, levels = 0, parts = 0, withLot = 0, verified = 0, issues = 0;
String bomRevision;
for (Map<String, Object> r : rows) {
Integer lvl = (Integer) r.get('level');
if (lvl == 0) {
bomRevision = (String) r.get('revision');
continue;
}
bomLines++;
levels = Math.max(levels, lvl);
parts++;
if (String.isNotBlank((String) r.get('lot'))) { withLot++; }
String t = (String) r.get('trace');
if (t == 'Verified') { verified++; } else { issues++; }
}
out.put('bom', new Map<String, Object>{ 'revision' => bomRevision, 'lines' => bomLines, 'levels' => levels });
out.put('parts', new Map<String, Object>{ 'total' => parts, 'withLot' => withLot, 'verified' => verified, 'issues' => issues });
out.put('steps', countApproved(bid));
return out;
}
@AuraEnabled(cacheable=true)
public static Map<String, Object> getGenealogy(String batchId) {
Map<String, Object> chain = getTraceChain(batchId);
chain.put('events', loadQualityEvents(toId(batchId)));
return chain;
}
private static Id toId(String value) {
if (String.isBlank(value)) {
throw new AuraHandledException('No batch selected.');
}
try {
return Id.valueOf(value.trim());
} catch (Exception e) {
List<cqext__CQEBR_Batch__c> byName = [SELECT Id FROM cqext__CQEBR_Batch__c WHERE Name = :value.trim() LIMIT 1];
if (byName.isEmpty()) {
throw new AuraHandledException('Batch not found: ' + value);
}
return byName[0].Id;
}
}
private static cqext__CQEBR_Batch__c loadBatch(Id bid) {
List<cqext__CQEBR_Batch__c> rows = (List<cqext__CQEBR_Batch__c>) strip([
SELECT Id, Name, cqext__Batch_Title__c, cqext__Status__c, cqext__Quantity__c, cqext__Part_Revision__c, CreatedDate,
cqext__CQEBR_Part__c, cqext__CQEBR_Part__r.Name, cqext__CQEBR_Part__r.compliancequest__Part_Number__c,
cqext__CQEBR_Master_Batch__r.Name
FROM cqext__CQEBR_Batch__c WHERE Id = :bid LIMIT 1]);
if (rows.isEmpty()) {
throw new AuraHandledException('Batch not found or not shared with you.');
}
return rows[0];
}
private static Map<String, Object> batchInfo(cqext__CQEBR_Batch__c b) {
return new Map<String, Object>{
'id' => b.Id, 'number' => b.Name, 'title' => b.cqext__Batch_Title__c, 'status' => b.cqext__Status__c,
'quantity' => b.cqext__Quantity__c, 'created' => b.CreatedDate,
'masterBatch' => b.cqext__CQEBR_Master_Batch__r == null ? null : b.cqext__CQEBR_Master_Batch__r.Name,
'partNumber' => b.cqext__CQEBR_Part__r == null ? null : b.cqext__CQEBR_Part__r.compliancequest__Part_Number__c,
'partName' => b.cqext__CQEBR_Part__r == null ? null : b.cqext__CQEBR_Part__r.Name
};
}
private static Map<Id, String> rolesByUser(Id bid) {
Map<Id, String> roles = new Map<Id, String>();
for (cqext__CQEBR_Batch_Approval__c a : (List<cqext__CQEBR_Batch_Approval__c>) strip([
SELECT cqext__SQX_User__c, cqext__SQX_Job_Function__r.Name, cqext__Step__c
FROM cqext__CQEBR_Batch_Approval__c WHERE cqext__CQEBR_Batch__c = :bid ORDER BY cqext__Step__c])) {
if (a.cqext__SQX_User__c != null && a.cqext__SQX_Job_Function__r != null && !roles.containsKey(a.cqext__SQX_User__c)) {
roles.put(a.cqext__SQX_User__c, a.cqext__SQX_Job_Function__r.Name);
}
}
return roles;
}
private static List<Map<String, Object>> loadSteps(Id bid) {
Map<Id, String> roles = rolesByUser(bid);
List<Map<String, Object>> out = new List<Map<String, Object>>();
for (cqext__CQEBR_Batch_Step__c s : (List<cqext__CQEBR_Batch_Step__c>) strip([
SELECT Id, Name, cqext__Step__c, cqext__Status__c, cqext__Review_Action__c, cqext__CQEBR_Process_Step__r.cqext__Title__c,
cqext__CQEBR_Started_By__c, cqext__CQEBR_Started_By__r.Name, cqext__Started_Date__c,
cqext__CQEBR_Completed_By__c, cqext__CQEBR_Completed_By__r.Name, cqext__Completed_Date__c,
cqext__CQEBR_Reviewed_By__c, cqext__CQEBR_Reviewed_By__r.Name, cqext__Reviewed_Date__c
FROM cqext__CQEBR_Batch_Step__c WHERE cqext__CQEBR_Batch__c = :bid ORDER BY cqext__Step__c, Name])) {
List<Map<String, Object>> sigs = new List<Map<String, Object>>();
addSig(sigs, 'Started', s.cqext__CQEBR_Started_By__c, s.cqext__CQEBR_Started_By__r == null ? null : s.cqext__CQEBR_Started_By__r.Name, s.cqext__Started_Date__c, roles);
addSig(sigs, 'Completed', s.cqext__CQEBR_Completed_By__c, s.cqext__CQEBR_Completed_By__r == null ? null : s.cqext__CQEBR_Completed_By__r.Name, s.cqext__Completed_Date__c, roles);
addSig(sigs, 'Reviewed', s.cqext__CQEBR_Reviewed_By__c, s.cqext__CQEBR_Reviewed_By__r == null ? null : s.cqext__CQEBR_Reviewed_By__r.Name, s.cqext__Reviewed_Date__c, roles);
Boolean isApproved = s.cqext__Status__c == 'Complete' && s.cqext__CQEBR_Reviewed_By__c != null;
String title = s.cqext__CQEBR_Process_Step__r == null ? null : s.cqext__CQEBR_Process_Step__r.cqext__Title__c;
out.add(new Map<String, Object>{
'id' => s.Id, 'name' => s.Name, 'step' => s.cqext__Step__c, 'title' => title == null ? 'Step ' + s.cqext__Step__c : title,
'status' => s.cqext__Status__c, 'reviewAction' => s.cqext__Review_Action__c, 'isApproved' => isApproved,
'signatures' => sigs
});
}
return out;
}
private static void addSig(List<Map<String, Object>> sigs, String type, Id userId, String name, Datetime whenSigned, Map<Id, String> roles) {
if (userId == null && whenSigned == null) {
return;
}
sigs.add(new Map<String, Object>{
'key' => type, 'type' => type, 'userId' => userId, 'name' => name,
'role' => userId != null && roles.containsKey(userId) ? roles.get(userId) : 'Not on approval matrix',
'signedOn' => whenSigned
});
}
private static Map<String, Object> countApproved(Id bid) {
Integer total = 0, approved = 0;
for (cqext__CQEBR_Batch_Step__c s : [SELECT cqext__Status__c, cqext__CQEBR_Reviewed_By__c FROM cqext__CQEBR_Batch_Step__c WHERE cqext__CQEBR_Batch__c = :bid]) {
total++;
if (s.cqext__Status__c == 'Complete' && s.cqext__CQEBR_Reviewed_By__c != null) { approved++; }
}
return new Map<String, Object>{ 'total' => total, 'approved' => approved };
}
private static List<Map<String, Object>> loadEquipment(Id bid) {
Map<Id, Map<String, Object>> byEq = new Map<Id, Map<String, Object>>();
Map<Id, Set<String>> usedIn = new Map<Id, Set<String>>();
List<cqext__CQEBR_Batch_Sub_Step__c> subs = (List<cqext__CQEBR_Batch_Sub_Step__c>) strip([
SELECT Id, cqext__Step__c, cqext__Step_Title__c, cqext__CQEBR_Batch_Step__r.cqext__Step__c,
cqext__CQEBR_Machine_Equipment__c, cqext__CQEBR_Measurement_Equipment__c
FROM cqext__CQEBR_Batch_Sub_Step__c WHERE cqext__CQEBR_Batch_Step__r.cqext__CQEBR_Batch__c = :bid]);
Set<Id> eqIds = new Set<Id>();
for (cqext__CQEBR_Batch_Sub_Step__c ss : subs) {
if (ss.cqext__CQEBR_Machine_Equipment__c != null) { eqIds.add(ss.cqext__CQEBR_Machine_Equipment__c); }
if (ss.cqext__CQEBR_Measurement_Equipment__c != null) { eqIds.add(ss.cqext__CQEBR_Measurement_Equipment__c); }
}
if (eqIds.isEmpty()) {
return new List<Map<String, Object>>();
}
Map<Id, compliancequest__SQX_Equipment__c> eqMap = new Map<Id, compliancequest__SQX_Equipment__c>(
(List<compliancequest__SQX_Equipment__c>) strip([
SELECT Id, Name, compliancequest__Equipment_Description__c, compliancequest__Equipment_Status__c,
compliancequest__Requires_Periodic_Calibration__c, compliancequest__Last_Calibration_Date__c,
compliancequest__Next_Calibration_Date__c, compliancequest__SQX_Applicable_Procedure_Rev__c,
compliancequest__SQX_Applicable_Procedure_Rev__r.compliancequest__Document_Number__c,
compliancequest__SQX_Applicable_Procedure_Rev__r.compliancequest__Title__c,
compliancequest__SQX_Applicable_Procedure_Rev__r.compliancequest__Revision__c,
compliancequest__SQX_Applicable_Procedure_Rev__r.compliancequest__Document_Status__c
FROM compliancequest__SQX_Equipment__c WHERE Id IN :eqIds]));
for (cqext__CQEBR_Batch_Sub_Step__c ss : subs) {
String stepLabel = ss.cqext__CQEBR_Batch_Step__r == null ? ss.cqext__Step__c : 'Step ' + String.valueOf(ss.cqext__CQEBR_Batch_Step__r.cqext__Step__c);
for (Id eqId : new List<Id>{ ss.cqext__CQEBR_Machine_Equipment__c, ss.cqext__CQEBR_Measurement_Equipment__c }) {
if (eqId == null || !eqMap.containsKey(eqId)) { continue; }
if (!usedIn.containsKey(eqId)) { usedIn.put(eqId, new Set<String>()); }
usedIn.get(eqId).add(stepLabel + (String.isBlank(ss.cqext__Step_Title__c) ? '' : ' · ' + ss.cqext__Step_Title__c));
if (byEq.containsKey(eqId)) { continue; }
compliancequest__SQX_Equipment__c eq = eqMap.get(eqId);
Boolean requires = String.valueOf(eq.compliancequest__Requires_Periodic_Calibration__c) == 'true';
Date nextDue = eq.compliancequest__Next_Calibration_Date__c;
Integer days = nextDue == null ? null : Date.today().daysBetween(nextDue);
String status = !requires ? 'Not required' : nextDue == null ? 'No record' : days < 0 ? 'Overdue' : days <= DUE_SOON_DAYS ? 'Due soon' : 'Current';
compliancequest__SQX_Controlled_Document__c doc = eq.compliancequest__SQX_Applicable_Procedure_Rev__r;
byEq.put(eqId, new Map<String, Object>{
'id' => eq.Id, 'number' => eq.Name, 'name' => eq.compliancequest__Equipment_Description__c,
'equipmentStatus' => eq.compliancequest__Equipment_Status__c, 'requiresCalibration' => requires,
'lastCalibration' => eq.compliancequest__Last_Calibration_Date__c, 'nextCalibration' => nextDue,
'daysToDue' => days, 'calibrationStatus' => status,
'procedureId' => eq.compliancequest__SQX_Applicable_Procedure_Rev__c,
'procedureNumber' => doc == null ? null : doc.compliancequest__Document_Number__c,
'procedureTitle' => doc == null ? null : doc.compliancequest__Title__c,
'procedureRevision' => doc == null ? null : doc.compliancequest__Revision__c,
'procedureStatus' => doc == null ? null : doc.compliancequest__Document_Status__c
});
}
}
List<Map<String, Object>> out = new List<Map<String, Object>>();
for (Id eqId : byEq.keySet()) {
Map<String, Object> e = byEq.get(eqId);
List<String> uses = new List<String>(usedIn.get(eqId));
uses.sort();
e.put('usedIn', String.join(uses, '; '));
out.add(e);
}
return out;
}
private static List<Map<String, Object>> loadDocuments(Id bid, List<Map<String, Object>> equipment) {
Map<Id, Map<String, Object>> byDoc = new Map<Id, Map<String, Object>>();
Map<Id, Set<String>> linkedTo = new Map<Id, Set<String>>();
for (Map<String, Object> e : equipment) {
Id docId = (Id) e.get('procedureId');
if (docId == null) { continue; }
if (!byDoc.containsKey(docId)) {
byDoc.put(docId, docMap(docId, (String) e.get('procedureNumber'), (String) e.get('procedureTitle'),
(String) e.get('procedureRevision'), (String) e.get('procedureStatus')));
linkedTo.put(docId, new Set<String>());
}
linkedTo.get(docId).add('Equipment ' + e.get('number'));
}
for (cqext__CQEBR_Batch_Record_Forms_And_Document__c f : (List<cqext__CQEBR_Batch_Record_Forms_And_Document__c>) strip([
SELECT cqext__CQEBR_Form_Document_Number__c, cqext__CQEBR_Batch_Step__r.cqext__Step__c,
cqext__CQEBR_Form_Document_Number__r.compliancequest__Document_Number__c,
cqext__CQEBR_Form_Document_Number__r.compliancequest__Title__c,
cqext__CQEBR_Form_Document_Number__r.compliancequest__Revision__c,
cqext__CQEBR_Form_Document_Number__r.compliancequest__Document_Status__c
FROM cqext__CQEBR_Batch_Record_Forms_And_Document__c WHERE cqext__CQEBR_Batch__c = :bid])) {
Id docId = f.cqext__CQEBR_Form_Document_Number__c;
if (docId == null || f.cqext__CQEBR_Form_Document_Number__r == null) { continue; }
compliancequest__SQX_Controlled_Document__c d = f.cqext__CQEBR_Form_Document_Number__r;
if (!byDoc.containsKey(docId)) {
byDoc.put(docId, docMap(docId, d.compliancequest__Document_Number__c, d.compliancequest__Title__c,
d.compliancequest__Revision__c, d.compliancequest__Document_Status__c));
linkedTo.put(docId, new Set<String>());
}
if (f.cqext__CQEBR_Batch_Step__r != null) {
linkedTo.get(docId).add('Step ' + String.valueOf(f.cqext__CQEBR_Batch_Step__r.cqext__Step__c));
}
}
List<Map<String, Object>> out = new List<Map<String, Object>>();
for (Id docId : byDoc.keySet()) {
Map<String, Object> d = byDoc.get(docId);
List<String> links = new List<String>(linkedTo.get(docId));
links.sort();
d.put('linkedTo', String.join(links, '; '));
out.add(d);
}
return out;
}
private static Map<String, Object> docMap(Id docId, String num, String title, String rev, String status) {
String n = num == null ? '' : num.toUpperCase();
return new Map<String, Object>{
'id' => docId, 'number' => num, 'title' => title, 'revision' => rev, 'status' => status,
'docType' => n.startsWith('SOP') ? 'SOP' : n.startsWith('WI') ? 'WI' : 'Document',
'isEffective' => status == 'Current'
};
}
private static Set<String> batchLots(Id bid) {
Set<String> lots = new Set<String>();
for (cqext__CQEBR_Batch_Sub_Step_Measurement__c m : [
SELECT cqext__Lot_Number__c FROM cqext__CQEBR_Batch_Sub_Step_Measurement__c
WHERE cqext__CQEBR_Batch_Sub_Step__r.cqext__CQEBR_Batch_Step__r.cqext__CQEBR_Batch__c = :bid AND cqext__Lot_Number__c != null]) {
lots.add(m.cqext__Lot_Number__c);
}
return lots;
}
private static List<Map<String, Object>> loadQualityEvents(Id bid) {
Set<String> lots = batchLots(bid);
List<Map<String, Object>> out = new List<Map<String, Object>>();
Map<Id, compliancequest__SQX_Nonconformance__c> ncs = new Map<Id, compliancequest__SQX_Nonconformance__c>(
(List<compliancequest__SQX_Nonconformance__c>) strip([
SELECT Id, Name, compliancequest__NC_Title__c, compliancequest__Status__c, compliancequest__Lot_Number__c,
cqext__CQEBR_Batch__c, CreatedDate
FROM compliancequest__SQX_Nonconformance__c
WHERE cqext__CQEBR_Batch__c = :bid OR compliancequest__Lot_Number__c IN :lots
ORDER BY CreatedDate DESC LIMIT 200]));
for (compliancequest__SQX_Nonconformance__c n : ncs.values()) {
String via = n.cqext__CQEBR_Batch__c == bid ? 'Batch' : 'Lot ' + n.compliancequest__Lot_Number__c;
if (n.cqext__CQEBR_Batch__c == bid && String.isNotBlank(n.compliancequest__Lot_Number__c)) {
via = 'Batch · lot ' + n.compliancequest__Lot_Number__c;
}
out.add(eventMap(n.Id, 'Nonconformance', n.Name, n.compliancequest__NC_Title__c, n.compliancequest__Status__c, via,
n.compliancequest__Lot_Number__c, n.CreatedDate));
}
if (!ncs.isEmpty()) {
Set<Id> ncIds = ncs.keySet();
for (compliancequest__SQX_CAPA__c c : (List<compliancequest__SQX_CAPA__c>) strip([
SELECT Id, Name, compliancequest__Status__c, compliancequest__SQX_Source_NC__c, compliancequest__SQX_Source_NC__r.Name, CreatedDate
FROM compliancequest__SQX_CAPA__c WHERE compliancequest__SQX_Source_NC__c IN :ncIds LIMIT 200])) {
out.add(eventMap(c.Id, 'CAPA', c.Name, 'CAPA from ' + (c.compliancequest__SQX_Source_NC__r == null ? 'NC' : c.compliancequest__SQX_Source_NC__r.Name),
c.compliancequest__Status__c, 'NC ' + (c.compliancequest__SQX_Source_NC__r == null ? '' : c.compliancequest__SQX_Source_NC__r.Name),
null, c.CreatedDate));
}
for (compliancequest__SQX_Investigation__c i : (List<compliancequest__SQX_Investigation__c>) strip([
SELECT Id, Name, compliancequest__Status__c, compliancequest__SQX_Nonconformance__r.Name, CreatedDate
FROM compliancequest__SQX_Investigation__c WHERE compliancequest__SQX_Nonconformance__c IN :ncIds LIMIT 200])) {
String ncName = i.compliancequest__SQX_Nonconformance__r == null ? '' : i.compliancequest__SQX_Nonconformance__r.Name;
out.add(eventMap(i.Id, 'Investigation', i.Name, 'Investigation of ' + ncName, i.compliancequest__Status__c, 'NC ' + ncName, null, i.CreatedDate));
}
}
return out;
}
private static Map<String, Object> eventMap(Id id, String type, String num, String title, String status, String via, String lot, Datetime opened) {
Boolean isOpen = status == null || !CLOSED.contains(status.toLowerCase());
return new Map<String, Object>{
'id' => id, 'type' => type, 'number' => num, 'title' => title == null ? num : title, 'status' => status,
'linkedVia' => via, 'lot' => lot, 'opened' => opened, 'isOpen' => isOpen
};
}
private class Lot {
public String numbers = '';
public Decimal qty = 0;
}
private static List<Map<String, Object>> buildGenealogyRows(Id bid, Id productId, String productNumber, String productName,
String productRev, Decimal batchQty) {
List<Map<String, Object>> rows = new List<Map<String, Object>>();
Map<Id, Lot> lotsByPart = new Map<Id, Lot>();
for (cqext__CQEBR_Batch_Sub_Step_Measurement__c m : (List<cqext__CQEBR_Batch_Sub_Step_Measurement__c>) strip([
SELECT cqext__CQEBR_Operator_Product__c, cqext__Lot_Number__c, cqext__Measured_Quantity__c
FROM cqext__CQEBR_Batch_Sub_Step_Measurement__c
WHERE cqext__CQEBR_Batch_Sub_Step__r.cqext__CQEBR_Batch_Step__r.cqext__CQEBR_Batch__c = :bid
AND cqext__CQEBR_Operator_Product__c != null])) {
Lot l = lotsByPart.containsKey(m.cqext__CQEBR_Operator_Product__c) ? lotsByPart.get(m.cqext__CQEBR_Operator_Product__c) : new Lot();
if (String.isNotBlank(m.cqext__Lot_Number__c) && !l.numbers.contains(m.cqext__Lot_Number__c)) {
l.numbers = String.isBlank(l.numbers) ? m.cqext__Lot_Number__c : l.numbers + ', ' + m.cqext__Lot_Number__c;
}
l.qty += m.cqext__Measured_Quantity__c == null ? 0 : m.cqext__Measured_Quantity__c;
lotsByPart.put(m.cqext__CQEBR_Operator_Product__c, l);
}
Map<String, Object> root = new Map<String, Object>{
'key' => 'L0-' + productId, 'level' => 0, 'parentKey' => null, 'partId' => productId, 'partNumber' => productNumber,
'name' => productName, 'revision' => productRev, 'qtyPer' => 1, 'qtyUsed' => batchQty, 'lot' => null, 'trace' => 'Product'
};
rows.add(root);
Map<Id, List<Map<String, Object>>> children = new Map<Id, List<Map<String, Object>>>();
Set<Id> frontier = new Set<Id>{ productId };
Set<Id> seen = new Set<Id>{ productId };
Set<Id> allParts = new Set<Id>();
Map<Id, String> revByPart = new Map<Id, String>();
for (Integer level = 1; level <= MAX_BOM_LEVELS && !frontier.isEmpty(); level++) {
Map<Id, Id> revToPart = new Map<Id, Id>();
Set<Id> partsWithRev = new Set<Id>();
for (cqext__CQPLM_Part_Revision__c rv : (List<cqext__CQPLM_Part_Revision__c>) strip([
SELECT Id, cqext__CQPLM_Part__c, cqext__Revision__c, CreatedDate
FROM cqext__CQPLM_Part_Revision__c WHERE cqext__CQPLM_Part__c IN :frontier ORDER BY CreatedDate DESC])) {
if (!revByPart.containsKey(rv.cqext__CQPLM_Part__c)) {
revByPart.put(rv.cqext__CQPLM_Part__c, rv.cqext__Revision__c);
}
revToPart.put(rv.Id, rv.cqext__CQPLM_Part__c);
}
Set<Id> revIds = revToPart.keySet();
Map<Id, Id> assemblyToPart = new Map<Id, Id>();
for (cqext__CQPLM_Assembly__c a : (List<cqext__CQPLM_Assembly__c>) strip([
SELECT Id, cqext__CQPLM_Part_Revision__c FROM cqext__CQPLM_Assembly__c WHERE cqext__CQPLM_Part_Revision__c IN :revIds
ORDER BY CreatedDate DESC])) {
Id parentPart = revToPart.get(a.cqext__CQPLM_Part_Revision__c);
if (!partsWithRev.contains(parentPart)) {
partsWithRev.add(parentPart);
assemblyToPart.put(a.Id, parentPart);
}
}
Set<Id> asmIds = assemblyToPart.keySet();
Set<Id> next = new Set<Id>();
for (cqext__CQPLM_Assembly_line_Item__c li : (List<cqext__CQPLM_Assembly_line_Item__c>) strip([
SELECT Id, cqext__CQPLM_Assembly__c, cqext__CQPLM_Part__c, cqext__CQPLM_Part__r.Name,
cqext__CQPLM_Part__r.compliancequest__Part_Number__c, cqext__Quantity__c, cqext__Find_Number__c
FROM cqext__CQPLM_Assembly_line_Item__c WHERE cqext__CQPLM_Assembly__c IN :asmIds
ORDER BY cqext__Find_Number__c, cqext__CQPLM_Part__r.compliancequest__Part_Number__c])) {
Id parentPart = assemblyToPart.get(li.cqext__CQPLM_Assembly__c);
if (li.cqext__CQPLM_Part__c == null || parentPart == null) { continue; }
Map<String, Object> r = new Map<String, Object>{
'key' => 'L' + level + '-' + li.Id, 'level' => level, 'parentPartId' => parentPart, 'partId' => li.cqext__CQPLM_Part__c,
'partNumber' => li.cqext__CQPLM_Part__r == null ? null : li.cqext__CQPLM_Part__r.compliancequest__Part_Number__c,
'name' => li.cqext__CQPLM_Part__r == null ? null : li.cqext__CQPLM_Part__r.Name,
'qtyPer' => li.cqext__Quantity__c, 'findNumber' => li.cqext__Find_Number__c
};
if (!children.containsKey(parentPart)) { children.put(parentPart, new List<Map<String, Object>>()); }
children.get(parentPart).add(r);
allParts.add(li.cqext__CQPLM_Part__c);
if (!seen.contains(li.cqext__CQPLM_Part__c)) {
seen.add(li.cqext__CQPLM_Part__c);
next.add(li.cqext__CQPLM_Part__c);
}
}
frontier = next;
}
if (revByPart.containsKey(productId) && root.get('revision') == null) {
root.put('revision', revByPart.get(productId));
}
Map<Id, Account> supplierByPart = new Map<Id, Account>();
Set<Id> supplierIds = new Set<Id>();
for (compliancequest__SQX_Supplier_Part__c sp : (List<compliancequest__SQX_Supplier_Part__c>) strip([
SELECT compliancequest__Part__c, compliancequest__Account__c, compliancequest__Account__r.Name
FROM compliancequest__SQX_Supplier_Part__c
WHERE compliancequest__Part__c IN :allParts AND compliancequest__Approved__c = true AND compliancequest__Active__c = true])) {
if (!supplierByPart.containsKey(sp.compliancequest__Part__c) && sp.compliancequest__Account__r != null) {
supplierByPart.put(sp.compliancequest__Part__c, sp.compliancequest__Account__r);
supplierIds.add(sp.compliancequest__Account__c);
}
}
Map<Id, compliancequest__SQX_Supplier_Manufacturer_Document__c> cocBySupplier = new Map<Id, compliancequest__SQX_Supplier_Manufacturer_Document__c>();
for (compliancequest__SQX_Supplier_Manufacturer_Document__c d : (List<compliancequest__SQX_Supplier_Manufacturer_Document__c>) strip([
SELECT Id, Name, compliancequest__SQX_Account__c, compliancequest__Certification_Num__c, compliancequest__Expire_Date__c, compliancequest__Has_Expired__c
FROM compliancequest__SQX_Supplier_Manufacturer_Document__c
WHERE compliancequest__SQX_Account__c IN :supplierIds ORDER BY compliancequest__Expire_Date__c DESC NULLS LAST])) {
if (!cocBySupplier.containsKey(d.compliancequest__SQX_Account__c)) {
cocBySupplier.put(d.compliancequest__SQX_Account__c, d);
}
}
Set<String> lotNumbers = new Set<String>();
for (Lot l : lotsByPart.values()) {
for (String s : l.numbers.split(',\\s*')) { if (String.isNotBlank(s)) { lotNumbers.add(s); } }
}
Map<String, compliancequest__SQX_Nonconformance__c> ncByLot = new Map<String, compliancequest__SQX_Nonconformance__c>();
for (compliancequest__SQX_Nonconformance__c n : (List<compliancequest__SQX_Nonconformance__c>) strip([
SELECT Id, Name, compliancequest__NC_Title__c, compliancequest__Status__c, compliancequest__Lot_Number__c
FROM compliancequest__SQX_Nonconformance__c WHERE compliancequest__Lot_Number__c IN :lotNumbers ORDER BY CreatedDate DESC])) {
if (!ncByLot.containsKey(n.compliancequest__Lot_Number__c)) {
ncByLot.put(n.compliancequest__Lot_Number__c, n);
}
}
root.put('qtyUsed', batchQty);
appendChildren(rows, root, productId, children, lotsByPart, supplierByPart, cocBySupplier, ncByLot, revByPart, 0);
return rows;
}
private static void appendChildren(List<Map<String, Object>> rows, Map<String, Object> parent, Id parentPart,
Map<Id, List<Map<String, Object>>> children, Map<Id, Lot> lotsByPart,
Map<Id, Account> supplierByPart,
Map<Id, compliancequest__SQX_Supplier_Manufacturer_Document__c> cocBySupplier,
Map<String, compliancequest__SQX_Nonconformance__c> ncByLot, Map<Id, String> revByPart, Integer depth) {
if (!children.containsKey(parentPart) || depth > MAX_BOM_LEVELS) {
return;
}
for (Map<String, Object> r : children.get(parentPart)) {
Id partId = (Id) r.get('partId');
r.put('parentKey', parent.get('key'));
r.put('revision', revByPart.get(partId));
Boolean isAssembly = children.containsKey(partId);
r.put('itemType', isAssembly ? 'Sub-assembly' : 'Component');
Lot l = lotsByPart.get(partId);
r.put('lot', l == null ? null : l.numbers);
r.put('qtyUsed', l == null ? null : l.qty);
Account sup = supplierByPart.get(partId);
r.put('supplierId', sup == null ? null : sup.Id);
r.put('supplier', sup == null ? (isAssembly ? 'Internal' : null) : sup.Name);
String cocStatus = null;
if (sup != null) {
compliancequest__SQX_Supplier_Manufacturer_Document__c coc = cocBySupplier.get(sup.Id);
if (coc == null) {
cocStatus = 'Missing';
} else {
Boolean expired = String.valueOf(coc.compliancequest__Has_Expired__c) == 'true'
|| (coc.compliancequest__Expire_Date__c != null && coc.compliancequest__Expire_Date__c < Date.today());
cocStatus = expired ? 'Expired' : 'Valid';
r.put('cocId', coc.Id);
r.put('cocNumber', String.isBlank(coc.compliancequest__Certification_Num__c) ? coc.Name : coc.compliancequest__Certification_Num__c);
r.put('cocExpires', coc.compliancequest__Expire_Date__c);
}
}
r.put('cocStatus', cocStatus);
compliancequest__SQX_Nonconformance__c nc = null;
if (l != null) {
for (String s : l.numbers.split(',\\s*')) {
if (ncByLot.containsKey(s)) { nc = ncByLot.get(s); break; }
}
}
if (nc != null) {
r.put('ncId', nc.Id);
r.put('ncNumber', nc.Name);
r.put('ncTitle', nc.compliancequest__NC_Title__c);
}
String trace;
if (nc != null) {
trace = 'NC';
} else if (l == null || String.isBlank(l.numbers)) {
trace = 'No lot recorded';
} else if (isAssembly && sup == null) {
trace = 'Verified';
} else if (sup == null) {
trace = 'No approved supplier';
} else if (cocStatus == 'Missing') {
trace = 'CoC missing';
} else if (cocStatus == 'Expired') {
trace = 'CoC expired';
} else {
trace = 'Verified';
}
r.put('trace', trace);
rows.add(r);
appendChildren(rows, r, partId, children, lotsByPart, supplierByPart, cocBySupplier, ncByLot, revByPart, depth + 1);
}
}
private static List<SObject> strip(List<SObject> records) {
return Security.stripInaccessible(AccessType.READABLE, records).getRecords();
}
}