@IsTest
private class CqDocReviewersTest {
    // The review path itself (CQ's API, reviewers who can read controlled documents) is checked in the sandbox; these cover the
    // refusals that need no CQ data.

    @IsTest
    static void peopleLeavesOutTheCurrentUser() {
        for (CqDocPeople.Person p : CqDocPeople.people()) { System.assertNotEquals(UserInfo.getUserId(), p.id); }
    }

    @IsTest
    static void aReviewNeedsAnExistingDocument() {
        try { CqDocReviewers.requestReview(null, new List<Id>{ UserInfo.getUserId() }, null, null); System.assert(false, 'should refuse'); }
        catch (Exception e) { System.assert(true); }
    }

    @IsTest
    static void aCommentNeedsAnExistingDocument() {
        try { CqDocReviewers.addComment(null, 1, 0.5, 0.5, 'text'); System.assert(false, 'should refuse'); }
        catch (Exception e) { System.assert(true); }
    }
}
