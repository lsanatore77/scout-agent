/**
 * CqQmHomeScorecard: the Site Scorecard card on the Quality Home (Lou, 27 Dec 2026).
 *
 * The scorecard is its own package (CQ.AI Site Scorecard). The Quality Home asks it for the summary by name while it runs
 * (CqScorecardSummary, Callable), so CQ.AI Workspaces installs and works without it: no scorecard, or no access to it,
 * means no card. Returns the summary as JSON, or null.
 */
public with sharing class CqQmHomeScorecard {
    @TestVisible static String className = 'CqScorecardSummary';
    @TestVisible static Object mock;   // tests: what the scorecard would answer

    @AuraEnabled
    public static String summary() {
        try {
            Object answer;
            if (Test.isRunningTest() && mock != null) { answer = mock; }
            else {
                Type t = Type.forName(className);
                if (t == null) { return null; }
                Object inst = t.newInstance();
                if (!(inst instanceof Callable)) { return null; }
                answer = ((Callable) inst).call('summary', new Map<String, Object>());
            }
            return answer == null ? null : JSON.serialize(answer);
        } catch (Exception e) {
            return null;   // the card never breaks the Home
        }
    }
}
