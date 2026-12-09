@IsTest
private class CqBindersTest {
    static compliancequest__SQX_Binder__c binder() {
        compliancequest__SQX_Binder__c b = new compliancequest__SQX_Binder__c(Name = 'Test Binder',
            compliancequest__Filter__c = '{"df":{"filters":[{"field":"compliancequest__Document_Status__c","operator":"eq","s_value":"Current"},'
                + '{"field":"compliancequest__Record_Type_Developer_Name__c","operator":"neq","s_value":"Template_Document"}],"logic":"AND"},"ff":{},"tf":{}}',
            compliancequest__SubFolders__c = '[{"id":"0","name":"SOPs","folders":[{"id":"9","name":"Recent","folders":[],'
                + '"filters":{"df":{"field":"compliancequest__Effective_Date__c","operator":"gte","usv_function":"addDays","usv_param":"-30"}}}],'
                + '"filters":{"df":{"filters":[{"field":"compliancequest__Document_Category__c","operator":"eq","s_value":"Procedure"},'
                + '{"field":"compliancequest__Title__c","operator":"contains","s_value":"Clean"}],"logic":"OR"},"ff":{},"tf":{}},"uuid":"1"},'
                + '{"id":"1","name":"Mine","folders":[],"filters":{"df":{"field":"compliancequest__SQX_Department__c","operator":"eq","usv_function":"getPersonnelInfo"}},"uuid":"2"}]');
        insert b;
        return b;
    }

    @IsTest
    static void bindersListTheirFolders() {
        compliancequest__SQX_Binder__c b = binder();
        List<CqBinders.Binder> bs = CqBinders.binders();
        System.assertEquals(1, bs.size());
        System.assertEquals(3, bs[0].folders.size(), 'SOPs, SOPs › Recent and Mine');
        System.assertEquals('SOPs › Recent', bs[0].folders[1].name);
        CqBinders.Opened o = CqBinders.folder(b.Id, '1');
        System.assertEquals('SOPs', o.folder);
        System.assertEquals(0, CqBinders.folder(b.Id, '2').docs.size(), 'a filter we cannot work out matches nothing');
        try { CqBinders.folder(b.Id, 'nope'); System.assert(false); } catch (AuraHandledException e) { System.assert(true); }
    }

    @IsTest
    static void filtersBecomeConditions() {
        Map<String, Object> eq = new Map<String, Object>{ 'field' => 'compliancequest__Document_Category__c', 'operator' => 'eq', 's_value' => 'Policy' };
        System.assertEquals('compliancequest__Document_Category__c = \'Policy\'', CqBinders.cond(eq));
        System.assertEquals('Id = null', CqBinders.cond(new Map<String, Object>{ 'field' => 'Not_A_Field__c', 'operator' => 'eq', 's_value' => 'x' }));
        System.assertEquals('Id = null', CqBinders.cond(new Map<String, Object>{ 'field' => 'compliancequest__Title__c', 'operator' => 'zz', 's_value' => 'x' }));
        System.assertEquals(null, CqBinders.cond(new Map<String, Object>()));
    }

    @IsTest
    static void documentsGetTheirFileThumbnail() {
        ContentVersion cv = new ContentVersion(Title = 'SOP', PathOnClient = 'sop.pdf', VersionData = Blob.valueOf('pdf'));
        insert cv;
        Id docId = [SELECT ContentDocumentId FROM ContentVersion WHERE Id = :cv.Id].ContentDocumentId;
        String prefix = compliancequest__SQX_Controlled_Document__c.SObjectType.getDescribe().getKeyPrefix();
        Id fake = Id.valueOf(prefix + '000000000001');
        SObject doc = (SObject) JSON.deserialize('{"attributes":{"type":"compliancequest__SQX_Controlled_Document__c"},"Id":"' + fake
            + '","compliancequest__Valid_Content_Reference__c":"' + docId + '"}', compliancequest__SQX_Controlled_Document__c.class);
        CqBinders.Doc d = new CqBinders.Doc();
        d.id = fake;
        CqBinders.Doc none = new CqBinders.Doc();
        none.id = Id.valueOf(prefix + '000000000002');
        CqBinders.thumbnails(new List<CqBinders.Doc>{ d, none }, new List<SObject>{ doc });
        System.assertEquals(cv.Id, d.versionId, 'the file\'s latest version');
        System.assertEquals(docId, d.fileId, 'the file, for the viewer');
        System.assertEquals(null, none.versionId, 'no file, no thumbnail');
    }
}
