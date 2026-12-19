# THE FULL TEST SUITE, the one way it is run:
#
#   pwsh tool/run_full_suite.ps1
#
# Every test but the ones tagged `slow` (the long chaos runs and the timing
# tests: tool/run_slow_suite.ps1). One file at a time (--concurrency=1: this
# machine runs out of memory otherwise), each test at most 120 s unless it
# says otherwise. The whole output is in build\full-suite-<time>.log; a run
# whose log stops growing for 15 minutes is stopped and reported as hung; at
# the end a short summary with the names of what failed.
#
# Run it ONCE, at the end of the work — while working, run the files the
# change touches. Nothing else of flutter, dart or gradle may run at the
# same time in this folder.
#
#   -Paths test/sync,test/data   only these files or folders
#   -StallMinutes 30             another limit for "hung"
#
# Exit code: 0 all passed, 1 something failed, 124 it hung.

[CmdletBinding()]
param(
    [string[]]$Paths = @(),
    [int]$StallMinutes = 15
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'test_run_common.ps1')

# (`pwsh -File` hands "a,b" over as ONE word.)
$Paths = @($Paths | ForEach-Object { $_ -split ',' } | Where-Object { $_ })

$result = Invoke-TestRun -Name 'full-suite' -StallMinutes $StallMinutes -Arguments (
    @('--concurrency=1', '--timeout', '120s', '--exclude-tags', 'slow') + $Paths
)
exit $result.ExitCode
