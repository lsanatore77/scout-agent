# Deploys "Where and When It Was Made" in complaint triage (Workspaces) to dev and runs its tests.
# Run from the project folder:  .\deploy-mfg-location.ps1
$d = "force-app\main\default"
sf project deploy start `
  --source-dir "$d\classes\CqMfgLocation.cls" `
  --source-dir "$d\classes\CqMfgLocationTest.cls" `
  --source-dir "$d\classes\CqQualityScore.cls" `
  --source-dir "$d\classes\CqQualityScoreTest.cls" `
  --source-dir "$d\lwc\cqMfgLocation" `
  --source-dir "$d\lwc\cqComplaintTriage" `
  --source-dir "$d\lwc\cqQualityScore" `
  --source-dir "$d\customMetadata\Quality_Check.Complaint_Triage_Made.md-meta.xml" `
  --source-dir "$d\permissionsets\CQAI_Quality.permissionset-meta.xml" `
  --target-org dev --test-level RunSpecifiedTests --tests CqMfgLocationTest --tests CqQualityScoreTest
