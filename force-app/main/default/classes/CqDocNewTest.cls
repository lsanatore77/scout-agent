@IsTest
private class CqDocNewTest {
    @IsTest
    static void prefixFollowsTheCategory() {
        System.assertEquals('POL', CqDocNew.prefixOf('Policy'));
        System.assertEquals('PROC', CqDocNew.prefixOf('Procedure'));
        System.assertEquals('WI', CqDocNew.prefixOf('Work Instruction'));
        System.assertEquals('DOC', CqDocNew.prefixOf('Anything Else'));
        System.assertEquals('DOC', CqDocNew.prefixOf(null));
    }

    @IsTest
    static void nextNumberIsSixDigitsAfterTheHighest() {
        String first = CqDocNew.nextNumber('Policy');
        System.assert(Pattern.matches('POL-\\d{6}', first), first);
    }

    @IsTest
    static void aTitleIsRequired() {
        try { CqDocNew.create(' ', 'Policy', null, null, null, null); System.assert(false, 'should refuse'); }
        catch (AuraHandledException e) { System.assert(true); }
    }
}
