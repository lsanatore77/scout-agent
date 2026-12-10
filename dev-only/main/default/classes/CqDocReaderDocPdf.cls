/**
 * CqDocReaderDocPdf: New Document's file reader the Controlled Document Agent's way, for orgs that have the agent's
 * classes unmanaged (dev, cqse-golden--dev). Lives in dev-only/, NOT in the CQ.AI Workspaces package: the agent's
 * classes are in their own managed package (Enablement - Document Agent) and are not callable from another package.
 * CqDocReader.instance() finds this class by name when it is in the org; without it, New Document does not read files.
 *
 * Deploy to dev after CqDocReader:  sf project deploy start --source-dir dev-only --target-org dev
 */
public with sharing class CqDocReaderDocPdf extends CqDocReader {

    public override Boolean isSupported(String fileType) { return DocPdfDocxReader.isSupported(fileType); }

    public override Boolean isWord(String fileType) { return DocPdfDocxReader.isWord(fileType); }

    public override String unsupportedMessage(String fileName, String fileType) { return DocPdfDocxReader.unsupportedMessage(fileName, fileType); }

    public override Boolean canRead() { return true; }

    /** Word in Apex, PDF by Google Vision, as the agent's flow does. */
    public override Extraction extract(Id contentVersionId) {
        GoogleVisionPdfService.Extraction ex = GoogleVisionPdfService.extract(contentVersionId);
        Extraction e = new Extraction();
        e.success = ex.success; e.text = ex.text; e.message = ex.message;
        return e;
    }

    /** The agent's prompt template answers (title, description, documenttype), or null when it gave none. */
    public override Map<String, String> suggest(String text) {
        DocPdfAiSuggestions.Result ai = DocPdfAiSuggestions.suggest(text);
        if (ai == null || !ai.used) { return null; }
        Map<String, String> out = new Map<String, String>();
        for (String k : new List<String>{ 'title', 'description', 'documenttype' }) { out.put(k, ai.get(k)); }
        return out;
    }

    public override String firstLineOf(String text) { return DocPdfFieldParser.firstLineOf(text); }

    public override String sectionText(String text, String heading) { return DocPdfFieldParser.sectionText(text, heading); }

    public override String firstSentenceOf(String text, Integer max) { return DocPdfFieldParser.firstSentenceOf(text, max); }

    public override BestFit bestFit(String text) {
        DocPdfNumbering.BestFit bf = DocPdfNumbering.bestFit(text);
        if (bf == null) { return null; }
        BestFit b = new BestFit();
        b.category = bf.category; b.found = bf.found; b.total = bf.total;
        return b;
    }

    /** The agent's numbering: the category's Category Templates line, else its initials. */
    public override String prefixFor(String category) { return DocPdfNumbering.prefixFor(category); }

    public override String nextNumber(String prefix) { return DocPdfNumbering.nextNumber(prefix); }
}
