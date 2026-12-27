# The Site Scorecard card on the Quality Home (Lou, 27 Dec 2026). Deploys the scorecard first (its summary), then the Home.
# Run from the project folder:  .\deploy-home-scorecard.ps1
.\deploy-scorecard.ps1
$d = "force-app\main\default"
sf project deploy start `
  --source-dir "$d\classes\CqQmHomeScorecard.cls" `
  --source-dir "$d\classes\CqQmHomeScorecardTest.cls" `
  --source-dir "$d\lwc\cqQmHome" `
  --source-dir "$d\permissionsets\CQAI_Quality.permissionset-meta.xml" `
  --source-dir "$d\permissionsets\CQAI_Quality_Home.permissionset-meta.xml" `
  --target-org dev --test-level RunSpecifiedTests --tests CqQmHomeScorecardTest --tests CqQmHomeTest
