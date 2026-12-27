# Shared by launch-background.ps1 and launch-net.ps1 (dot-sourced): who may play now, when several sessions share a machine.
#
# In order (FIFO): a launcher counts the ACTIVE launchers (a game process of theirs is alive) and the launchers still
# WAITING that started before it (tie: lower pid first). The oldest waiter always goes first.
#   - nobody ahead: go, whatever the memory (one run at a time always works);
#   - one run ahead: go beside it when it comes from another build (two runs of one checkout share its runs folder) AND
#     the memory allows it: free memory, minus what the runs ahead have not taken yet (a game that starts), minus what
#     this run needs, must leave $AutoplayReserveGB for the rest of the machine (editors, builds);
#   - two films never together: each then goes half as fast (2026-12-27: 0.29 and 0.36 s per frame instead of 0.14), nothing
#     is won and the stall limit cuts them. While a film plays, a run without a film may pass the films that wait;
#   - two ahead: wait.
# Measured on 2026-12-26 (32 GB, 16 threads): one run at a time made four sessions wait 88 min for 47 min of play, with
# 7 to 17 GB free most of the time. A game process takes 1.2 to 1.4 GB.
# AUTOPLAY_MAX_PARALLEL=N (lanes of a sweep, or 1 to play alone): exactly N at once, no memory or build condition.
#
# Safety net for launchers of an older version of this rule (other checkouts): when no launcher has been active for 15 s,
# the waiters go one by one, 10 s apart in age order.
# Every start is one line of %LOCALAPPDATA%/com.unpseudo.autoplay/queue.jsonl: how long it waited and why, what was free.

$AutoplayGameGB = 1.4
$AutoplayReserveGB = 3.0
$AutoplayPortsTaken = @()

# The decision alone, on plain values (tested by test-launcher-queue.ps1). $Ahead: Exe, Clients, GameGB (already
# taken), Film (records its frames), Waiting (queued, no game yet).
function Get-AutoplayTurn($Ahead, [string]$Exe, [int]$Clients, [double]$FreeGB, [int]$MaxParallel, [bool]$Explicit, [bool]$Film) {
    $Ahead = @($Ahead)
    $filming = @($Ahead | Where-Object { $_.Film -and -not $_.Waiting }).Count -gt 0
    if (-not $Explicit -and -not $Film -and $filming) { $Ahead = @($Ahead | Where-Object { -not ($_.Film -and $_.Waiting) }) }
    if ($Ahead.Count -eq 0) { return 'go' }
    if ($Ahead.Count -ge $MaxParallel) { return 'busy' }
    if ($Explicit) { return 'go' }
    $left = $FreeGB - $AutoplayGameGB * (1 + $Clients)
    foreach ($run in $Ahead) {
        if ($run.Exe -eq $Exe) { return 'same build' }
        if ($Film -and $run.Film) { return 'film' }
        $left -= [Math]::Max(0.0, $AutoplayGameGB * (1 + $run.Clients) - $run.GameGB)
    }
    if ($left -lt $AutoplayReserveGB) { return 'memory' }
    return 'go'
}

