@IsTest
private class CqDemoGuideTest {
    @IsTest
    static void findsNothingForUnknownNumbers() {
        System.assertEquals(0, CqDemoGuide.find(new List<String>{ 'COM-NOPE' }).size());
        System.assertEquals(0, CqDemoGuide.find(null).size());
    }
}
