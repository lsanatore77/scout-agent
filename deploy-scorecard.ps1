# Deploys the Site Scorecard (its own package folder) to dev and runs its tests.
# Run from the project folder:  .\deploy-scorecard.ps1
Push-Location packages\cq-site-scorecard
sf project deploy start --source-dir force-app --target-org dev --test-level RunSpecifiedTests --tests CqMeasureEngineTest
Pop-Location
