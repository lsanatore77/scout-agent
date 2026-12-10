/**
 * CqDocReader: what New Document (CqDocNew) and the file viewer (CqFileView) need from a file reader and numbering
 * (Lou, 10 Dec 2026: package the workspaces; leave the Controlled Document Agent's file reading out of the first version).
 *
 * This base class is what ships in the CQ.AI Workspaces package. It does not read files: New Document still takes a
 * PDF or Word (.docx) file and creates the draft, and the person types the title and details. It numbers documents the
 * simple way: the category's initials (Work Instruction = WI, one word = its first three letters) and the next free
 * number (WI-000004 when WI-000003 is the highest).
 *
 * In an org that also has the Controlled Document Agent's classes unmanaged (dev, cqse-golden--dev), the add-on class
 * CqDocReaderDocPdf (folder dev-only/, never packaged) extends this one and reads the file the agent's way: Word in
 * Apex, PDF by Google Vision, title / description / category by the agent's prompt and rules, numbering by its
 * Category Templates. instance() picks the add-on when it is there, so dev keeps working as before.
 */
public with sharing virtual class CqDocReader {

    /** Digits in a number (POL-000001), as ComplianceQuest numbers them. */
    public static final Integer DIGITS = 6;

    /** The text of a file, or why it could not be read. */
    public class Extraction {
        public Boolean success = false;
        public String text;
        public String message;
    }

    /** The category whose template headings a text has. */
    public class BestFit {
        public String category;
        public Integer found = 0;
        public Integer total = 0;
    }

    /** The add-on reader when the org has it (dev), else this base class. */
    public static CqDocReader instance() {
        Type t = Type.forName('CqDocReaderDocPdf');
        if (t != null) {
            Object o = t.newInstance();
            if (o instanceof CqDocReader) { return (CqDocReader) o; }
        }
        return new CqDocReader();
    }

    // ------------------------------------------------------------------------------------------------ file types

    /** File types (ContentVersion.FileType) New Document takes: PDF and Word (.docx). */
    public virtual Boolean isSupported(String fileType) { return fileType == 'PDF' || fileType == 'WORD_X'; }

    public virtual Boolean isWord(String fileType) { return fileType == 'WORD_X'; }

    /** Plain words for a file type New Document does not take. */
    public virtual String unsupportedMessage(String fileName, String fileType) {
        String name = String.isBlank(fileName) ? 'That file' : fileName;
        if (fileType == 'WORD') {
            return name + ' is an older Word file (.doc). Open it in Word, save it as .docx, and add that.';
        }
        return name + ' is not a PDF or a Word (.docx) file. Add a PDF or a .docx file.';
    }

    // ------------------------------------------------------------------------------------------------ reading

    /** Whether this reader can read a file's text at all. The base class cannot. */
    public virtual Boolean canRead() { return false; }

    /** The text of a file. The base class does not read files. */
    public virtual Extraction extract(Id contentVersionId) {
        Extraction e = new Extraction();
        e.message = 'Reading the file is not set up in this org.';
        return e;
    }

    /** CQ.AI's suggested details (keys title, description, documenttype), or null. The base class has none. */
    public virtual Map<String, String> suggest(String text) { return null; }

    /** The first line of a text that reads like a title, or null. */
    public virtual String firstLineOf(String text) {
        if (String.isBlank(text)) { return null; }
        for (String l : text.split('\n')) {
            String s = l.normalizeSpace();
            if (s.length() >= 3 && s.length() <= 200) { return s; }
        }
        return null;
    }

    /** The text under a heading, or null. The base class does not look for sections. */
    public virtual String sectionText(String text, String heading) { return null; }

    /** The first sentence of a text, at most max characters. */
    public virtual String firstSentenceOf(String text, Integer max) {
        if (String.isBlank(text)) { return null; }
        String s = text.normalizeSpace();
        Integer dot = s.indexOf('. ');
        if (dot > 0) { s = s.left(dot + 1); }
        return s.left(max);
    }

    /** The category whose template headings the text has, or null. The base class has no templates. */
    public virtual BestFit bestFit(String text) { return null; }

    // ------------------------------------------------------------------------------------------------ numbering

    /** The number prefix for a category: its initials (Work Instruction = WI), one word its first three letters. */
    public virtual String prefixFor(String category) {
        if (String.isBlank(category)) { return 'DOC'; }
        List<String> words = category.trim().split('[^A-Za-z0-9]+');
        String p = '';
        if (words.size() == 1) { p = words[0].left(3); }
        else { for (String w : words) { p += w.left(1); } }
        p = p.toUpperCase();
        return String.isBlank(p) ? 'DOC' : p;
    }

    /** The prefix plus the next free number: POL-000004 when POL-000003 is the highest. */
    public virtual String nextNumber(String prefix) {
        String p = String.isBlank(prefix) ? 'DOC' : prefix.trim().toUpperCase();
        return format(p, new AllDocuments().highest(p) + 1);
    }

    @TestVisible
    static String format(String prefix, Integer n) {
        String num = String.valueOf(n);
        return prefix + '-' + num.leftPad(Math.max(DIGITS, num.length()), '0');
    }

    /** Numbers are checked across all documents, including ones the person cannot see, so none is reused. */
    private without sharing class AllDocuments {
        Integer highest(String prefix) {
            String likeValue = prefix + '-%';
            Pattern pat = Pattern.compile('^' + Pattern.quote(prefix + '-') + '(\\d{1,9})$');
            Integer best = 0;
            for (compliancequest__SQX_Controlled_Document__c d : [
                    SELECT compliancequest__Document_Number__c FROM compliancequest__SQX_Controlled_Document__c
                    WHERE compliancequest__Document_Number__c LIKE :likeValue
                    ORDER BY compliancequest__Document_Number__c DESC LIMIT 2000]) {
                Matcher m = pat.matcher(d.compliancequest__Document_Number__c.trim().toUpperCase());
                if (m.matches()) { best = Math.max(best, Integer.valueOf(m.group(1))); }
            }
            return best;
        }
    }
}
