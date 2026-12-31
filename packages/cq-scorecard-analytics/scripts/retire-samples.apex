// Install test only: sets the sample measures aside (inactive, renamed keys), so the scorecard's own default measures
// can be added and Recalculate tried for real. Safe to run again. Nothing is deleted.
List<enablement__Quality_Measure__c> ms = new List<enablement__Quality_Measure__c>();
for (enablement__Quality_Measure__c m : [SELECT Id, Name, enablement__Measure_Key__c FROM enablement__Quality_Measure__c
                                         WHERE enablement__Source_Object__c = null AND enablement__Active__c = true]) {
    m.enablement__Active__c = false;
    m.Name = ('Sample ' + m.Name).left(80);
    m.enablement__Measure_Key__c = 'Sample_' + m.enablement__Measure_Key__c;
    ms.add(m);
}
update ms;
System.debug('Set aside: ' + ms.size());
