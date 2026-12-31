# Audit Workspace, Conduct (Lou, 27 Dec 2026): our audit record page in the Quality apps, in the workspace frame,
# with the opening and closing meetings as Events (Audit Meeting field on Activity). Report workspace (29 Dec 2026)
# beside it on the same page (cqAuditWorkspaces: Change Workspace).
# Run from the project folder:  .\deploy-audit-workspace.ps1
$d = "force-app\main\default"
sf project deploy start `
  --source-dir "$d\objects\Activity\fields\Audit_Meeting__c.field-meta.xml" `
  --source-dir "$d\objects\Activity\fields\Audit_Meeting_Held__c.field-meta.xml" `
  --source-dir "$d\objects\Activity\fields\Audit_Agenda_Covered__c.field-meta.xml" `
  --source-dir "$d\objects\Audit_Meeting_Attendee__c" `
  --source-dir "$d\objects\Audit_Checklist_Assignment__c\fields\Submitted_On__c.field-meta.xml" `
  --source-dir "$d\objects\compliancequest__SQX_Finding__c\fields\Closing_Outcome__c.field-meta.xml" `
  --source-dir "$d\objects\compliancequest__SQX_Finding__c\fields\Closing_Note__c.field-meta.xml" `
  --source-dir "$d\objects\compliancequest__SQX_Audit_Checklist__c\fields\Audit_Answered__c.field-meta.xml" `
  --source-dir "$d\objects\compliancequest__SQX_Audit_Checklist__c\fields\Audit_Points__c.field-meta.xml" `
  --source-dir "$d\objects\compliancequest__SQX_Audit__c\fields\Audit_Points_Earned__c.field-meta.xml" `
  --source-dir "$d\objects\compliancequest__SQX_Audit__c\fields\Audit_Questions_Answered__c.field-meta.xml" `
  --source-dir "$d\objects\compliancequest__SQX_Audit__c\fields\Audit_Score__c.field-meta.xml" `
  --source-dir "$d\permissionsets\CQAI_Base.permissionset-meta.xml" `
  --source-dir "$d\classes\CqAuditConduct.cls" `
  --source-dir "$d\classes\CqAuditConductTest.cls" `
  --source-dir "$d\classes\CqAuditReport.cls" `
  --source-dir "$d\classes\CqAuditReportTest.cls" `
  --source-dir "$d\classes\CqAuditReportPdf.cls" `
  --source-dir "$d\pages\CqAuditReportPdf.page" `
  --source-dir "$d\classes\CqAuditSignable.cls" `
  --source-dir "$d\classes\CqEsigBridge.cls" `
  --source-dir "$d\classes\CqApprovals.cls" `
  --source-dir "$d\classes\CqApprovalsTest.cls" `
  --source-dir "$d\lwc\cqQmHome" `
  --source-dir "$d\lwc\cqAuditWorkspace" `
  --source-dir "$d\lwc\cqAuditReportWorkspace" `
  --source-dir "$d\lwc\cqAuditWorkspaces" `
  --source-dir "$d\flexipages\CQAI_Audit_Workspace_Page.flexipage-meta.xml" `
  --source-dir "$d\applications\Quality.app-meta.xml" `
  --source-dir "$d\applications\Quality_Management.app-meta.xml" `
  --source-dir "$d\permissionsets\CQAI_Quality.permissionset-meta.xml" `
  --target-org dev --test-level RunSpecifiedTests --tests CqAuditConductTest --tests CqAuditReportTest --tests CqApprovalsTest --tests CqEsigBridgeTest
