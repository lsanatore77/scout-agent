# Installs both packages the way a customer does, in a new clean org with ComplianceQuest 16 (alias scoreinstall, 7 days):
#   .\test-scorecard-install.ps1     (from the project folder)
# Adds sample scores, builds the dashboard and counts what reached it. Safe to run again: it carries on where it stopped.
# It never touches dev and never releases anything. Everything goes to install-test.log in the project folder.
$ErrorActionPreference = 'Continue'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..\..\..')).Path
Push-Location (Split-Path $PSScriptRoot -Parent)
$log = Join-Path $root 'install-test.log'
Remove-Item $log -ErrorAction SilentlyContinue
$org = 'scoreinstall'
$api = '/services/data/v67.0/wave'
function Log($m, $c = 'Gray') { $line = "$(Get-Date -Format 'HH:mm:ss') $m"; Write-Host $line -ForegroundColor $c; Add-Content -Path $log -Value $line }
function Short($t, $n = 1500) { $s = "$t" -replace '\s+', ' '; return $s.Substring(0, [Math]::Min($n, $s.Length)) }
function SfJson([string[]]$sfArgs) {
    $out = & sf @sfArgs --json 2>$null | Out-String
    try { return $out | ConvertFrom-Json } catch { Log "Could not read the answer: $(Short $out 800)"; return $null }
}
function Rest($path, $bodyFile) {
    $a = @('api', 'request', 'rest', $path, '--target-org', $org)
    if ($bodyFile) { $a += @('--method', 'POST', '--header', 'Content-Type:application/json', '--body', "@$bodyFile") }
    $out = & sf @a 2>&1 | Out-String
    $start = $out.IndexOfAny([char[]]'{[')
    if ($start -ge 0) { try { return $out.Substring($start) | ConvertFrom-Json } catch { } }
    Log "  $path answered: $(Short $out)"
    return $null
}
function Stop-Here($m) { Log $m 'Red'; Log 'Stopped. Tell Claude: it is all in install-test.log.' 'Red'; Pop-Location; exit 1 }
function Give($set, $user) {
    $a = @('org', 'assign', 'permset', '--name', $set, '--target-org', $org)
    if ($user) { $a += @('--on-behalf-of', $user) }
    $r = SfJson $a
    if ($r -and $r.status -eq 0) { return $true }
    # on a second run it is there already, which some CLI versions report as a failure
    if ($r -and ($r | ConvertTo-Json -Depth 6 -Compress) -match 'Duplicate PermissionSetAssignment') { return $true }
    Log "  could not assign ${set}: $(Short $r.message 300)"
    return $false
}
$project = Get-Content sfdx-project.json -Raw | ConvertFrom-Json
$main = $project.packageDirectories[0]

$d = SfJson @('org', 'display', '--target-org', $org)
if ($d -and $d.status -eq 0) { Log 'Step 1 of 6: using the test org from before' }
else {
    Log 'Step 1 of 6: making a clean test org (5 to 15 minutes)'
    $c = SfJson @('org', 'create', 'scratch', '--definition-file', $main.definitionFile, '--no-namespace', '--alias', $org, '--target-dev-hub', 'golden', '--duration-days', '7', '--wait', '60')
    if (-not $c -or $c.status -ne 0) { Stop-Here "Could not make the test org: $(Short $c.message)" }
}

$todo = @($main.dependencies | ForEach-Object { $_.package }) + 'CQ.AI Site Scorecard Analytics@1.0.0-1'
$installed = @()
$il = SfJson @('package', 'installed', 'list', '--target-org', $org)
if ($il -and $il.result) { $installed = @($il.result | ForEach-Object { $_.SubscriberPackageVersionId }) }
foreach ($p in $todo) {
    $id = $project.packageAliases.$p
    if (-not $id) { Stop-Here "No id for $p in sfdx-project.json" }
    if ($installed -contains $id) { Log "Step 2 of 6: $p is already there"; continue }
    Log "Step 2 of 6: installing $p$(if ($p -like 'ComplianceQuest*') { ' (the long one, about 45 minutes)' })"
    $r = SfJson @('package', 'install', '--package', $id, '--target-org', $org, '--wait', '120', '--no-prompt', '--security-type', 'AdminsOnly')
    if (-not $r -or $r.status -ne 0) { Stop-Here "Could not install ${p}: $(Short $r.message)" }
}

