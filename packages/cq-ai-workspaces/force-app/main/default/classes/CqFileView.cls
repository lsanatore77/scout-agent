/**
 * CqFileView: tells the file viewer (c-cq-file-viewer) which version of a file to show and what it is (Lou, 3 Dec 2026: "the
 * file is the thing people deal with", so it is embedded in our own screen). The viewer draws the file as page images that
 * Salesforce makes itself (PDF and Word both), so nothing about the file's content passes through here. Other types come back
 * with the reason and no pages.
 */
public with sharing class CqFileView {
    public class Shown {
        @AuraEnabled public Id documentId; @AuraEnabled public Id versionId; @AuraEnabled public String name; @AuraEnabled public String kind;   // pdf, word, other
        @AuraEnabled public Integer size; @AuraEnabled public String note;
    }

    @AuraEnabled
    public static Shown show(Id documentId) {
        Shown s = new Shown(); s.documentId = documentId; s.kind = 'other';
        List<ContentVersion> vs = [SELECT Id, Title, FileExtension, FileType, ContentSize FROM ContentVersion WHERE ContentDocumentId = :documentId AND IsLatest = true LIMIT 1];
        if (vs.isEmpty()) { s.note = 'This file could not be found, or you do not have access to it.'; return s; }
        ContentVersion v = vs[0];
        s.versionId = v.Id; s.size = v.ContentSize; s.name = v.Title + (String.isBlank(v.FileExtension) ? '' : '.' + v.FileExtension);
        if (v.FileType == 'PDF') { s.kind = 'pdf'; }
        else if (CqDocReader.instance().isWord(v.FileType)) { s.kind = 'word'; }
        else { s.note = CqDocReader.instance().unsupportedMessage(v.Title, v.FileType); }
        return s;
    }
}