# What a launcher's command line says of its run.
function Read-AutoplayLauncher([string]$CommandLine) {
    $exe = ''
    if ($CommandLine -match '-Exe\s+(?:"([^"]+)"|(\S+))') { $exe = "$($Matches[1])$($Matches[2])".Replace('/', '\').ToLowerInvariant() }
    $clients = 0
    if ($CommandLine -match 'launch-net\.ps1') { $clients = 3; if ($CommandLine -match '-Clients\s+(\d+)') { $clients = [int]$Matches[1] } }
    $port = 0
    if ($CommandLine -match '-Port\s+(\d+)') { $port = [int]$Matches[1] }
    $film = $CommandLine -match '-autoplay-(record|video)(?![a-z-])'
    return [pscustomobject]@{ Exe = $exe; Clients = $clients; Port = $port; Film = $film }
}

function Wait-AutoplayLauncherTurn {
    $maxParallel = 2
    $explicit = $env:AUTOPLAY_MAX_PARALLEL -match '^\d+$'
    if ($explicit) { $maxParallel = [Math]::Max(1, [int]$env:AUTOPLAY_MAX_PARALLEL) }
    $self = Get-CimInstance Win32_Process -Filter "ProcessId=$PID" -ErrorAction SilentlyContinue
    $selfStart = if ($self) { $self.CreationDate } else { Get-Date }
    $own = Read-AutoplayLauncher "$($self.CommandLine)"
    $arrived = Get-Date
    $waited = @{}
    $why = 'go'
    $free = 0.0
    $ahead = @()
    $idleSince = $null
    $queueDeadline = (Get-Date).AddMinutes(60)
    while ((Get-Date) -lt $queueDeadline) {
        $polled = Get-Date
        $all = @(Get-CimInstance Win32_Process -ErrorAction SilentlyContinue)
        $free = (Get-CimInstance Win32_OperatingSystem -ErrorAction SilentlyContinue).FreePhysicalMemory / 1MB
        $launchers = @($all | Where-Object {
            $_.ProcessId -ne $PID -and ($_.Name -eq 'powershell.exe' -or $_.Name -eq 'pwsh.exe') -and
            $_.CommandLine -match 'launch-(net|background)\.ps1' })
        $active = @()
        $olderWaiting = @()
        foreach ($launcher in $launchers) {
            # csc / cvtres: Add-Type compiling in a launcher that has not started its game yet.
            $games = @($all | Where-Object {
                $_.ParentProcessId -eq $launcher.ProcessId -and $_.CreationDate -ge $launcher.CreationDate -and
                $_.Name -notin 'conhost.exe', 'csc.exe', 'cvtres.exe' })
            $run = Read-AutoplayLauncher $launcher.CommandLine
            $run | Add-Member ProcessId $launcher.ProcessId
            $run | Add-Member GameGB (($games | Measure-Object WorkingSetSize -Sum).Sum / 1GB)
            $run | Add-Member Ports @($games | ForEach-Object { if ($_.CommandLine -match '-autoplay-port\s+(\d+)') { [int]$Matches[1] } })
            $run | Add-Member Waiting ($games.Count -eq 0)
            if ($games.Count -gt 0) { $active += $run }
            elseif ($launcher.CreationDate -lt $selfStart -or
                    ($launcher.CreationDate -eq $selfStart -and $launcher.ProcessId -lt $PID)) { $olderWaiting += $run }
        }
        $ahead = @($active) + @($olderWaiting)
        $why = Get-AutoplayTurn $ahead $own.Exe $own.Clients $free $maxParallel $explicit $own.Film
        if ($why -eq 'go') { break }

        # Nobody plays: the waiters ahead may be stuck on the older rule. Go after 15 s, 10 s more per waiter ahead.
        if ($active.Count -eq 0) {
            if ($null -eq $idleSince) { $idleSince = Get-Date }
            $grace = 15 + 10 * $olderWaiting.Count
            if (((Get-Date) - $idleSince).TotalSeconds -ge $grace) {
                Write-Output ("queue: nothing played for {0}s, going ahead of waiting launcher(s) {1}" -f $grace,
                    (($olderWaiting | ForEach-Object { $_.ProcessId }) -join ','))
                break
            }
        } else {
            $idleSince = $null
        }
        if ($waited.Count -eq 0) {
            Write-Output ("BUSY ({0}, {1:0.0} GB free) {2} autoplay run(s) in flight or queued first (launcher pid {3}): waiting" -f
                $why, $free, $ahead.Count, $ahead[0].ProcessId)
        }
        Start-Sleep -Seconds 5
        $waited[$why] = [double]$waited[$why] + ((Get-Date) - $polled).TotalSeconds
    }
    $script:AutoplayPortsTaken = @($ahead | ForEach-Object { $_.Port; $_.Ports } | Where-Object { $_ })
    $total = ((Get-Date) - $arrived).TotalSeconds
    if ($waited.Count -gt 0) { Write-Output ("queue wait {0:0}s" -f $total) }
    try {
        $dir = Join-Path $env:LOCALAPPDATA 'com.unpseudo.autoplay'
        New-Item -ItemType Directory -Force -Path $dir | Out-Null
        $reasons = [ordered]@{}
        foreach ($key in $waited.Keys) { $reasons[$key] = [Math]::Round($waited[$key]) }
        $line = [ordered]@{ t = (Get-Date -Format s); pid = $PID; exe = $own.Exe; clients = $own.Clients; film = $own.Film
            wait = [Math]::Round($total); reasons = $reasons; freeGB = [Math]::Round($free, 1)
            beside = @($ahead | ForEach-Object { $_.ProcessId }) } | ConvertTo-Json -Compress
        [System.IO.File]::AppendAllText((Join-Path $dir 'queue.jsonl'), $line + "`n")
    } catch { Write-Output "queue: journal not written ($($_.Exception.Message))" }
}

# A single player looks for a free port itself, but two of them started in the same second both find the same one
# (2026-12-27: "StartHost failed on UDP 7851"): the launcher gives it a port away from the runs beside it.
function Set-AutoplayFreePort([string]$PlayerArgs) {
    if ($PlayerArgs -notmatch '-autoplay-port\s+(\d+)') { return $PlayerArgs }
    $port = [int]$Matches[1]
    return $PlayerArgs -replace '(-autoplay-port\s+)\d+', ('${1}' + (Get-AutoplayFreePort $port))
}

# A multi-process run agrees on one port and never moves it: pick it once the turn has come, away from the runs beside it.
function Get-AutoplayFreePort([int]$Port) {
    for ($p = $Port; $p -lt $Port + 50; $p++) {
        if ($AutoplayPortsTaken -contains $p) { continue }
        $socket = New-Object System.Net.Sockets.Socket ([System.Net.Sockets.AddressFamily]::InterNetwork), 'Dgram', 'Udp'
        try {
            $socket.ExclusiveAddressUse = $true
            $socket.Bind((New-Object System.Net.IPEndPoint ([System.Net.IPAddress]::Any), $p))
            return $p
        } catch { } finally { $socket.Close() }
    }
    return $Port
}
