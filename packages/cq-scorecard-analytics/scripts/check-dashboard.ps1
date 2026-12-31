# Tests the dashboard template in the clean test org that check-scorecard-package.ps1 made (alias scorecheck):
#   .\check-scorecard-dashboard.ps1     (from the project folder)
# It turns on CRM Analytics there, puts the template in, builds an app from it and waits for the app to finish.
# It never touches dev and never builds a package. Everything goes to dashboard-check.log in the project folder.
$ErrorActionPreference = 'Continue'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..\..\..')).Path
Push-Location (Split-Path $PSScriptRoot -Parent)
$log = Join-Path $root 'dashboard-check.log'
Remove-Item $log -ErrorAction SilentlyContinue
$org = 'scorecheck'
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
function Stop-Here($m) { Log $m 'Red'; Log 'Stopped. Tell Claude: it is all in dashboard-check.log.' 'Red'; Pop-Location; exit 1 }
function Deploy($dir) {
    $r = SfJson @('project', 'deploy', 'start', '--source-dir', $dir, '--target-org', $org, '--wait', '30', '--ignore-conflicts')
    if ($r -and $r.status -eq 0) { return $true }
    $f = $r.result.details.componentFailures
    if (-not $f) { $f = $r.data.details.componentFailures }
    foreach ($x in @($f) | Where-Object { $_ } | Select-Object -First 20) { Log "  $($x.componentType) $($x.fullName): $(Short $x.problem)" }
    if ($r.message) { Log "  $(Short $r.message)" }
    return $false
}

$d = SfJson @('org', 'display', '--target-org', $org)
if (-not $d -or $d.status -ne 0) { Stop-Here 'The test org is gone. Run .\check-scorecard-package.ps1 first.' }

Log 'Step 1 of 4: turning on CRM Analytics in the test org'
if (-not (Deploy 'test-setup')) { Log '  The setting did not go in; it may be on already, so carrying on' }
$given = $false
foreach ($p in @('EinsteinAnalyticsPlusAdmin', 'EinsteinAnalyticsAdmin')) {
    $r = SfJson @('org', 'assign', 'permset', '--name', $p, '--target-org', $org)
    if ($r -and $r.status -eq 0) { $given = $true; Log "  you have $p"; break }
}
if (-not $given) { Log '  Could not give the test user an Analytics permission set' }
$u = SfJson @('data', 'query', '--query', "SELECT Username FROM User WHERE Profile.Name = 'Analytics Cloud Integration User'", '--target-org', $org)
$iu = @($u.result.records)[0].Username
if ($iu) {
    $r = SfJson @('org', 'assign', 'permset', '--name', 'CQAI_Scorecard_Viewer', '--on-behalf-of', $iu, '--target-org', $org)
    Log "  the Analytics Integration User can read the scorecard (status $($r.status))"
} else { Log '  No Analytics Integration User yet' }

Log 'Step 2 of 4: putting the dashboard template in'
# Salesforce sends one empty, unused file with every retrieve; an empty file is not valid JSON
Get-ChildItem 'force-app\main\default\waveTemplates' -Recurse -File | Where-Object { $_.Length -eq 0 } | Remove-Item -Force
if (-not (Deploy 'force-app')) { Stop-Here 'The template did not go in' }

Log 'Step 3 of 4: building the dashboard app from the template'
$t = Rest "$api/templates"
$tpl = @($t.templates | Where-Object { $_.name -eq 'CQAI_Site_Scorecard' })[0]
if (-not $tpl) { Stop-Here "The template is not listed. Analytics answered: $(Short ($t | ConvertTo-Json -Depth 4 -Compress))" }
Log "  template $($tpl.id), namespace '$($tpl.namespace)'"
$stamp = Get-Date -Format 'HHmmss'
$body = Join-Path $root 'dashboard-check-body.json'
@{ label = "Scorecard check $stamp"; name = "Scorecard_check_$stamp"; templateSourceId = $tpl.id } | ConvertTo-Json | Set-Content -Path $body -Encoding ascii
$app = Rest "$api/folders" $body
Remove-Item $body -ErrorAction SilentlyContinue
if (-not $app.id) { Stop-Here "The app was not made: $(Short ($app | ConvertTo-Json -Depth 5 -Compress))" }

Log 'Step 4 of 4: waiting for the app to finish (up to 20 minutes)'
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
Log 'Dashboard works: the app was built from the template in a clean org.' 'Green'
Pop-Location
