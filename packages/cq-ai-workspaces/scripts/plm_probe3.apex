// Probe 3: which CQ record types can the running user NOT use? (read only)
Map<String, Schema.SObjectType> g = Schema.getGlobalDescribe();
Set<String> objs = new Set<String>();
for (RecordType r : [SELECT SobjectType FROM RecordType WHERE NamespacePrefix IN ('cqext', 'compliancequest') AND IsActive = true]) { objs.add(r.SobjectType); }
for (String o : objs) {
    if (!g.containsKey(o.toLowerCase())) { System.debug('PROBE3 ' + o + ' not described'); continue; }
    for (Schema.RecordTypeInfo i : g.get(o.toLowerCase()).getDescribe().getRecordTypeInfos()) {
        if (i.isMaster()) { continue; }
        System.debug('PROBE3 ' + (i.isAvailable() ? 'ok   ' : 'NOT  ') + o + '.' + i.getDeveloperName() + (i.isDefaultRecordTypeMapping() ? ' (default)' : ''));
    }
}
