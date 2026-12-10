/**
 * CqDocTemplate: build a template (Lou, 3 Dec 2026, board 42 "Build a Template"). A template is a Template Document: a controlled
 * document that goes through the same steps as any document and cannot be used until it is Current. The builder sets the sections
 * (order, Required or Optional, an instruction line, a table or a rule), the spots that fill themselves in, who must read and sign
 * after release (job functions), and the approval matrix (chosen, or built here as a CQ approval matrix). Create Template writes the
 * Word file in Apex and makes the template in Draft in one step: if anything fails, nothing is kept.
 * Not built yet, because CQ has nowhere to save them: Written In (App or Word) and the default reviewers.
 */
public with sharing class CqDocTemplate {
    public class Opt { @AuraEnabled public String id; @AuraEnabled public String name; @AuraEnabled public String more; }
    public class Setup {
        @AuraEnabled public List<Opt> matrices = new List<Opt>();
        @AuraEnabled public List<Opt> jobFunctions = new List<Opt>();
        @AuraEnabled public List<Opt> people = new List<Opt>();
        @AuraEnabled public List<String> categories = new List<String>();
        @AuraEnabled public List<String> spots = new List<String>{'Document Number', 'Title', 'Revision', 'Owner', 'Effective Date', 'Part', 'Lot'};
        @AuraEnabled public String nextNumber;
    }
    public class Made { @AuraEnabled public Id id; @AuraEnabled public String name; @AuraEnabled public String documentNumber; @AuraEnabled public Id fileId; }

    public class Section { public String title; public String instruction; public Boolean required; public String kind; public String columns; public String rule; }
    public class Step { public String userId; public String jobFunctionId; public Decimal days; }
    public class Spec {
        public String name; public String category; public String whenToUse;
        public List<Section> sections; public List<String> spots; public List<String> jobFunctionIds;
        public String matrixId; public String newMatrixName; public List<Step> newSteps;
    }

    @AuraEnabled
    public static Setup getSetup() {
        Setup s = new Setup();
        Schema.RecordTypeInfo mrt = Schema.SObjectType.compliancequest__SQX_Approval_Matrix__c.getRecordTypeInfosByDeveloperName().get('Controlled_Document');
        Id mrtId = mrt == null ? null : mrt.getRecordTypeId();
        for (compliancequest__SQX_Approval_Matrix__c m : [
                SELECT Id, Name, (SELECT Id FROM compliancequest__SQX_Approval_Matrix_Steps__r) FROM compliancequest__SQX_Approval_Matrix__c
                WHERE RecordTypeId = :mrtId ORDER BY Name LIMIT 200]) {
            Opt o = new Opt(); o.id = m.Id; o.name = m.Name; o.more = m.compliancequest__SQX_Approval_Matrix_Steps__r.size() + ' steps'; s.matrices.add(o);
        }
        for (compliancequest__SQX_Job_Function__c j : [SELECT Id, Name FROM compliancequest__SQX_Job_Function__c WHERE compliancequest__Active__c = true ORDER BY Name LIMIT 500]) {
            Opt o = new Opt(); o.id = j.Id; o.name = j.Name; s.jobFunctions.add(o);
        }
        Id me = UserInfo.getUserId();
        for (SObject u : Database.query('SELECT Id, Name FROM User WHERE IsActive = true AND UserType = \'Standard\' AND Id != :me ORDER BY Name LIMIT 500')) {
            Opt o = new Opt(); o.id = u.Id; o.name = (String) u.get('Name'); s.people.add(o);
        }
        for (Schema.PicklistEntry p : compliancequest__SQX_Controlled_Document__c.compliancequest__Document_Category__c.getDescribe().getPicklistValues()) {
            if (p.isActive()) { s.categories.add(p.getValue()); }
        }
        s.nextNumber = nextNumber();
        return s;
    }

    @AuraEnabled
    public static Made create(String specJson) {
        Spec sp = (Spec) JSON.deserialize(specJson, Spec.class);
        check(sp);
        Savepoint save = Database.setSavepoint();
        try { return make(sp); }
        catch (Exception e) {
            Database.rollback(save);
            if (e instanceof AuraHandledException) { throw e; }
            throw err(e.getMessage());
        }
    }

    static AuraHandledException err(String m) { AuraHandledException e = new AuraHandledException(m); e.setMessage(m); return e; }

    static void check(Spec sp) {
        if (sp == null || String.isBlank(sp.name)) { throw err('Give the template a name.'); }
        if (sp.sections == null || sp.sections.isEmpty()) { throw err('Add at least one section.'); }
        for (Section s : sp.sections) { if (String.isBlank(s.title)) { throw err('Every section needs a name.'); } }
        Boolean hasNew = sp.newSteps != null && !sp.newSteps.isEmpty();
        if (String.isBlank(sp.matrixId) && !hasNew) { throw err('Choose who approves the template, or build an approval matrix.'); }
        if (hasNew) {
            if (String.isBlank(sp.newMatrixName)) { throw err('Name the new approval matrix.'); }
            for (Step st : sp.newSteps) {
                if (String.isBlank(st.userId) && String.isBlank(st.jobFunctionId)) { throw err('Each approval step needs a person or a job function.'); }
                if (st.userId == UserInfo.getUserId()) { throw err('The person who writes a template cannot approve it.'); }
            }
        }
    }

    static Made make(Spec sp) {
        Id matrixId = String.isBlank(sp.matrixId) ? null : (Id) sp.matrixId;
        if (matrixId == null) { matrixId = buildMatrix(sp); }
        String num = nextNumber();
        Schema.RecordTypeInfo rt = Schema.SObjectType.compliancequest__SQX_Controlled_Document__c.getRecordTypeInfosByName().get('Template Document');
        compliancequest__SQX_Controlled_Document__c d = new compliancequest__SQX_Controlled_Document__c(
            compliancequest__Title__c = sp.name.trim().left(255), compliancequest__Document_Number__c = num,
            compliancequest__Document_Category__c = String.isBlank(sp.category) ? null : sp.category,
            compliancequest__Description__c = String.isBlank(sp.whenToUse) ? null : sp.whenToUse.left(32768),
            compliancequest__SQX_Approval_Matrix__c = matrixId, compliancequest__Content_Record_Type__c = 'Controlled_Document');
        if (rt != null) { d.RecordTypeId = rt.getRecordTypeId(); }
        Id draftLib = library(true); d.compliancequest__Draft_Vault__c = draftLib; d.compliancequest__Release_Vault__c = library(false);
        try { insert as user d; } catch (DmlException e) { throw err(e.getDmlMessage(0)); }

        ContentVersion cv = new ContentVersion(Title = sp.name.trim().left(200), PathOnClient = sp.name.trim().left(100) + '.docx', VersionData = docx(sp, num));
        insert cv;
        Id docId = [SELECT ContentDocumentId FROM ContentVersion WHERE Id = :cv.Id].ContentDocumentId;
        List<ContentDocumentLink> links = new List<ContentDocumentLink>{ new ContentDocumentLink(ContentDocumentId = docId, LinkedEntityId = d.Id, ShareType = 'V') };
        if (draftLib != null) { links.add(new ContentDocumentLink(ContentDocumentId = docId, LinkedEntityId = draftLib, ShareType = 'I')); }
        insert links;
        try {
            update as user new compliancequest__SQX_Controlled_Document__c(Id = d.Id, compliancequest__Content_Reference__c = docId, compliancequest__Primary_Content_Check_In_Method__c = 'Manual');
        } catch (DmlException e) { throw err(e.getDmlMessage(0)); }

        if (sp.jobFunctionIds != null) {
            List<compliancequest__SQX_Requirement__c> reqs = new List<compliancequest__SQX_Requirement__c>();
            for (String j : sp.jobFunctionIds) { reqs.add(new compliancequest__SQX_Requirement__c(compliancequest__SQX_Controlled_Document__c = d.Id, compliancequest__SQX_Job_Function__c = j, compliancequest__Active__c = false, compliancequest__Level_of_Competency__c = 'Read and Understand')); }
            if (!reqs.isEmpty()) { try { insert as user reqs; } catch (DmlException e) { throw err(e.getDmlMessage(0)); } }
        }
        Made m = new Made();
        m.id = d.Id; m.documentNumber = num; m.fileId = docId;
        m.name = [SELECT Name FROM compliancequest__SQX_Controlled_Document__c WHERE Id = :d.Id].Name;
        return m;
    }

    static Id buildMatrix(Spec sp) {
        Schema.RecordTypeInfo rt = Schema.SObjectType.compliancequest__SQX_Approval_Matrix__c.getRecordTypeInfosByDeveloperName().get('Controlled_Document');
        compliancequest__SQX_Approval_Matrix__c m = new compliancequest__SQX_Approval_Matrix__c(Name = sp.newMatrixName.trim().left(80));
        if (rt != null) { m.RecordTypeId = rt.getRecordTypeId(); }
        insert m;
        Schema.RecordTypeInfo srt = Schema.SObjectType.compliancequest__SQX_Approval_Matrix_Step__c.getRecordTypeInfosByDeveloperName().get('Controlled_Document');
        List<compliancequest__SQX_Approval_Matrix_Step__c> steps = new List<compliancequest__SQX_Approval_Matrix_Step__c>();
        Integer i = 1;
        for (Step st : sp.newSteps) {
            steps.add(new compliancequest__SQX_Approval_Matrix_Step__c(compliancequest__SQX_Approval_Matrix__c = m.Id, compliancequest__Step__c = i++,
                compliancequest__SQX_User__c = String.isBlank(st.userId) ? null : (Id) st.userId,
                compliancequest__SQX_Job_Function__c = String.isBlank(st.jobFunctionId) ? null : (Id) st.jobFunctionId,
                compliancequest__Allowed_Days__c = st.days));
            if (srt != null) { steps[steps.size() - 1].RecordTypeId = srt.getRecordTypeId(); }
        }
        insert steps;
        return m.Id;
    }

    // ------------------------------------------------------------------------------------------------ the Word file

    static Blob docx(Spec sp, String num) {
        String ns = 'xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"';
        List<String> b = new List<String>();
        b.add(para('Title', run(sp.name.trim(), false, false, false)));
        List<String> spots = sp.spots == null ? new List<String>() : sp.spots;
        if (!spots.isEmpty()) {
            List<String> parts = new List<String>();
            for (String s : spots) { parts.add(run(s + ': ', true, false, false) + run('{{' + s + '}}', false, false, true)); }
            b.add(para(null, String.join(parts, run('   ', false, false, false))));
        }
        for (Section s : sp.sections) {
            Boolean req = s.required == null || s.required;
            b.add(para('Heading1', run(s.title.trim() + (req ? '' : ' (optional)'), false, false, false)));
            if (String.isNotBlank(s.instruction)) { b.add(para(null, run(s.instruction.trim(), false, true, false))); }
            if (s.kind == 'table' && String.isNotBlank(s.columns)) { b.add(table(s.columns.split(','))); }
            if (s.kind == 'rule' && String.isNotBlank(s.rule)) { b.add(para(null, run('Rule: ' + s.rule.trim(), false, true, false))); }
        }
        String doc = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><w:document ' + ns + '><w:body>' + String.join(b, '') + '</w:body></w:document>';
        String styles = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><w:styles ' + ns + '>'
            + '<w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/><w:rPr><w:sz w:val="22"/></w:rPr></w:style>'
            + '<w:style w:type="paragraph" w:styleId="Title"><w:name w:val="Title"/><w:basedOn w:val="Normal"/><w:rPr><w:b/><w:sz w:val="40"/></w:rPr></w:style>'
            + '<w:style w:type="paragraph" w:styleId="Heading1"><w:name w:val="heading 1"/><w:basedOn w:val="Normal"/><w:pPr><w:keepNext/><w:spacing w:before="240" w:after="80"/><w:outlineLvl w:val="0"/></w:pPr><w:rPr><w:b/><w:sz w:val="28"/></w:rPr></w:style>'
            + '</w:styles>';
        String types = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
            + '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/>'
            + '<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>'
            + '<Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/></Types>';
        String rels = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
            + '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/></Relationships>';
        String docRels = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
            + '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/></Relationships>';
        Compression.ZipWriter w = new Compression.ZipWriter();
        w.addEntry('[Content_Types].xml', Blob.valueOf(types));
        w.addEntry('_rels/.rels', Blob.valueOf(rels));
        w.addEntry('word/document.xml', Blob.valueOf(doc));
        w.addEntry('word/styles.xml', Blob.valueOf(styles));
        w.addEntry('word/_rels/document.xml.rels', Blob.valueOf(docRels));
        return w.getArchive();
    }

    static String run(String text, Boolean bold, Boolean italic, Boolean spot) {
        String pr = (bold ? '<w:b/>' : '') + (italic ? '<w:i/><w:color w:val="595959"/>' : '') + (spot ? '<w:highlight w:val="yellow"/>' : '');
        return '<w:r>' + (pr == '' ? '' : '<w:rPr>' + pr + '</w:rPr>') + '<w:t xml:space="preserve">' + text.escapeXml() + '</w:t></w:r>';
    }
    static String para(String style, String runs) {
        return '<w:p>' + (style == null ? '' : '<w:pPr><w:pStyle w:val="' + style + '"/></w:pPr>') + runs + '</w:p>';
    }
    static String table(List<String> cols) {
        String border = '<w:tblBorders><w:top w:val="single" w:sz="4"/><w:left w:val="single" w:sz="4"/><w:bottom w:val="single" w:sz="4"/><w:right w:val="single" w:sz="4"/><w:insideH w:val="single" w:sz="4"/><w:insideV w:val="single" w:sz="4"/></w:tblBorders>';
        String head = '', body = '';
        for (String c : cols) {
            head += '<w:tc><w:p>' + run(c.trim(), true, false, false) + '</w:p></w:tc>';
            body += '<w:tc><w:p/></w:tc>';
        }
        return '<w:tbl><w:tblPr><w:tblW w:w="5000" w:type="pct"/>' + border + '</w:tblPr><w:tr>' + head + '</w:tr><w:tr>' + body + '</w:tr></w:tbl><w:p/>';
    }

    // ------------------------------------------------------------------------------------------------ helpers

    static String nextNumber() {
        Integer n = [SELECT COUNT() FROM compliancequest__SQX_Controlled_Document__c WHERE compliancequest__Document_Number__c LIKE 'TMP-%'] + 1;
        while (true) {
            String num = 'TMP-' + String.valueOf(1000000 + n).substring(1);
            if ([SELECT COUNT() FROM compliancequest__SQX_Controlled_Document__c WHERE compliancequest__Document_Number__c = :num] == 0) { return num; }
            n++;
        }
        return null;
    }

    static Id library(Boolean draft) {
        for (compliancequest__CQ_Default_Library__mdt m : [
                SELECT compliancequest__Draft_Library__c, compliancequest__Release_Library__c FROM compliancequest__CQ_Default_Library__mdt
                WHERE DeveloperName = 'CQ_Controlled_Document_Default_Library' LIMIT 1]) {
            String n = draft ? m.compliancequest__Draft_Library__c : m.compliancequest__Release_Library__c;
            for (ContentWorkspace w : [SELECT Id FROM ContentWorkspace WHERE Name = :n LIMIT 1]) { return w.Id; }
        }
        return null;
    }
}
