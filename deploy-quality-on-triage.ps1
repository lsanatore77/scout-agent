# Record Quality also for work done in CQ's standard screens (Lou, 27 Dec 2026): when a complaint or NC leaves Triage it is
# scored in the background. Run from the project folder:  .\deploy-quality-on-triage.ps1
$d = "force-app\main\default"
sf project deploy start `
  --source-dir "$d\classes\CqQualityScoreJob.cls" `
  --source-dir "$d\classes\CqQualityScoreJobTest.cls" `
  --source-dir "$d\triggers\CqQualityScoreNc.trigger" `
  --source-dir "$d\triggers\CqQualityScoreComplaint.trigger" `
  --target-org dev --test-level RunSpecifiedTests --tests CqQualityScoreJobTest --tests CqQualityScoreTest
