# THE SLOW TESTS (tag `slow`), which the full suite leaves out:
#
#   pwsh tool/run_slow_suite.ps1                     both parts, below
#   pwsh tool/run_slow_suite.ps1 -Part timing        only "how fast is it"
#   pwsh tool/run_slow_suite.ps1 -Part chaos -Seeds 200 -From 4000
#
# - timing: every test that measures time (large shops, the demo shop, the
#   migration of a large database). Run it with NOTHING ELSE running on the
#   machine: a busy machine fails them for no reason.
# - chaos: the sync chaos (a shop of several devices with cuts, restarts, a
#   moved main device…) and the card-lease chaos, -Seeds days of each
#   starting at -From, every feature on. REQUIRED BEFORE A CUSTOMER GETS A
#   VERSION THAT CHANGED THE SYNC: at least 200 seeds in all, with a -From
#   no run used before (write the range down). A seed that fails fails every
#   time: run it alone with -Seeds 1 -From <seed>.
#
# Logs: build\slow-<part>-<time>.log. Hung (no new line for 15 minutes) =
# stopped and reported, as in the full suite.
#
# Exit code: 0 all passed, 1 something failed, 124 something hung.

[CmdletBinding()]
param(
    [ValidateSet('all', 'timing', 'chaos')]
    [string]$Part = 'all',
    [int]$Seeds = 20,
    [int]$From = 100,
    [int]$StallMinutes = 15
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'test_run_common.ps1')

$chaosFiles = @('test/sync/sync_chaos_test.dart', 'test/sync/lease_chaos_test.dart')
$results = @()

# What the tests read from the environment, for this run only.
$names = 'SOUQI_PERF', 'SOUQI_14D', 'SOUQI_CHAOS', 'SOUQI_CHAOS_FROM'
$before = @{}
foreach ($name in $names) {
    $before[$name] = [Environment]::GetEnvironmentVariable($name)
}
try {
    if ($Part -in 'all', 'timing') {
        foreach ($name in $names) { [Environment]::SetEnvironmentVariable($name, $null) }
        $env:SOUQI_PERF = '1'
        $root = Split-Path -Parent $PSScriptRoot
        # Every file that says `slow`, but the chaos.
        $files = @(
            Get-ChildItem (Join-Path $root 'test') -Recurse -Filter '*_test.dart' |
                Where-Object { Select-String -Path $_.FullName -Pattern "'slow'" -Quiet } |
                ForEach-Object {
                    [System.IO.Path]::GetRelativePath($root, $_.FullName).Replace('\', '/')
                } |
                Where-Object { $chaosFiles -notcontains $_ } | Sort-Object
        )
        $results += Invoke-TestRun -Name 'slow-timing' -StallMinutes $StallMinutes -Arguments (
            @('--concurrency=1', '--timeout', '30m', '--tags', 'slow') + $files
        )
    }
    if ($Part -in 'all', 'chaos') {
        foreach ($name in $names) { [Environment]::SetEnvironmentVariable($name, $null) }
        $env:SOUQI_14D = 'all'
        $env:SOUQI_CHAOS = "$Seeds"
        $env:SOUQI_CHAOS_FROM = "$From"
        Write-Host "chaos seeds $From-$($From + $Seeds - 1), each kind"
        $results += Invoke-TestRun -Name 'slow-chaos' -StallMinutes $StallMinutes -Arguments (
            @('--concurrency=1', '--timeout', '15m', '--tags', 'slow') + $chaosFiles
        )
    }
} finally {
    foreach ($name in $names) {
        [Environment]::SetEnvironmentVariable($name, $before[$name])
    }
}

if ($results | Where-Object { $_.Stalled }) { exit 124 }
if ($results | Where-Object { $_.ExitCode -ne 0 }) { exit 1 }
exit 0
