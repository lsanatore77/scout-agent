/**
 * CqDocReplace: the author swaps in the edited file on a draft (Lou, 3 Dec 2026: the author compares the changes against the
 * original before sending for approval). The uploaded file becomes a new version of the draft's own file, so the draft keeps its
 * file history and the earlier revision's file is never touched. The temporary upload is removed.
 */
public with sharing class CqDocReplace {
    @AuraEnabled
    public static void replaceFile(Id recordId, Id versionId) {
        compliancequest__SQX_Controlled_Document__c d = [
            SELECT Id, OwnerId, Owner.Name, compliancequest__Document_Status__c, compliancequest__Approval_Status__c, compliancequest__Content_Reference__c
            FROM compliancequest__SQX_Controlled_Document__c WHERE Id = :recordId];
        if (d.compliancequest__Document_Status__c != 'Draft' || (String.isNotBlank(d.compliancequest__Approval_Status__c) && d.compliancequest__Approval_Status__c != 'Rejected')) {
            throw new AuraHandledException('The file can only be replaced on a draft that is not waiting for approval.');
        }
        if (d.OwnerId != UserInfo.getUserId() && !CqAccess.isAdmin()) { throw new AuraHandledException('Only ' + d.Owner.Name + ', the author, can replace the file.'); }
        if (String.isBlank(d.compliancequest__Content_Reference__c)) { throw new AuraHandledException('This draft has no file to replace.'); }
        ContentVersion up = [SELECT Id, Title, PathOnClient, FileExtension, VersionData, ContentDocumentId, OwnerId FROM ContentVersion WHERE Id = :versionId];
        if (up.OwnerId != UserInfo.getUserId()) { throw new AuraHandledException('That file was not uploaded by you.'); }
        String ext = String.isBlank(up.FileExtension) ? '' : up.FileExtension.toLowerCase();
        if (ext != 'pdf' && ext != 'docx') { throw new AuraHandledException('Add a PDF or a Word (.docx) file.'); }
        if (up.ContentDocumentId == d.compliancequest__Content_Reference__c) { throw new AuraHandledException('That is already the draft\'s file.'); }
        insert new ContentVersion(ContentDocumentId = d.compliancequest__Content_Reference__c, Title = up.Title, PathOnClient = up.PathOnClient,
            VersionData = up.VersionData, ReasonForChange = 'Replaced by the author before approval');
        delete [SELECT Id FROM ContentDocument WHERE Id = :up.ContentDocumentId];
        CqDocAudit.note(d.Id, [SELECT Name FROM compliancequest__SQX_Controlled_Document__c WHERE Id = :d.Id].Name, CqDocAudit.REPLACED, 'File replaced with ' + up.Title + (String.isBlank(up.FileExtension) ? '' : '.' + up.FileExtension));
    }
}
