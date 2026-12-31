# Puts the scorecard banner in the dashboard's own Analytics app in dev, so Salesforce can make a template from the dashboard.
# Run from the project folder:  .\dashboard-picture.ps1
Push-Location packages\cq-scorecard-analytics
sf project deploy start --source-dir dev-only --target-org dev
$ok = ($LASTEXITCODE -eq 0)
Pop-Location
Write-Host ""
if ($ok) { Write-Host "Picture: Done" -ForegroundColor Green } else { Write-Host "Picture: Failed. Paste the red text to Claude." -ForegroundColor Red }
