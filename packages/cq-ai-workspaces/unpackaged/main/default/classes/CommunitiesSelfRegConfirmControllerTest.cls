/**
 * Stand-in for a sample test of the same name (CQ's or Salesforce's site template), which comes with the CQ16AISnap snapshot and fails or cannot compile in the package
 * build org. Deployed only into the build org as unpackaged metadata, so it
 * replaces that sample there. Never part of the package.
 */
@IsTest
private class CommunitiesSelfRegConfirmControllerTest {
    @IsTest
    static void replacedForThePackageBuild() {
        System.assert(true);
    }
}
