@IsTest
private class AskCqAgentsTest {

    @IsTest
    static void unknownAgent() {
        System.assertEquals(null, AskCqAgents.idFor(''), 'a blank name is not looked up');
        // In an org without agents (the package build org) BotDefinition cannot be queried at all: that also means no agent.
        Id found;
        try { found = AskCqAgents.idFor('No_Such_Agent_Here'); } catch (QueryException e) { found = null; }
        System.assertEquals(null, found);
    }
}
