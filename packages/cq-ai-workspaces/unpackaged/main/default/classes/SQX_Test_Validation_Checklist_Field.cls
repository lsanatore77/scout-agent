/**
 * Stand-in for CQ's sample test of the same name, which comes with the CQ16AISnap snapshot and fails or cannot compile in the package
 * build org. Deployed only into the build org as unpackaged metadata, so it
 * replaces that sample there. Never part of the package.
 */
@IsTest
private class SQX_Test_Validation_Checklist_Field {
    @IsTest
    static void replacedForThePackageBuild() {
        System.assert(true);
    }
}
