# The queue's decisions on made-up machines (no game started): powershell -File Tools~/test-launcher-queue.ps1
. (Join-Path $PSScriptRoot 'launcher-queue.ps1')
$script:failed = 0
function Check([string]$name, $got, $want) {
    if ("$got" -eq "$want") { Write-Output "ok    $name" } else { $script:failed++; Write-Output "FAIL  $name : got '$got', want '$want'" }
}
function Run([string]$exe, [int]$clients, [double]$gameGB) { [pscustomobject]@{ Exe = $exe; Clients = $clients; GameGB = $gameGB } }

Check 'nobody ahead goes, memory full'          (Get-AutoplayTurn @() 'a' 2 0.3 2 $false) 'go'
Check 'solo beside a settled 3-process run'     (Get-AutoplayTurn @(Run 'b' 2 4.2) 'a' 0 4.5 2 $false) 'go'
Check 'solo, not enough left'                   (Get-AutoplayTurn @(Run 'b' 2 4.2) 'a' 0 4.3 2 $false) 'memory'
Check 'solo beside a run still starting'        (Get-AutoplayTurn @(Run 'b' 2 0.4) 'a' 0 7.6 2 $false) 'memory'
Check 'solo beside a starting run, room enough' (Get-AutoplayTurn @(Run 'b' 2 0.4) 'a' 0 8.3 2 $false) 'go'
Check '3 processes need more'                   (Get-AutoplayTurn @(Run 'b' 0 1.4) 'a' 2 7.0 2 $false) 'memory'
Check '3 processes, room enough'                (Get-AutoplayTurn @(Run 'b' 0 1.4) 'a' 2 7.3 2 $false) 'go'
Check 'two ahead wait'                          (Get-AutoplayTurn @((Run 'b' 0 1.4), (Run 'c' 0 1.4)) 'a' 0 20 2 $false) 'busy'
Check 'same checkout waits'                     (Get-AutoplayTurn @(Run 'a' 0 1.4) 'a' 0 20 2 $false) 'same build'
Check 'asked for alone'                         (Get-AutoplayTurn @(Run 'b' 0 1.4) 'a' 0 20 1 $true) 'busy'
Check 'lanes of one checkout, asked for'        (Get-AutoplayTurn @(Run 'a' 0 1.4) 'a' 0 1 2 $true) 'go'

function Film([string]$exe, [bool]$waiting) { [pscustomobject]@{ Exe = $exe; Clients = 0; GameGB = 1.4; Film = $true; Waiting = $waiting } }
Check 'film beside a film waits'               (Get-AutoplayTurn @(Film 'b' $false) 'a' 0 20 2 $false $true) 'film'
Check 'film beside a plain run'                (Get-AutoplayTurn @(Run 'b' 0 1.4) 'a' 0 20 2 $false $true) 'go'
Check 'plain run beside a film'                (Get-AutoplayTurn @(Film 'b' $false) 'a' 0 20 2 $false $false) 'go'
Check 'plain run passes a waiting film'        (Get-AutoplayTurn @((Film 'b' $false), (Film 'c' $true)) 'a' 0 20 2 $false $false) 'go'
Check 'but not two plain runs ahead'           (Get-AutoplayTurn @((Film 'b' $false), (Run 'c' 0 1.4)) 'a' 0 20 2 $false $false) 'busy'
Check 'no film plays: the waiting film first'  (Get-AutoplayTurn @((Run 'b' 0 1.4), (Film 'c' $true)) 'a' 0 20 2 $false $false) 'busy'
Check 'films of a sweep, asked for'            (Get-AutoplayTurn @(Film 'b' $false) 'a' 0 20 2 $true $true) 'go'
Check 'film: read on the command line'         (Read-AutoplayLauncher 'x launch-net.ps1 -Exe a.exe -CommonArgs "-autoplay-record `"vote:27`" -autoplay-record-fps 20"').Film 'True'
Check 'film: video'                            (Read-AutoplayLauncher 'x launch-background.ps1 -Exe a.exe -PlayerArgs "-autoplay -autoplay-video"').Film 'True'
Check 'film: an option alone is not one'       (Read-AutoplayLauncher 'x launch-background.ps1 -Exe a.exe -PlayerArgs "-autoplay -autoplay-record-fps 20"').Film 'False'

$net = Read-AutoplayLauncher 'powershell.exe -File C:\x\Tools~\launch-net.ps1 -Exe C:/W/One/Game.exe -Clients 2 -Seed 7 -Port 7876 -OutRoot C:/o'
Check 'net: build'   $net.Exe 'c:\w\one\game.exe'
Check 'net: clients' $net.Clients 2
Check 'net: port'    $net.Port 7876
$solo = Read-AutoplayLauncher 'powershell.exe -File "C:\x\Tools~\launch-background.ps1" -Exe "C:\W 2\Game.exe" -PlayerArgs "-autoplay -autoplay-port 7851"'
Check 'solo: quoted build' $solo.Exe 'c:\w 2\game.exe'
Check 'solo: clients'      $solo.Clients 0

$held = New-Object System.Net.Sockets.UdpClient 7990
$script:AutoplayPortsTaken = @(7991)
Check 'port: skips a bound and an agreed one' (Get-AutoplayFreePort 7990) 7992
$held.Close()
Check 'port: kept when free' (Get-AutoplayFreePort 7990) 7990

# Two solo runs of two checkouts, same default port, started together: the second reads the first's command line.
$script:AutoplayPortsTaken = @((Read-AutoplayLauncher 'powershell.exe -File C:/x/launch-background.ps1 -Exe C:/W/Game.exe -PlayerArgs "-autoplay -autoplay-port 7990 -autoplay-out C:/o"').Port)
Check 'solo beside solo: another port' (Set-AutoplayFreePort '-autoplay -autoplay-port 7990 -autoplay-out C:/o') '-autoplay -autoplay-port 7991 -autoplay-out C:/o'
$script:AutoplayPortsTaken = @()
Check 'solo alone: its port'           (Set-AutoplayFreePort '-autoplay -autoplay-port 7990 -autoplay-out C:/o') '-autoplay -autoplay-port 7990 -autoplay-out C:/o'
Check 'solo without a port: untouched' (Set-AutoplayFreePort '-autoplay') '-autoplay'

if ($script:failed) { Write-Output "$($script:failed) FAILED"; exit 1 }
Write-Output 'all passed'
