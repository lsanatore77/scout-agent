# Deploys CQ.AI Record Quality for nonconformance triage (Workspaces) to dev and runs its tests (Lou, 27 Dec 2026).
# Run from the project folder:  .\deploy-nc-quality.ps1
# Then deploy the scorecard (.\deploy-scorecard.ps1) for its Average NC Record Quality measure.
$d = "force-app\main\default"
sf project deploy start `
  --source-dir "$d\objects\Quality_Score__c\fields\Nonconformance__c.field-meta.xml" `
  --source-dir "$d\objects\Quality_Score__c\fields\Record_Kind__c.field-meta.xml" `
  --source-dir "$d\objects\Quality_Check__mdt\fields\Record_Kind__c.field-meta.xml" `
  --source-dir "$d\classes\CqQualityScore.cls" `
  --source-dir "$d\classes\CqQualityScoreTest.cls" `
  --source-dir "$d\lwc\cqQualityScore" `
  --source-dir "$d\lwc\cqTriageAssistant" `
  --source-dir "$d\customMetadata\Quality_Check.NC_Triage_Description.md-meta.xml" `
  --source-dir "$d\customMetadata\Quality_Check.NC_Triage_Traceable.md-meta.xml" `
  --source-dir "$d\customMetadata\Quality_Check.NC_Triage_Where.md-meta.xml" `
  --source-dir "$d\customMetadata\Quality_Check.NC_Triage_Type.md-meta.xml" `
  --source-dir "$d\customMetadata\Quality_Check.NC_Triage_Quantity.md-meta.xml" `
  --source-dir "$d\customMetadata\Quality_Check.NC_Triage_Dates.md-meta.xml" `
  --source-dir "$d\customMetadata\Quality_Check.NC_Triage_Containment.md-meta.xml" `
  --source-dir "$d\permissionsets\CQAI_Quality.permissionset-meta.xml" `
  --target-org dev --test-level RunSpecifiedTests --tests CqQualityScoreTest
