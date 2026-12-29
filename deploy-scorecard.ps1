# Deploys the Site Scorecard (its own package folder) to dev and runs its tests.
# Run from the project folder:  .\deploy-scorecard.ps1
Push-Location packages\cq-site-scorecard
# The five Audit Score fields moved to CQ.AI Workspaces (Lou, 29 Dec 2026): remove this folder's old copies, if any.
$old = "force-app\main\default\objects"
foreach ($o in "compliancequest__SQX_Audit__c", "compliancequest__SQX_Audit_Checklist__c") {
  if (Test-Path "$old\$o") { Remove-Item "$old\$o" -Recurse -Force }
}
sf project deploy start --source-dir force-app --target-org dev --test-level RunSpecifiedTests --tests CqMeasureEngineTest
Pop-Location
