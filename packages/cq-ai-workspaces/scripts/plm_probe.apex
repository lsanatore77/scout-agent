// Probe: does CQ PLM refuse a revision of a part with no PLM record type?
// Everything is rolled back; the result is shown as the error message.
Savepoint sp = Database.setSavepoint();
String out = '';
for (String mode : new List<String>{ 'master', 'standard' }) {
    Id rt = mode == 'master' ? Id.valueOf('012000000000000AAA') : [SELECT Id FROM RecordType
        WHERE SobjectType = 'compliancequest__SQX_Part__c' AND NamespacePrefix = 'cqext'
        AND DeveloperName = 'CQPLM_Standard_Part' LIMIT 1].Id;
    try {
        compliancequest__SQX_Part_Family__c fam = new compliancequest__SQX_Part_Family__c(Name = 'Probe ' + mode);
        insert fam;
        compliancequest__SQX_Part__c p = new compliancequest__SQX_Part__c(Name = 'Probe ' + mode, cqext__Title__c = 'Probe ' + mode,
            compliancequest__Part_Number__c = 'PROBE-' + mode, compliancequest__Part_Family__c = fam.Id,
            compliancequest__Part_Type__c = 'Finished Product', compliancequest__Active__c = true,
            cqext__Part_Definition__c = 'Individual', RecordTypeId = rt);
        insert p;
        insert new cqext__CQPLM_Part_Revision__c(cqext__CQPLM_Part__c = p.Id);
        out += mode + '=OK; ';
    } catch (Exception e) {
        out += mode + '=' + e.getMessage().left(160) + '; ';
    }
}
Database.rollback(sp);
throw new System.IllegalArgumentException('PROBE ' + out);
