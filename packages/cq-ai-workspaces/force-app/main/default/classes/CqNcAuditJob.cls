/**
 * CqNcAuditJob: writes the NC audit trail's triage entries after the save that triggered them (CqNcAuditTriage), in its own
 * transaction. Working out what CQ.AI suggested reads the NC's risk, lots and shipments, which is more than a save that is
 * already creating tasks and investigations should spend; and a trail entry that fails never undoes the triage.
 */
public without sharing class CqNcAuditJob implements Queueable {
    public static final String TRIAGE = 'triage';
    public static final String FIELD_ACTION = 'fieldAction';

    String kind; Id ncId; String risk; Boolean investigate; String decision; String reason;

    public CqNcAuditJob(String kind, Id ncId, String risk, Boolean investigate, String decision, String reason) {
        this.kind = kind; this.ncId = ncId; this.risk = risk; this.investigate = investigate; this.decision = decision; this.reason = reason;
    }

    public void execute(QueueableContext qc) {
        if (kind == TRIAGE) {
            CqNcAudit.triage(ncId, risk, investigate, reason);
        } else if (kind == FIELD_ACTION) {
            try {
                CqTriageController.FieldAction fa = CqTriageController.getGlance(ncId).fieldAction;
                CqNcAudit.fieldAction(ncId, fa.suggestion, fa.suggestionWhy, decision, reason);
            } catch (Exception e) { /* never blocks the work */ }
        }
    }
}
