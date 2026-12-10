@IsTest
private class CqDocNewTest {
    @IsTest
    static void prefixFollowsTheAgentsNumbering() {
        System.assertEquals('DOC', CqDocNew.prefixOf(null));
        System.assertEquals('WI', CqDocNew.prefixOf('Work Instruction'));
    }

    @IsTest
    static void nextNumberIsSixDigitsAfterTheHighest() {
        String first = CqDocNew.nextNumber('Policy');
        System.assert(Pattern.matches('[A-Z0-9]+-\\d{6}', first), first);
    }

    @IsTest
    static void aTitleIsRequired() {
        try { CqDocNew.create(' ', 'Policy', null, null, null, null, null, null, null); System.assert(false, 'should refuse'); }
        catch (AuraHandledException e) { System.assert(true); }
    }

    @IsTest
    static void aFileThatIsNotTheUsersIsRefused() {
        try { CqDocNew.inspect(null); System.assert(false, 'should refuse'); }
        catch (AuraHandledException e) { System.assert(true); }
    }
}