Log 'Step 3 of 6: giving access'
$null = Give 'enablement__CQAI_Scorecard_Manager'
if (-not (Give 'EinsteinAnalyticsPlusAdmin')) { $null = Give 'EinsteinAnalyticsAdmin' }
$u = SfJson @('data', 'query', '--query', "SELECT Username FROM User WHERE Profile.Name = 'Analytics Cloud Integration User'", '--target-org', $org)
$iu = @($u.result.records)[0].Username
if (-not $iu) { Stop-Here 'This org has no Analytics Integration User, so CRM Analytics is not on' }
if (-not (Give 'enablement__CQAI_Scorecard_Viewer' $iu)) { Stop-Here 'The Analytics Integration User cannot read the scorecard' }

Log 'Step 4 of 6: adding sample scores'
$x = SfJson @('apex', 'run', '--file', 'scripts/sample-scores.apex', '--target-org', $org)
$xr = if ($x.result) { $x.result } else { $x.data }
if (-not $x -or $x.status -ne 0 -or -not $xr.success) { Stop-Here "The sample scores did not go in: $(Short "$($x.message) $($xr.compileProblem) $($xr.exceptionMessage)")" }

Log 'Step 5 of 6: building the dashboard from the installed package'
$t = Rest "$api/templates"
$tpl = @($t.templates | Where-Object { $_.name -eq 'CQAI_Site_Scorecard' })[0]
if (-not $tpl) { Stop-Here "The template is not listed. Analytics answered: $(Short ($t | ConvertTo-Json -Depth 4 -Compress))" }
Log "  template $($tpl.id), namespace '$($tpl.namespace)'"
$stamp = Get-Date -Format 'HHmmss'
$body = Join-Path $root 'install-test-body.json'
@{ label = "Site Scorecard $stamp"; name = "Site_Scorecard_$stamp"; templateSourceId = $tpl.id } | ConvertTo-Json | Set-Content -Path $body -Encoding ascii
$app = Rest "$api/folders" $body
Remove-Item $body -ErrorAction SilentlyContinue
if (-not $app.id) { Stop-Here "The app was not made: $(Short ($app | ConvertTo-Json -Depth 5 -Compress))" }

Log 'Step 6 of 6: waiting for the app to finish (up to 20 minutes)'
$last = ''
for ($i = 0; $i -lt 60; $i++) {
    Start-Sleep -Seconds 20
    $f = Rest "$api/folders/$($app.id)"
    if (-not $f) { continue }
    if ($f.applicationStatus -ne $last) { $last = $f.applicationStatus; Log "  $last" }
    if ($last -match 'completed|failed|cancelled') { break }
}
$jobs = Rest "$api/dataflowjobs"
foreach ($j in @($jobs.dataflowJobs) | Where-Object { $_ } | Select-Object -First 8) { Log "  job $($j.label): $($j.status) $(Short $j.message 500)" }
$db = Rest "$api/dashboards?folderId=$($app.id)"
foreach ($x in @($db.dashboards) | Where-Object { $_ }) { Log "  dashboard: $($x.label)" }
if ($last -notmatch 'completed') { Log "  $(Short ($f | ConvertTo-Json -Depth 6 -Compress) 3000)"; Stop-Here "The app did not finish: $last" }
if (@($db.dashboards | Where-Object { $_ }).Count -eq 0) { Stop-Here 'The app finished, but it has no dashboard' }
# Did the scores reach the dashboard's dataset?
$rows = $null
$ds = Rest "$api/datasets?folderId=$($app.id)"
$one = @($ds.datasets | Where-Object { $_.currentVersionId })[0]
if ($one) {
    $saql = "q = load `"$($one.id)/$($one.currentVersionId)`"; q = group q by all; q = foreach q generate count() as 'c';"
    @{ query = $saql } | ConvertTo-Json | Set-Content -Path $body -Encoding ascii
    $qr = Rest "$api/query" $body
    Remove-Item $body -ErrorAction SilentlyContinue
    $rows = @($qr.results.records)[0].c
}
Log "  scores in the dashboard: $rows (expected 432)"
if ($rows -ne 432) { Stop-Here 'The dashboard was built, but the sample scores are not all in it' }
$dash = @($db.dashboards | Where-Object { $_ })[0].id
Log 'Both packages install and work in a clean org.' 'Green'
Log 'To see the scorecard:   sf org open --target-org scoreinstall --path "lightning/n/enablement__Site_Scorecard"'
Log "To see the dashboard:   sf org open --target-org scoreinstall --path `"analytics/dashboard/$dash`""
Pop-Location
