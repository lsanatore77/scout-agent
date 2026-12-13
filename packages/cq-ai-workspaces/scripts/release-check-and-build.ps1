# One command, no babysitting:
#   powershell -ExecutionPolicy Bypass -File scripts\release-check-and-build.ps1
# Run it from packages\cq-ai-workspaces. It:
#   1. makes a fresh scratch org like the package build's (alias cqcheck; reused if it already exists),
#   2. installs CQ's 8 packages, deploys our code, assigns the test permission sets,
#   3. runs every test with coverage,
#   4. if no unexpected test fails, starts the package build (about 2 hours) and reports its coverage.
# Everything goes to release-run.log in this folder (raw results: check-tests.json, build-result.json).
# It never promotes and never installs anywhere: those stay manual.

$ErrorActionPreference = 'Continue'
Set-Location (Split-Path $PSScriptRoot -Parent)
$log = Join-Path (Get-Location) 'release-run.log'
Remove-Item $log -ErrorAction SilentlyContinue
function Log($m) { $line = "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') $m"; Write-Host $line; Add-Content -Path $log -Value $line }
function SfJson([string[]]$sfArgs) {
    $out = & sf @sfArgs --json 2>$null | Out-String
    try { return $out | ConvertFrom-Json } catch { Log "Could not read sf output: $($out.Substring(0, [Math]::Min(800, $out.Length)))"; return $null }
}

$hub = 'golden'
$org = 'cqcheck'
# Tests that need our permission set groups, which cannot be deployed into a namespaced scratch org.
# Their failures here are reported but do not stop the build (the package build has the groups).
$groupTests = @('CqCloseFlowTest', 'CqCloserTest', 'CqGuardTest', 'CqInvestigationWorkspaceTest', 'CqRoleAccessTest', 'CqTriageNextTest')
$project = Get-Content sfdx-project.json -Raw | ConvertFrom-Json
$main = $project.packageDirectories[0]

Log "START release check (folder $(Get-Location))"

# 1. Scratch org
$d = SfJson @('org', 'display', '--target-org', $org)
if ($d -and $d.status -eq 0) {
    Log "Step 1: reusing scratch org $org ($($d.result.username))"
} else {
    Log "Step 1: creating scratch org $org (5-15 minutes)"
    $c = SfJson @('org', 'create', 'scratch', '--definition-file', $main.definitionFile, '--alias', $org, '--target-dev-hub', $hub, '--duration-days', '2', '--wait', '60')
    if (-not $c -or $c.status -ne 0) { Log "FAILED creating the scratch org: $($c.message)"; Log 'STOP'; exit 1 }
    Log "  created $($c.result.username)"
}

# 2. CQ packages, in order
$installed = @()
$il = SfJson @('package', 'installed', 'list', '--target-org', $org)
if ($il -and $il.result) { $installed = @($il.result | ForEach-Object { $_.SubscriberPackageVersionId }) }
foreach ($dep in $main.dependencies) {
    $id = $project.packageAliases.($dep.package)
    if ($installed -contains $id) { Log "Step 2: already installed $($dep.package)"; continue }
    Log "Step 2: installing $($dep.package) ($id)"
    $r = SfJson @('package', 'install', '--package', $id, '--target-org', $org, '--wait', '90', '--no-prompt', '--security-type', 'AdminsOnly')
    if (-not $r -or $r.status -ne 0) { Log "FAILED installing $($dep.package): $($r.message)"; Log 'STOP'; exit 1 }
}

# 3. Deploy our code (permission set groups held aside), as the package build does
$psg = 'force-app\main\default\permissionsetgroups'
$hold = Join-Path $env:TEMP 'cqcheck_psg_hold'
Remove-Item $hold -Recurse -Force -ErrorAction SilentlyContinue
if (Test-Path $psg) { Move-Item $psg $hold }
try {
    Log 'Step 3: deploying force-app and unpackaged (10-20 minutes)'
    $dep = SfJson @('project', 'deploy', 'start', '--source-dir', 'force-app', '--source-dir', 'unpackaged', '--target-org', $org, '--wait', '60', '--ignore-conflicts')
} finally {
    if (Test-Path $hold) { Move-Item $hold $psg }
}
if (-not $dep -or $dep.status -ne 0) {
    Log "FAILED deploying: $($dep.message)"
    $f = $dep.result.details.componentFailures
    if (-not $f) { $f = $dep.data.details.componentFailures }
    foreach ($x in @($f) | Select-Object -First 40) { Log "  $($x.componentType) $($x.fullName): $($x.problem)" }
    Log 'STOP'; exit 1
}

# 4. Test permission sets (sfdx-project apexTestAccess)
$sets = @($main.apexTestAccess.permissionSets)
$a = @('org', 'assign', 'permset', '--target-org', $org)
foreach ($s in $sets) { $a += @('--name', $s) }
$ps = SfJson $a
Log "Step 4: assigned test permission sets (status $($ps.status))"

# 5. All tests with coverage
Log 'Step 5: running all tests with coverage (20-40 minutes)'
$raw = & sf apex run test --test-level RunLocalTests --code-coverage --wait 180 --target-org $org --json 2>$null | Out-String
Set-Content -Path check-tests.json -Value $raw
try { $t = $raw | ConvertFrom-Json } catch { Log 'FAILED reading the test results (see check-tests.json)'; Log 'STOP'; exit 1 }
$sum = $t.result.summary
Log "  tests ran $($sum.testsRan), passed $($sum.passing), failed $($sum.failing), org coverage $($sum.orgWideCoverage)"
$unexpected = 0
foreach ($x in @($t.result.tests | Where-Object { $_.Outcome -ne 'Pass' })) {
    $cls = $x.ApexClass.Name
    $tag = if ($groupTests -contains $cls) { 'expected here' } else { $unexpected++; 'FAIL' }
    $msg = "$($x.Message)" -replace '\s+', ' '
    Log "  [$tag] $($x.FullName): $($msg.Substring(0, [Math]::Min(300, $msg.Length)))"
}
if ($unexpected -gt 0) { Log "STOP: $unexpected unexpected test failures, no build started"; exit 1 }

# 6. The package build
Log 'Step 6: no unexpected failures, starting the package build (about 2 hours)'
$braw = & sf package version create --package $main.package --installation-key-bypass --code-coverage --wait 180 --target-dev-hub $hub --json 2>$null | Out-String
Set-Content -Path build-result.json -Value $braw
try { $b = $braw | ConvertFrom-Json } catch { Log 'FAILED reading the build result (see build-result.json)'; Log 'STOP'; exit 1 }
if ($b.status -ne 0 -or $b.result.Status -ne 'Success') {
    Log "BUILD FAILED: $($b.message)"
    foreach ($e in @($b.result.Error)) { if ($e) { Log "  $e" } }
    Log 'STOP'; exit 1
}
$v = $b.result.SubscriberPackageVersionId
Log "BUILD OK: version $v"
$rep = SfJson @('package', 'version', 'report', '--package', $v, '--target-dev-hub', $hub)
Log "  code coverage $($rep.result.CodeCoverage.apexCodeCoveragePercentage)%, passed check: $($rep.result.HasPassedCodeCoverageCheck)"
Log 'DONE: ready to promote (ask Claude first)'
