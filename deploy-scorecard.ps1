# Deploys the Site Scorecard, the Record Quality link spacing and the phone fix to dev, and runs the scorecard tests.
# Run from the project folder:  .\deploy-scorecard.ps1
$d = "force-app\main\default"
sf project deploy start `
  --source-dir "$d\objects\Quality_Measure__c" `
  --source-dir "$d\objects\Measure_Target__c" `
  --source-dir "$d\objects\Measure_Result__c" `
  --source-dir "$d\classes\CqMeasureEngine.cls" `
  --source-dir "$d\classes\CqMeasureEngineTest.cls" `
  --source-dir "$d\classes\CqMeasureSetup.cls" `
  --source-dir "$d\classes\CqMeasureJob.cls" `
  --source-dir "$d\classes\CqSiteScorecard.cls" `
  --source-dir "$d\lwc\cqSiteScorecard" `
  --source-dir "$d\tabs\Site_Scorecard.tab-meta.xml" `
  --source-dir "$d\permissionsets\CQAI_Quality.permissionset-meta.xml" `
  --source-dir "$d\permissionsets\CQAI_Scorecard_Manager.permissionset-meta.xml" `
  --source-dir "$d\lwc\cqQualityScore" `
  --source-dir "$d\lwc\cqComplaintWorkspace" `
  --source-dir "$d\applications\Quality.app-meta.xml" `
  --source-dir "$d\applications\Quality_Management.app-meta.xml" `
  --target-org dev --test-level RunSpecifiedTests --tests CqMeasureEngineTest
