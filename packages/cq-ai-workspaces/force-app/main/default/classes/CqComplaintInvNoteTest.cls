@IsTest
private class CqComplaintInvNoteTest {
    @IsTest
    static void saysWhatIsStillOpen() {
        System.assertEquals('PHR-000012 is still Draft', CqComplaintInvNote.note('PHR-000012', 'Draft'));
        System.assertEquals('PHR-000012 is still open', CqComplaintInvNote.note('PHR-000012', null));
        System.assertEquals(null, CqComplaintInvNote.note('PHR-000012', 'Completed'));
        System.assertEquals(null, CqComplaintInvNote.note('PHR-000012', 'Complete'));
    }

    @IsTest
    static void nothingWithoutAComplaint() {
        System.assertEquals(null, CqComplaintInvNote.phrNote(null));
        System.assertEquals(null, CqComplaintInvNote.phrNote('a2NW4000000ZvxtMAC'), 'no such investigation here');
    }
}
