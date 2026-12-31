# Deploys the Site Scorecard (its own package folder) to dev and runs its tests.
# Run from the project folder:  .\deploy-scorecard.ps1
Push-Location packages\cq-site-scorecard
# The five Audit Score fields moved to CQ.AI Workspaces (Lou, 29 Dec 2026): remove this folder's old copies, if any.
$old = "force-app\main\default\objects"
foreach ($o in "compliancequest__SQX_Audit__c", "compliancequest__SQX_Audit_Checklist__c") {
  if (Test-Path "$old\$o") { Remove-Item "$old\$o" -Recurse -Force }
}
# The dashboard's banner moved to its own package (Lou, 30 Dec 2026): remove this folder's old copy, if any.
if (Test-Path "force-app\main\default\contentassets") { Remove-Item "force-app\main\default\contentassets" -Recurse -Force }
# The nightly scoring uses this code, so it is paused for the deploy and started again after it (Lou, 29 Dec 2026).
sf apex run --file scripts\stop-nightly.apex --target-org dev | Out-Null
sf project deploy start --source-dir force-app --target-org dev --test-level RunSpecifiedTests --tests CqMeasureEngineTest
$deployed = ($LASTEXITCODE -eq 0)
sf apex run --file scripts\start-nightly.apex --target-org dev | Out-Null
$started = ($LASTEXITCODE -eq 0)
Write-Host ""
if ($deployed) { Write-Host "Deploy: Succeeded" -ForegroundColor Green } else { Write-Host "Deploy: Failed. Paste the red text to Claude." -ForegroundColor Red }
if ($started) { Write-Host "Nightly scoring: On" -ForegroundColor Green } else { Write-Host "Nightly scoring: Not started. Tell Claude." -ForegroundColor Red }
Pop-Location
