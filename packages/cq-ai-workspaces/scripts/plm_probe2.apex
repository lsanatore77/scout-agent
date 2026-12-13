// Probe 2: why does CQ PLM refuse part revisions in a fresh org? Everything is rolled back.
Savepoint sp = Database.setSavepoint();
for (String o : new List<String>{ 'compliancequest__SQX_Part__c', 'cqext__CQPLM_Part_Change__c', 'cqext__CQPLM_Part_Revision__c' }) {
    Schema.DescribeSObjectResult d = Schema.getGlobalDescribe().get(o).getDescribe();
    for (Schema.RecordTypeInfo i : d.getRecordTypeInfos()) {
        System.debug('PROBE RT ' + o + ' ' + i.getDeveloperName() + ' available=' + i.isAvailable() + ' default=' + i.isDefaultRecordTypeMapping() + ' master=' + i.isMaster() + ' active=' + i.isActive());
    }
}
for (PermissionSetAssignment a : [SELECT PermissionSet.Name FROM PermissionSetAssignment WHERE AssigneeId = :UserInfo.getUserId()]) {
    System.debug('PROBE PSA ' + a.PermissionSet.Name);
}
System.debug('PROBE profile ' + [SELECT Profile.Name FROM User WHERE Id = :UserInfo.getUserId()].Profile.Name);
for (String mode : new List<String>{ 'none', 'standard', 'concept' }) {
    Id rt = null;
    if (mode != 'none') {
        rt = [SELECT Id FROM RecordType WHERE SobjectType = 'compliancequest__SQX_Part__c' AND NamespacePrefix = 'cqext'
            AND DeveloperName = :(mode == 'standard' ? 'CQPLM_Standard_Part' : 'CQPLM_Concept_Part') LIMIT 1].Id;
    }
    try {
        compliancequest__SQX_Part_Family__c fam = new compliancequest__SQX_Part_Family__c(Name = 'Probe ' + mode);
        insert fam;
        compliancequest__SQX_Part__c p = new compliancequest__SQX_Part__c(Name = 'Probe ' + mode, cqext__Title__c = 'Probe ' + mode,
            compliancequest__Part_Number__c = 'PROBE-' + mode, compliancequest__Part_Family__c = fam.Id,
            compliancequest__Part_Type__c = 'Finished Product', compliancequest__Active__c = true, cqext__Part_Definition__c = 'Individual');
        if (rt != null) { p.RecordTypeId = rt; }
        insert p;
        System.debug('PROBE part ' + mode + ' saved with record type ' + [SELECT RecordType.DeveloperName FROM compliancequest__SQX_Part__c WHERE Id = :p.Id].RecordType.DeveloperName);
        insert new cqext__CQPLM_Part_Revision__c(cqext__CQPLM_Part__c = p.Id);
        System.debug('PROBE revision ' + mode + ' OK');
    } catch (Exception e) {
        System.debug('PROBE revision ' + mode + ' FAILED ' + e.getTypeName() + ': ' + e.getMessage() + ' | ' + e.getStackTraceString());
    }
}
Database.rollback(sp);
