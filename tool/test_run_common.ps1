# Shared by run_full_suite.ps1 and run_slow_suite.ps1: ONE `flutter test`
# run that cannot hang unnoticed. Dot-sourced, not run by itself.

# The test processes of THIS run only: what $RootId started, and what those
# started. (The editor has dart processes of its own: never by name.)
function Get-ProcessTree {
    param([int]$RootId)
    $all = Get-CimInstance Win32_Process |
        Select-Object ProcessId, ParentProcessId, CreationDate, Name
    $root = $all | Where-Object { $_.ProcessId -eq $RootId }
    $found = [System.Collections.Generic.List[object]]::new()
    $next = @($RootId)
    $since = if ($root) { $root.CreationDate } else { $null }
    while ($next.Count -gt 0) {
        $children = @($all | Where-Object {
            # (A parent id may have been given to a newer process: a child
            # is never older than the run.)
            $next -contains $_.ParentProcessId -and
            (-not $since -or $_.CreationDate -ge $since) -and
            $found.ProcessId -notcontains $_.ProcessId
        })
        foreach ($child in $children) { $found.Add($child) }
        $next = @($children | ForEach-Object { $_.ProcessId })
    }
    $found
}

function Stop-TestRun {
    param([System.Diagnostics.Process]$Process)
    $children = @(Get-ProcessTree -RootId $Process.Id)
    foreach ($id in @($Process.Id) + @($children | ForEach-Object { $_.ProcessId })) {
        Stop-Process -Id $id -Force -ErrorAction SilentlyContinue
    }
}

# What the log says: how many passed, failed and were skipped, and which
# failed. (The "expanded" reporter: "12:34 +5 ~1 -2: file: test".)
function Read-TestLog {
    param([string]$Path)
    $passed = 0; $failed = 0; $skipped = 0; $last = ''
    $failures = [System.Collections.Generic.List[string]]::new()
    # (Shared: a process that was just ended may still hold the file.)
    $stream = [System.IO.FileStream]::new($Path, 'Open', 'Read', 'ReadWrite, Delete')
    $reader = [System.IO.StreamReader]::new($stream)
    while ($null -ne ($line = $reader.ReadLine())) {
        if ($line -notmatch '^(\d+):(\d\d) \+(\d+)(?: ~(\d+))?(?: -(\d+))?: (.*)$') {
            continue
        }
        $text = $Matches[6]
        $passed = [int]$Matches[3]
        $skipped = if ($Matches[4]) { [int]$Matches[4] } else { 0 }
        $failed = if ($Matches[5]) { [int]$Matches[5] } else { 0 }
        $last = $text
        if ($text.EndsWith(' [E]')) {
            $name = $text.Substring(0, $text.Length - 4)
            if (-not $failures.Contains($name)) { $failures.Add($name) }
        }
    }
    $reader.Dispose()
    [pscustomobject]@{
        Passed = $passed; Failed = $failed; Skipped = $skipped
        Last = $last; Failures = $failures
    }
}

# Runs `flutter test <Arguments>` in the project folder, everything it says
# in build\<Name>-<time>.log. A log that does not grow for $StallMinutes is
# a hang (nothing in this suite is silent that long): the run is stopped and
# said to have hung. Returns a result object; prints a short summary.
function Invoke-TestRun {
    param(
        [string]$Name,
        [string[]]$Arguments,
        [int]$StallMinutes = 15
    )
    $root = Split-Path -Parent $PSScriptRoot
    New-Item -ItemType Directory -Force (Join-Path $root 'build') | Out-Null
    $log = Join-Path $root "build\$Name-$(Get-Date -Format 'yyyyMMdd-HHmmss').log"
    $errors = "$log.err"
    $flutter = (Get-Command flutter.bat -ErrorAction Stop).Source
    $started = Get-Date
    Write-Host "$Name started $($started.ToString('HH:mm')), log: $log"

    # Each argument quoted for cmd.exe (a test name may have spaces).
    $line = ($Arguments | ForEach-Object {
        if ($_ -match '[\s&|<>^()]') { '"' + $_ + '"' } else { $_ }
    }) -join ' '
    $process = Start-Process -FilePath $flutter `
        -ArgumentList "test --reporter expanded $line" `
        -WorkingDirectory $root -NoNewWindow -PassThru `
        -RedirectStandardOutput $log -RedirectStandardError $errors
    # (Keeps the handle: without it ExitCode is empty after the end.)
    $null = $process.Handle

    $stalled = $false
    $size = -1L
    $grewAt = Get-Date
    try {
        while (-not $process.WaitForExit(15000)) {
            $now = (Get-Item $log -ErrorAction SilentlyContinue).Length
            if ($now -ne $size) { $size = $now; $grewAt = Get-Date; continue }
            if (((Get-Date) - $grewAt).TotalMinutes -ge $StallMinutes) {
                $stalled = $true
                Stop-TestRun $process
                $null = $process.WaitForExit(30000)
                break
            }
        }
    } finally {
        # Ctrl+C, or this window closed: nothing of the run stays behind.
        if (-not $process.HasExited) { Stop-TestRun $process }
    }

    $took = (Get-Date) - $started
    $result = Read-TestLog $log
    $code = if ($stalled) { 124 } else { $process.ExitCode }
    $errorText = ''
    if (Test-Path $errors) {
        # (Held for a moment by a run that was just ended: then it stays
        # beside the log.)
        try {
            $errorText = [System.IO.File]::ReadAllText($errors).Trim()
            if ($errorText) {
                Add-Content -Path $log -Value "`n--- stderr`n$errorText" -ErrorAction Stop
            }
            Remove-Item $errors -Force -ErrorAction Stop
        } catch {
            Write-Verbose "kept: $errors"
        }
    }
    $verdict = if ($stalled) {
        "HUNG: the log did not grow for $StallMinutes minutes, stopped"
    } elseif ($code -eq 0) { 'PASSED' } else { "FAILED (exit $code)" }

    Write-Host ''
    Write-Host "=== $Name — $verdict"
    Write-Host ("    time    {0:0}:{1:00} h" -f [math]::Floor($took.TotalHours), $took.Minutes)
    Write-Host "    tests   $($result.Passed) passed, $($result.Failed) failed, $($result.Skipped) skipped"
    foreach ($name in $result.Failures) { Write-Host "    FAILED  $name" }
    if ($stalled) { Write-Host "    last    $($result.Last)" }
    if ($code -ne 0 -and $result.Failures.Count -eq 0 -and $errorText) {
        Write-Host "    said    $(($errorText -split "`n")[0..4] -join ' / ')"
    }
    Write-Host "    log     $log"
    [pscustomobject]@{
        Name = $Name; ExitCode = $code; Stalled = $stalled; Took = $took
        Passed = $result.Passed; Failed = $result.Failed; Log = $log
    }
}
