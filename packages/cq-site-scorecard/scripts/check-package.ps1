# Tests the Site Scorecard the way the package build does, in a clean test org, before spending a build:
#   .\check-scorecard-package.ps1     (from the project folder)
# It makes a fresh scratch org (alias scorecheck, reused for 2 days), installs ComplianceQuest 16, deploys the scorecard,
# gives the test user its two permission sets, and runs every test with coverage. It never builds or releases anything.
# Everything goes to scorecard-check.log in the project folder (raw results: scorecard-tests.json).
$ErrorActionPreference = 'Continue'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..\..\..')).Path
Push-Location (Split-Path $PSScriptRoot -Parent)
$log = Join-Path $root 'scorecard-check.log'
Remove-Item $log -ErrorAction SilentlyContinue
function Log($m, $c = 'Gray') { $line = "$(Get-Date -Format 'HH:mm:ss') $m"; Write-Host $line -ForegroundColor $c; Add-Content -Path $log -Value $line }
function SfJson([string[]]$sfArgs) {
    $out = & sf @sfArgs --json 2>$null | Out-String
    try { return $out | ConvertFrom-Json } catch { Log "Could not read the answer: $($out.Substring(0, [Math]::Min(800, $out.Length)))"; return $null }
}
function Stop-Here($m) { Log $m 'Red'; Log 'Stopped. Tell Claude: it is all in scorecard-check.log.' 'Red'; Pop-Location; exit 1 }

# The dashboard's banner moved to its own package (Lou, 30 Dec 2026): remove this folder's old copy, if any.
$old = 'force-app\main\default\contentassets'
if (Test-Path $old) { Remove-Item $old -Recurse -Force }

$org = 'scorecheck'
$project = Get-Content sfdx-project.json -Raw | ConvertFrom-Json
$main = $project.packageDirectories[0]

$d = SfJson @('org', 'display', '--target-org', $org)
if ($d -and $d.status -eq 0) { Log 'Step 1 of 4: using the test org from before' }
else {
    Log 'Step 1 of 4: making a clean test org (5 to 15 minutes)'
    $c = SfJson @('org', 'create', 'scratch', '--definition-file', $main.definitionFile, '--alias', $org, '--target-dev-hub', 'golden', '--duration-days', '2', '--wait', '60')
    if (-not $c -or $c.status -ne 0) { Stop-Here "Could not make the test org: $($c.message)" }
}

$installed = @()
$il = SfJson @('package', 'installed', 'list', '--target-org', $org)
if ($il -and $il.result) { $installed = @($il.result | ForEach-Object { $_.SubscriberPackageVersionId }) }
foreach ($dep in $main.dependencies) {
    $id = $project.packageAliases.($dep.package)
    if ($installed -contains $id) { Log "Step 2 of 4: $($dep.package) is already there"; continue }
    Log "Step 2 of 4: installing $($dep.package) (this is the long one)"
    $r = SfJson @('package', 'install', '--package', $id, '--target-org', $org, '--wait', '120', '--no-prompt', '--security-type', 'AdminsOnly')
    if (-not $r -or $r.status -ne 0) { Stop-Here "Could not install $($dep.package): $($r.message)" }
}

Log 'Step 3 of 4: putting the scorecard in'
$dep = SfJson @('project', 'deploy', 'start', '--source-dir', 'force-app', '--target-org', $org, '--wait', '60', '--ignore-conflicts')
if (-not $dep -or $dep.status -ne 0) {
    $f = $dep.result.details.componentFailures
    if (-not $f) { $f = $dep.data.details.componentFailures }
    foreach ($x in @($f) | Select-Object -First 40) { Log "  $($x.componentType) $($x.fullName): $($x.problem)" }
    Stop-Here "The scorecard did not go in: $($dep.message)"
}
$a = @('org', 'assign', 'permset', '--target-org', $org)
foreach ($s in @($main.apexTestAccess.permissionSets)) { $a += @('--name', $s) }
$ps = SfJson $a
Log "  permission sets assigned (status $($ps.status))"

Log 'Step 4 of 4: running the tests'
$raw = & sf apex run test --class-names CqMeasureEngineTest --code-coverage --wait 60 --target-org $org --json 2>$null | Out-String
Set-Content -Path (Join-Path $root 'scorecard-tests.json') -Value $raw
try { $t = $raw | ConvertFrom-Json } catch { Stop-Here 'Could not read the test results (scorecard-tests.json)' }
$sum = $t.result.summary
Log "  tests: $($sum.passing) passed, $($sum.failing) failed"
foreach ($x in @($t.result.tests | Where-Object { $_.Outcome -ne 'Pass' })) {
    $msg = "$($x.Message)" -replace '\s+', ' '
    Log "  FAILED $($x.FullName): $($msg.Substring(0, [Math]::Min(400, $msg.Length)))" 'Red'
}
$lines = 0; $covered = 0
foreach ($c in @($t.result.coverage.coverage | Where-Object { $_.name -like 'Cq*' })) {
    $lines += $c.totalLines; $covered += $c.totalCovered
    Log "  $($c.name): $($c.coveredPercent)%"
}
$pct = if ($lines -gt 0) { [Math]::Round(100 * $covered / $lines) } else { 0 }
if ($sum.failing -gt 0) { Stop-Here "$($sum.failing) tests failed" }
if ($pct -lt 75) { Stop-Here "The tests cover $pct%, and a release needs 75%" }
Log "Ready to package: every test passed, $pct% covered." 'Green'
Pop-Location
