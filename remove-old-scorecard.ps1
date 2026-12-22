# Removes the OLD Site Scorecard files from the main force-app, and the retired site text fields (22 Dec 2026).
# The scorecard now lives only in packages\cq-site-scorecard. Run once, after .\deploy-scorecard.ps1 works.
# Run from the project folder:  .\remove-old-scorecard.ps1
if (-not (Test-Path "packages\cq-site-scorecard\force-app\main\default\classes\CqMeasureEngine.cls")) {
    Write-Host "Stopped: the new scorecard folder is missing, so nothing was removed."; exit 1
}
$d = "force-app\main\default"
$old = @(
  "$d\classes\CqMeasureEngine.cls", "$d\classes\CqMeasureEngine.cls-meta.xml",
  "$d\classes\CqMeasureEngineTest.cls", "$d\classes\CqMeasureEngineTest.cls-meta.xml",
  "$d\classes\CqMeasureJob.cls", "$d\classes\CqMeasureJob.cls-meta.xml",
  "$d\classes\CqMeasureSetup.cls", "$d\classes\CqMeasureSetup.cls-meta.xml",
  "$d\classes\CqSiteScorecard.cls", "$d\classes\CqSiteScorecard.cls-meta.xml",
  "$d\lwc\cqSiteScorecard",
  "$d\objects\Quality_Measure__c", "$d\objects\Measure_Target__c", "$d\objects\Measure_Result__c",
  "$d\tabs\Site_Scorecard.tab-meta.xml",
  "$d\permissionsets\CQAI_Scorecard_Manager.permissionset-meta.xml",
  # 22 Dec 2026: sites are now Site lookups, so the old site text fields are gone from the scorecard
  "packages\cq-site-scorecard\force-app\main\default\objects\Measure_Target__c\fields\Site__c.field-meta.xml",
  "packages\cq-site-scorecard\force-app\main\default\objects\Measure_Result__c\fields\Site__c.field-meta.xml"
)
foreach ($p in $old) { if (Test-Path $p) { Remove-Item $p -Recurse -Force; Write-Host "removed $p" } }
Write-Host "Done. The scorecard is now only in packages\cq-site-scorecard."
