/**
 * Tests for CqDocReader, the base file reader that ships in the CQ.AI Workspaces package: file types, messages,
 * no reading, and numbering by the category's initials.
 */
@IsTest
private class CqDocReaderTest {

    static CqDocReader base() { return new CqDocReader(); }

    @IsTest
    static void takesPdfAndWordAndSaysWhatToDoWithOthers() {
        CqDocReader r = base();
        System.assert(r.isSupported('PDF'));
        System.assert(r.isSupported('WORD_X'));
        System.assert(!r.isSupported('EXCEL_X'));
        System.assert(r.isWord('WORD_X'));
        System.assert(!r.isWord('PDF'));
        System.assert(r.unsupportedMessage('old.doc', 'WORD').contains('.docx'));
        System.assert(r.unsupportedMessage(null, 'EXCEL_X').startsWith('That file'));
    }

    @IsTest
    static void theBaseReaderDoesNotReadFiles() {
        CqDocReader r = base();
        System.assertEquals(false, r.canRead());
        CqDocReader.Extraction e = r.extract(null);
        System.assertEquals(false, e.success);
        System.assert(String.isNotBlank(e.message));
        System.assertEquals(null, r.suggest('anything'));
        System.assertEquals(null, r.sectionText('Purpose\nTo test.', 'Purpose'));
        System.assertEquals(null, r.bestFit('Purpose'));
    }

    @IsTest
    static void firstLineAndFirstSentence() {
        CqDocReader r = base();
        System.assertEquals('Cleaning the Line', r.firstLineOf('\n  \nCleaning the Line\nMore text'));
        System.assertEquals(null, r.firstLineOf(''));
        System.assertEquals('This is one.', r.firstSentenceOf('This is one. This is two.', 100));
        System.assertEquals('Short', r.firstSentenceOf('Shorter text', 5));
        System.assertEquals(null, r.firstSentenceOf(null, 10));
    }

    @IsTest
    static void numbersByInitialsAndTheNextFreeNumber() {
        CqDocReader r = base();
        System.assertEquals('WI', r.prefixFor('Work Instruction'));
        System.assertEquals('POL', r.prefixFor('Policy'));
        System.assertEquals('DOC', r.prefixFor(null));
        System.assertEquals('ZZQ-000001', r.nextNumber('zzq'), 'no ZZQ document yet');
        System.assertEquals('DOC-000001', r.nextNumber(null), 'tests see no documents, so the first number');
        System.assertEquals('AB-1234567', CqDocReader.format('AB', 1234567));
    }

    @IsTest
    static void instanceAlwaysGivesAReader() {
        System.assertNotEquals(null, CqDocReader.instance());
    }
}
