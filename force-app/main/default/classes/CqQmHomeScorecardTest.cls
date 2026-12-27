@IsTest
private class CqQmHomeScorecardTest {
    @TestSetup static void access() { CqTestAccess.grant(); }   /* fresh orgs: see CqTestAccess */

    @IsTest
    static void noScorecardMeansNoCard() {
        CqQmHomeScorecard.className = 'NoSuchClassAnywhere';
        System.assertEquals(null, CqQmHomeScorecard.summary());
        CqQmHomeScorecard.className = 'CqQmHomeScorecard';   // there, but not a Callable
        System.assertEquals(null, CqQmHomeScorecard.summary());
    }

    @IsTest
    static void theScorecardsAnswerIsPassedOn() {
        CqQmHomeScorecard.mock = new Map<String, Object>{ 'sites' => new List<Object>(), 'more' => 0 };
        String json = CqQmHomeScorecard.summary();
        System.assert(json.contains('"more":0'), json);
    }

    @IsTest
    static void theRealScorecardWhenInstalled() {
        // with the scorecard package in the org this asks it; without it, no card. Either way it never throws.
        String json = CqQmHomeScorecard.summary();
        System.assert(json == null || json.startsWith('{'));
    }
}
