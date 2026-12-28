# Audit Workspace, Conduct (Lou, 27 Dec 2026): our audit record page in the Quality apps, in the workspace frame,
# with the opening and closing meetings as Events (Audit Meeting field on Activity).
# Run from the project folder:  .\deploy-audit-workspace.ps1
$d = "force-app\main\default"
sf project deploy start `
  --source-dir "$d\objects\Activity\fields\Audit_Meeting__c.field-meta.xml" `
  --source-dir "$d\objects\Activity\fields\Audit_Meeting_Held__c.field-meta.xml" `
  --source-dir "$d\objects\Activity\fields\Audit_Agenda_Covered__c.field-meta.xml" `
  --source-dir "$d\objects\Audit_Meeting_Attendee__c" `
  --source-dir "$d\objects\Audit_Checklist_Assignment__c\fields\Submitted_On__c.field-meta.xml" `
  --source-dir "$d\classes\CqAuditConduct.cls" `
  --source-dir "$d\classes\CqAuditConductTest.cls" `
  --source-dir "$d\lwc\cqAuditWorkspace" `
  --source-dir "$d\flexipages\CQAI_Audit_Workspace_Page.flexipage-meta.xml" `
  --source-dir "$d\applications\Quality.app-meta.xml" `
  --source-dir "$d\applications\Quality_Management.app-meta.xml" `
  --source-dir "$d\permissionsets\CQAI_Quality.permissionset-meta.xml" `
  --target-org dev --test-level RunSpecifiedTests --tests CqAuditConductTest
