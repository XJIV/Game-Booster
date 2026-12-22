# =====================================================================================
#  GAME BOOSTER HIGH  -  the same booster in a "Radar Room" window.
#  Plain PowerShell + WPF. No .exe, no downloads, no network.
#
#  This file has NO copy of the boost. It loads the functions of GameBooster.bat (it must be in
#  the same folder) and calls them in the same order as GameBooster.bat does. Only the window
#  is new. tests\GameBooster-HIGH.Tests.ps1 checks that the order stays the same.
#
#  Nothing is changed until you press BOOST (or RESTORE NOW). Windows asks for admin rights
#  then, not before. Settings and services are put back when the game closes, like GameBooster.bat.
#
#  Start:                                  GameBooster-HIGH.bat
#  Force a tier:                           GameBooster-HIGH.bat -Tier low   (or mid, high)
#  Look only (fake PC, BOOST switched off): GameBooster-HIGH.bat -Preview
# =====================================================================================
param(
    [ValidateSet('', 'low', 'mid', 'high')][string]$Tier = '',
    [switch]$Preview,                                    # fake PC, nothing can be applied
    [ValidateSet('clean', 'leftover', 'session', 'done')][string]$Scenario = 'clean',   # preview only
    [ValidateSet('', 'GAMES', 'CHANGES', 'DEBLOAT', 'RESTORE')][string]$Tab = '',
    [ValidateSet('', 'LIVE', 'CALM', 'OFF')][string]$Motion = '',
    [string]$Shot = '',                                  # preview only: save a picture of the window and close
    [switch]$Minimize,                                   # preview only: minimize after 3 s (CPU check)
    [switch]$Session,                                    # admin window: boost the game in -GameDir now
    [string]$GameDir = '',                               # empty = "I will start the game myself"
    [switch]$RestoreOnly,                                # admin window: put back an unfinished session
    [switch]$NoWindow,                                   # load the functions only (tests)
    [switch]$Worker,                                     # internal: the boost itself, run by the window
    [hashtable]$Sync,                                    # internal: how the worker reports to the window
    [ValidateSet('boost', 'restore')][string]$Kind = 'boost'   # internal
)

$ErrorActionPreference = 'Continue'
$HB_Self = $PSCommandPath
$HB_Bat  = Join-Path $PSScriptRoot 'GameBooster.bat'

# ------------------------------------------------------------------ the booster's own functions
# GameBooster.bat is one file: a batch launcher on top, a PowerShell script below. Its PowerShell
# part is read with the PowerShell parser and loaded with GB_NOMAIN=1, the same way its own tests
# load it: that defines its functions and variables and runs nothing.
function Get-HBBatAst([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path)) { throw 'GameBooster.bat was not found. Keep it in the same folder as GameBooster-HIGH.ps1.' }
    $tokens = $null; $errors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($Path, [ref]$tokens, [ref]$errors)
    if ($errors -and $errors.Count) { throw "GameBooster.bat could not be read: $($errors[0].Message)" }
    $ast
}
$env:GB_NOMAIN = '1'
. (Get-HBBatAst $HB_Bat).GetScriptBlock()
Remove-Item Env:\GB_NOMAIN -ErrorAction SilentlyContinue

# ------------------------------------------------------------------ look
$HB_C = @{ Text = '#48c996'; Dim = '#3a9e78'; Line = '#17604a'; Frame = '#2a8462'; Red = '#ff2a40'
           Hot = '#c8fae4'; Brand = '#4da843'; Dots = '#5d6862'; Black = '#000000' }
$HB_Turn = 12.0                   # seconds for one sweep turn
$HB_Letters = @('P', 'M', 'A', 'S', 'C')   # data rings, inside out
$HB_RingNames = @('POWER', 'GAME MODE', 'APPS', 'SERVICES', 'CPU PRIORITY')
$HB_StopMessage = 'HB_STOP: the user ended the boost'

# ------------------------------------------------------------------ rows (pure: state in, rows out)
function New-HBRow([string]$Key, [string]$Value, [string]$Tone = 'Text') {
    [pscustomobject]@{
        Key = $Key.ToUpperInvariant(); Value = $Value.ToUpperInvariant(); Tone = $Tone
        Alert = ($Tone -eq 'Red'); Brush = $HB_C[$Tone]; Dots = ('.' * 220)
    }
}

# 'KEY ..... VALUE', always Width+1 characters, at least 3 dots (the Radar Room rule).
function Format-HBDots([string]$Key, [string]$Value, [int]$Width = 50) {
    $total = $Width + 1
    $room = $total - 5
    if ($Value.Length -gt [Math]::Max($room - 1, 0)) { $Value = $Value.Substring(0, [Math]::Max($room - 1, 0)) }
    $keep = [Math]::Max($room - $Value.Length, 0)
    if ($Key.Length -gt $keep) { $Key = $Key.Substring(0, $keep) }
    $dots = $total - $Key.Length - $Value.Length - 2
    "$Key $('.' * $dots) $Value"
}

function Get-HBTierWords([string]$Tier) {
    switch ($Tier) { 'LOW' { 'LIGHTER PC - BOOSTS HARDER' } 'HIGH' { 'STRONG PC - LIGHT TOUCH' } default { 'BALANCED BOOST' } }
}

function Get-HBSystemRows($Specs, [string]$Tier, [bool]$Forced) {
    $na = 'UNKNOWN'
    $cpu = if ($Specs.CpuName) { [string]$Specs.CpuName } else { $na }
    if ($Specs.Cores) { $cpu += " ($($Specs.Cores) THREADS)" }
    $ram = if ($null -ne $Specs.RamGB) { "$($Specs.RamGB) GB" } else { $na }
    $gpu = if ($Specs.GpuName) { [string]$Specs.GpuName } else { $na }
    if ($null -ne $Specs.VramGB) { $gpu += " ($($Specs.VramGB) GB)" }
    $type = if (-not $Specs.IsLaptop) { 'DESKTOP' } elseif ($Specs.OnBattery) { 'LAPTOP (ON BATTERY)' } else { 'LAPTOP (PLUGGED IN)' }
    $what = Get-HBTierWords $Tier
    if ($Forced) { $what += ', FORCED' }
    @(
        (New-HBRow 'CPU' $cpu),
        (New-HBRow 'RAM' $ram),
        (New-HBRow 'GPU' $gpu),
        (New-HBRow 'TYPE' $type $(if ($Specs.OnBattery) { 'Red' } else { 'Text' })),
        (New-HBRow 'TIER' "$Tier - $what")
    )
}

# Which planned row a step line of GameBooster.bat (Write-GBStep label) belongs to.
function Get-HBStepKey([string]$Label) {
    switch -Wildcard ($Label) {
        'Power plan'                      { 'POWER' }
        'Game Mode on*'                   { 'GAMEMODE' }
        'Close Microsoft background apps' { 'APPS' }
        'Pause background services'       { 'SERVICES' }
        'Game priority High*'             { 'PRIORITY' }
        default                           { $null }
    }
}

function Get-HBResultTone([string]$Result) {
    if ($Result -like 'OK*') { 'Text' } elseif ($Result -like 'SKIPPED*') { 'Dim' } elseif ($Result -like 'FAILED*') { 'Red' } else { 'Dim' }
}

# What a boost changes on this tier, with the result once a step has run.
function Get-HBChangeRows($Plan, $Specs, [object[]]$Results) {
    $done = @{}
    foreach ($r in @($Results)) { if ($r) { $k = Get-HBStepKey $r.Label; if ($k) { $done[$k] = [string]$r.Result } } }
    $row = {
        param($Key, $Value, $StepKey, $Tone)
        if ($StepKey -and $done.ContainsKey($StepKey)) {
            $res = $done[$StepKey]
            New-HBRow $Key ($res -split ' ')[0] (Get-HBResultTone $res)
        } else { New-HBRow $Key $Value $(if ($Tone) { $Tone } else { 'Text' }) }
    }
    $power = if ($Specs.OnBattery) { & $row 'Power plan' 'left alone (on battery)' 'POWER' 'Red' } else { & $row 'Power plan' 'High Performance' 'POWER' }
    $nApps = @($Plan.Apps).Count; $nSvc = @($Plan.Services).Count
    @(
        $power,
        (& $row 'Game Mode' 'on' 'GAMEMODE'),
        (& $row 'Game DVR + background recording' 'off' 'GAMEMODE'),
        (& $row 'Microsoft background apps' "close up to $nApps" 'APPS'),
        (& $row 'Background services' "pause up to $nSvc" 'SERVICES'),
        (& $row 'Game priority' 'High' 'PRIORITY'),
        (& $row 'Spotify priority' 'Below Normal' $null),
        (& $row 'Browser priority' $(if ($Plan.LowerBrowsers) { 'Below Normal' } else { 'unchanged' }) $null),
        (& $row 'Discord' 'never touched' $null 'Dim'),
        (& $row 'Game settings and files' 'never touched' $null 'Dim'),
        (& $row 'When the game closes' 'settings + services put back' $null 'Dim')
    )
}

$HB_AppNames = @{
    'OneDrive' = 'OneDrive'; 'Teams' = 'Teams (classic)'; 'ms-teams' = 'Teams'; 'Widgets' = 'Widgets'
    'WidgetService' = 'Widgets service host'; 'PhoneExperienceHost' = 'Phone Link'; 'YourPhone' = 'Phone Link (old)'
    'MicrosoftEdgeUpdate' = 'Edge Update'; 'msedge' = 'Edge'; 'msedgewebview2' = 'Edge WebView2 helpers'
    'GameBarPresenceWriter' = 'Game Bar helper'; 'XboxPcAppFT' = 'Xbox app helper'; 'XboxPcTray' = 'Xbox tray'
    'SearchHost' = 'Search host'; 'StartMenuExperienceHost' = 'Start menu host'; 'Copilot' = 'Copilot'; 'Cortana' = 'Cortana'
}
$HB_SvcNames = @{
    'DiagTrack' = 'Telemetry (DiagTrack)'; 'DoSvc' = 'Delivery Optimization (DoSvc)'; 'wuauserv' = 'Windows Update (wuauserv)'
    'SysMain' = 'SysMain'; 'WSearch' = 'Windows Search (WSearch)'
}

# The temporary "debloat": apps closed and services paused for the game. Nothing is uninstalled.
function Get-HBDebloatRows($Plan) {
    $apps = foreach ($a in @($Plan.Apps)) {
        $name = if ($HB_AppNames.ContainsKey($a)) { $HB_AppNames[$a] } else { $a }
        if ($a -eq 'msedge') { New-HBRow $name 'close - save open tabs first' 'Red' }
        elseif ($a -in 'SearchHost', 'StartMenuExperienceHost') { New-HBRow $name 'close (Windows reopens it)' }
        else { New-HBRow $name 'close' }
    }
    $svcs = foreach ($s in @($Plan.Services)) {
        $name = if ($HB_SvcNames.ContainsKey($s)) { $HB_SvcNames[$s] } else { $s }
        if ($s -eq 'wuauserv') { New-HBRow $name 'pause unless installing' }
        else { New-HBRow $name 'pause, then restart' }
    }
    [pscustomobject]@{ Apps = @($apps); Services = @($svcs) }
}

$HB_RegNames = @{ 'AutoGameModeEnabled' = 'Game Mode setting'; 'GameDVR_Enabled' = 'Game DVR setting'; 'AppCaptureEnabled' = 'Background recording setting' }

# What an unfinished session left to put back. Filtered by GameBooster.bat's own Select-GBSafeState.
function Get-HBRestoreRows($Pending) {
    if (-not $Pending) {
        return @((New-HBRow 'Last session' 'finished cleanly'), (New-HBRow 'Restore record' 'empty'))
    }
    $s = Select-GBSafeState $Pending
    $rows = @(New-HBRow 'Last session' 'did not finish' 'Red')
    if ($Pending.PSObject.Properties['LegacyFile'] -and $Pending.LegacyFile) { $rows += New-HBRow 'Restore file of an older version' 'found, read on restore' }
    if ($s.OldPlan) { $rows += New-HBRow 'Power plan' "put back ($($s.OldPlan.Substring(0, 8)))" }
    if ($s.TempPlan) { $rows += New-HBRow 'Temporary power plan' 'delete (only if it is ours)' }
    foreach ($r in @($s.Registry)) {
        $name = if ($HB_RegNames.ContainsKey($r.Name)) { $HB_RegNames[$r.Name] } else { $r.Name }
        $rows += New-HBRow $name $(if ($r.Existed) { "put back to $($r.Value)" } else { 'remove (was not set)' })
    }
    foreach ($n in @($s.StoppedServices)) {
        $name = if ($HB_SvcNames.ContainsKey($n)) { $HB_SvcNames[$n] } else { $n }
        $rows += New-HBRow $name 'start again'
    }
    if ($rows.Count -eq 1) { $rows += New-HBRow 'Settings to put back' 'none' }
    $rows
}

# Session steps (the booster's own step lines) as rows, newest last.
function Get-HBStepRows([object[]]$Results) {
    @(foreach ($r in @($Results)) {
        if (-not $r) { continue }
        $tone = if ($r.Tone) { [string]$r.Tone } else { Get-HBResultTone ([string]$r.Result) }
        New-HBRow ([string]$r.Label) ([string]$r.Result) $tone
    })
}

# ------------------------------------------------------------------ radar (pure geometry and blips)
function Get-HBDial([double]$X, [double]$Y, [double]$W, [double]$H) {
    $area = $H - 28                                   # the caption bar under the radar port
    [pscustomobject]@{ Cx = $X + $W / 2; Cy = $Y + $area / 2; R = [Math]::Max(70.0, [Math]::Min($W, $area) / 2 - 36) }
}
function Get-HBRingRadius([int]$Ring, [double]$R) { $R * (0.36 + 0.16 * $Ring) }
function Get-HBBlipAngle([int]$Index, [int]$Count) { 30 + ($Index + 0.5) * 300 / [Math]::Max(1, $Count) }   # degrees, 0 = up, clockwise

# One blip per thing a boost touches: ring = kind, red = needs care (pending restore, Edge closing).
function Get-HBBlips($Plan, $Specs, $Pending, [object[]]$Results) {
    $safe = if ($Pending) { Select-GBSafeState $Pending } else { $null }
    $done = @{}
    foreach ($r in @($Results)) { if ($r) { $k = Get-HBStepKey $r.Label; if ($k) { $done[$k] = [string]$r.Result } } }
    $pendSvc = if ($safe) { @($safe.StoppedServices) } else { @() }
    $pendReg = if ($safe) { @($safe.Registry | ForEach-Object { $_.Name }) } else { @() }
    $rings = @(
        @{ Key = 'POWER';    Items = @('Power plan') },
        @{ Key = 'GAMEMODE'; Items = @('AutoGameModeEnabled', 'GameDVR_Enabled', 'AppCaptureEnabled') },
        @{ Key = 'APPS';     Items = @($Plan.Apps) },
        @{ Key = 'SERVICES'; Items = @($Plan.Services) },
        @{ Key = 'PRIORITY'; Items = @('Game', 'Spotify') + $(if ($Plan.LowerBrowsers) { @('chrome', 'msedge', 'firefox', 'opera') } else { @() }) }
    )
    for ($k = 0; $k -lt $rings.Count; $k++) {
        $items = @($rings[$k].Items); $n = $items.Count
        $res = if ($done.ContainsKey($rings[$k].Key)) { $done[$rings[$k].Key] } else { '' }
        for ($i = 0; $i -lt $n; $i++) {
            $it = [string]$items[$i]
            $alert = ($k -eq 2 -and $it -eq 'msedge') -or
                     ($k -eq 0 -and $safe -and ($safe.OldPlan -or $safe.TempPlan)) -or
                     ($k -eq 1 -and $pendReg -contains $it) -or
                     ($k -eq 3 -and $pendSvc -contains $it)
            $skip = ($k -eq 0 -and $Specs.OnBattery) -or ($res -like 'SKIPPED*')
            [pscustomobject]@{ Ring = $k; Index = $i; Count = $n; Item = $it; Letter = $HB_Letters[$k]
                               Angle = (Get-HBBlipAngle $i $n); Alert = [bool]$alert; Done = ($res -like 'OK*'); Skipped = [bool]$skip }
        }
    }
}

# ------------------------------------------------------------------ motion (pure)
# MOTION: LIVE / CALM / OFF. With Windows animations off it starts paused and shows PAUSED (TAP);
# one tap is LIVE. Minimized = paused (costs nothing).
$HB_Motions = @('LIVE', 'CALM', 'OFF')
function New-HBMotion([string]$Mode = 'LIVE', [bool]$Reduce = $false, [bool]$Picked = $false) {
    if ($HB_Motions -notcontains $Mode) { $Mode = 'LIVE' }
    [pscustomobject]@{ Mode = $Mode; Reduce = $Reduce; Picked = $Picked }
}
function Test-HBMotionStill($M) { $M.Mode -eq 'OFF' -or ($M.Reduce -and -not $M.Picked) }
function Get-HBMotionLabel($M) { if ($M.Reduce -and -not $M.Picked) { 'PAUSED (TAP)' } else { $M.Mode } }
function Step-HBMotion($M) {
    if ($M.Reduce -and -not $M.Picked) { $M.Mode = 'LIVE' }
    else { $M.Mode = $HB_Motions[([array]::IndexOf($HB_Motions, $M.Mode) + 1) % $HB_Motions.Count] }
    $M.Picked = $true
    $M
}
# State: RUNNING, PAUSED (frozen where it is) or STOPPED (still picture, sweep parked).
# PAUSED when minimized, and during a boost when the window is not in front (you are playing).
function Get-HBMotionPlan($M, [bool]$Minimized, [bool]$Background = $false) {
    $calm = $M.Mode -eq 'CALM'
    $state = if (Test-HBMotionStill $M) { 'STOPPED' } elseif ($Minimized -or $Background) { 'PAUSED' } else { 'RUNNING' }
    [pscustomobject]@{
        State = $state; Label = (Get-HBMotionLabel $M)
        Fps = $(if ($calm) { 12 } else { 24 }); Speed = $(if ($calm) { 0.5 } else { 1.0 })
        SwapSeconds = $(if ($calm) { 5 } else { 2.5 }); SkySeconds = $(if ($calm) { 8 } else { 4 })
    }
}

# ------------------------------------------------------------------ PC state (read-only) and preview data
function Test-HBAdmin {
    ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

# The unfinished-session record, read only (GameBooster.bat's Read-GBState would also delete an
# old-version file; this window never deletes anything before you press a button).
function Get-HBPendingState {
    if ($env:GB_STATEDIR) { return Read-GBState }
    $text = $null
    try { $text = (Get-ItemProperty -LiteralPath $GB_StateKey -Name $GB_StateName -ErrorAction Stop).$GB_StateName } catch {}
    if ($text) { try { return ($text | ConvertFrom-Json) } catch { return [pscustomobject]@{} } }
    if (Test-Path -LiteralPath $GB_LegacyFile) { return [pscustomobject]@{ LegacyFile = $true } }
    $null
}

function Get-HBPreviewData([string]$Scenario) {
    $d = @{
        Specs   = [pscustomobject]@{ CpuName = 'Sample 8-core CPU'; Cores = 16; RamGB = 16; GpuName = 'Sample GPU'; VramGB = 8; IsLaptop = $false; OnBattery = $false }
        Games   = @(
            [pscustomobject]@{ Name = 'Sample Racer'; Source = 'Steam'; InstallDir = 'X:\Games\Sample Racer'; Launch = 'preview' },
            [pscustomobject]@{ Name = 'Sample Arena'; Source = 'Epic'; InstallDir = 'X:\Games\Sample Arena'; Launch = 'preview' },
            [pscustomobject]@{ Name = 'Sample Quest'; Source = 'GOG'; InstallDir = 'X:\Games\Sample Quest'; Launch = 'preview' })
        Pending = $null; Results = @(); Phase = 'READY'
    }
    if ($Scenario -eq 'leftover') {
        $d.Pending = [pscustomobject]@{ OldPlan = '381b4222-f694-41f0-9685-ff5bb260df2e'; TempPlan = $null
            Registry = @([pscustomobject]@{ Path = 'HKCU:\System\GameConfigStore'; Name = 'GameDVR_Enabled'; Existed = $true; Value = 1 })
            StoppedServices = @('SysMain', 'wuauserv') }
    }
    if ($Scenario -in 'session', 'done') {
        $d.Results = @(
            @{ Label = 'Power plan'; Result = 'OK (High Performance)' },
            @{ Label = 'Game Mode on, Game DVR off'; Result = 'OK' },
            @{ Label = 'Close Microsoft background apps'; Result = 'OK (closed 3: OneDrive, Widgets, msedge)' },
            @{ Label = 'Pause background services'; Result = 'OK (paused: DiagTrack, DoSvc, SysMain)' },
            @{ Label = 'Game priority High (SampleRacer)'; Result = 'OK' })
        $d.Phase = 'GAME RUNNING - KEEP THIS WINDOW OPEN'
    }
    if ($Scenario -eq 'done') {
        $d.Results += @{ Label = 'Game closed'; Result = 'OK' }
        $d.Results += @{ Label = 'Put back'; Result = 'OK (restored)' }
        $d.Phase = 'RESTORED - THANKS FOR PLAYING'
    }
    $d
}

function Get-HBScanLog($Specs, [object[]]$Games, $Pending, [string]$Tier, [bool]$Preview) {
    $l = New-Object System.Collections.Generic.List[object]
    $add = { param($t, $tone = 'Dim') $l.Add([pscustomobject]@{ Text = $t; Brush = $HB_C[$tone] }) }
    & $add '@ECHO OFF'
    if ($Preview) { & $add 'GB> PREVIEW: A MADE-UP PC. BOOST IS SWITCHED OFF.' 'Text' }
    else { & $add 'GB> READING THIS PC (READ-ONLY)...' 'Text' }
    & $add ('GB> ' + (Format-HBDots 'READ CPU, RAM, GPU' '[ OK ]' 46))
    & $add ('GB> ' + (Format-HBDots 'PICK TIER' $Tier 46))
    & $add ('GB> ' + (Format-HBDots 'READ STEAM, EPIC, GOG' "$(@($Games).Count) GAMES" 46))
    if ($Pending) { & $add ('GB> ' + (Format-HBDots 'LAST SESSION' 'NOT FINISHED' 46)) 'Red' }
    else { & $add ('GB> ' + (Format-HBDots 'LAST SESSION' 'CLEAN' 46)) }
    & $add 'GB> NOTHING ON THIS PC WAS CHANGED.' 'Text'
    & $add 'GB> PICK A GAME, THEN PRESS BOOST.' 'Text'
    $l.ToArray()
}

# ------------------------------------------------------------------ actions
# The only way the window changes anything. In -Preview it returns at once and runs nothing.
function Get-HBArg([string]$Text) {
    if ($Text -match '"') { throw 'A path with a quote character cannot be passed on.' }
    '"' + $Text.TrimEnd('\') + '"'
}
function Get-HBElevatedArgs([string]$Script, [string]$Kind, [string]$GameDir, [string]$ForcedTier) {
    $a = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Get-HBArg $Script))
    if ($Kind -eq 'restore') { $a += '-RestoreOnly' }
    else {
        $a += '-Session'
        if ($GameDir) { $a += @('-GameDir', (Get-HBArg $GameDir)) }
    }
    if ($ForcedTier) { $a += @('-Tier', $ForcedTier.ToLowerInvariant()) }
    $a -join ' '
}

function Invoke-HBAction([ValidateSet('boost', 'restore')][string]$Kind) {
    if ($script:HB.Preview) { return 'PREVIEW' }
    if ($script:HB.Busy) { return 'BUSY' }
    $dir = if ($Kind -eq 'boost' -and $script:HB.Game) { [string]$script:HB.Game.InstallDir } else { '' }
    if (Test-HBAdmin) { Start-HBWorker $Kind $dir; return 'STARTED' }
    # Not admin: start this window again with admin rights. Windows shows its normal prompt.
    $argText = Get-HBElevatedArgs $HB_Self $Kind $dir $script:HB.ForcedTier
    try {
        Start-Process -FilePath (Join-Path $PSHOME 'powershell.exe') -ArgumentList $argText -Verb RunAs -ErrorAction Stop
        'ELEVATED'
    } catch { 'DECLINED' }
}

function Start-HBWorker([string]$Kind, [string]$GameDir) {
    if ($script:HB.Preview) { return }
    $sync = [hashtable]::Synchronized(@{
        Steps = [System.Collections.ArrayList]::Synchronized((New-Object System.Collections.ArrayList))
        Phase = 'STARTING'; Done = $false; Cancel = $false; Error = $null })
    $ps = [PowerShell]::Create()
    [void]$ps.AddCommand($HB_Self).AddParameter('Worker').AddParameter('Sync', $sync).AddParameter('Kind', $Kind).AddParameter('GameDir', $GameDir).AddParameter('Tier', [string]$script:HB.ForcedTier)
    $script:HB.Job = @{ PS = $ps; Handle = $ps.BeginInvoke(); Sync = $sync }
    $script:HB.Busy = $true
}

# ------------------------------------------------------------------ the boost (runs in the worker)
# Same order as Main in GameBooster.bat. Only the console lines became window lines.
function Set-HBPhase($Sync, [string]$Text) { $Sync.Phase = $Text.ToUpperInvariant() }
function Add-HBNote($Sync, [string]$Label, [string]$Result, [string]$Tone = '') {
    [void]$Sync.Steps.Add(@{ Label = $Label; Result = $Result; Tone = $Tone })
}

function Invoke-HBWorker($Sync, [string]$Kind, [string]$GameDir, [string]$TierArg) {
    Set-HBPhase $Sync 'Checking the last session'
    $left = Read-GBState
    if ($left) {
        Add-HBNote $Sync 'Last session did not finish' 'putting your PC back first' 'Red'
        Restore-GBState $left; Remove-GBState
        Add-HBNote $Sync 'Last session' 'OK (put back)'
    } elseif ($Kind -eq 'restore') { Add-HBNote $Sync 'Last session' 'OK (nothing to put back)' }
    if ($Kind -eq 'restore') { Set-HBPhase $Sync 'Restored'; return }

    Set-HBPhase $Sync 'Reading this PC'
    $specs = Get-GBSpecs
    $forced = Get-GBForcedTier $(if ($TierArg) { "-tier $TierArg" } else { '' })
    $tier = if ($forced) { $forced } else { Get-GBTier $specs }
    $plan = Get-GBProfile $tier
    $games = @(Get-GBGames)
    $game = $null
    if ($GameDir) {
        $game = @($games | Where-Object { $_.InstallDir -eq $GameDir }) | Select-Object -First 1
        if (-not $game) {
            Add-HBNote $Sync 'Game' 'FAILED (not found again - nothing was changed)' 'Red'
            Set-HBPhase $Sync 'Stopped - nothing was changed'
            return
        }
    }
    Invoke-HBSession $Sync $game $games $specs $plan
}

function Invoke-HBSession($Sync, $game, [object[]]$games, $specs, $plan) {
    $state = New-GBState
    Save-GBState $state
    try {
        Set-HBPhase $Sync 'Boosting'
        Invoke-GBBoost $state $specs $plan
        if ($game) {
            Set-HBPhase $Sync "Starting $($game.Name)"
            $exeNames = Get-GBExeNames $game.InstallDir
            try {
                if ($game.Source -eq 'GOG') { Start-Process -FilePath $game.Launch -WorkingDirectory $game.InstallDir -ErrorAction Stop }
                else { Start-Process $game.Launch -ErrorAction Stop }
            } catch { Add-HBNote $Sync 'Start the game' "SKIPPED (start $($game.Name) yourself now)" }
            $dir = $game.InstallDir
            Set-HBPhase $Sync 'Waiting for the game (up to 3 min)'
            if (-not (Wait-GBGameStart $dir $exeNames 180)) {
                Add-HBNote $Sync 'Game start' 'SKIPPED (it did not start within 3 minutes)'
                return
            }
        } else {
            Set-HBPhase $Sync 'Start your game now (waiting up to 10 min)'
            $found = Find-GBStartedGame @(Get-GBLibraryRoots $games) 600
            if (-not $found) {
                Add-HBNote $Sync 'Game start' 'SKIPPED (no game was detected within 10 minutes)'
                return
            }
            $dir = $found.Dir
            $exeNames = Get-GBExeNames $dir
            Add-HBNote $Sync 'Detected' "OK ($($found.Name))"
        }
        Set-HBPhase $Sync 'Game running - keep this window open'
        Watch-GBGame $dir $exeNames $plan.LowerBrowsers
        Add-HBNote $Sync 'Game closed' 'OK'
    }
    finally {
        Set-HBPhase $Sync 'Putting your PC back'
        Restore-GBOtherPriorities
        Restore-GBState $state
        Remove-GBState
        Add-HBNote $Sync 'Put back' 'OK (restored)'
        Set-HBPhase $Sync 'Restored - thanks for playing'
    }
}

# ------------------------------------------------------------------ window
$HB_Xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Game Booster HIGH" Width="1280" Height="900" MinWidth="1120" MinHeight="760"
        WindowStartupLocation="CenterScreen" Background="#000000" Foreground="#48c996"
        FontFamily="Consolas" FontSize="13" UseLayoutRounding="True" SnapsToDevicePixels="True"
        TextOptions.TextFormattingMode="Display">
  <Window.Resources>
    <SolidColorBrush x:Key="Text" Color="#48c996"/>
    <SolidColorBrush x:Key="Dim" Color="#3a9e78"/>
    <SolidColorBrush x:Key="Line" Color="#17604a"/>
    <SolidColorBrush x:Key="Frame" Color="#2a8462"/>
    <SolidColorBrush x:Key="Red" Color="#ff2a40"/>
    <SolidColorBrush x:Key="Glass" Color="#D6000000"/>

    <Style x:Key="Panel" TargetType="HeaderedContentControl">
      <Setter Property="BorderBrush" Value="{StaticResource Frame}"/>
      <Setter Property="Foreground" Value="{StaticResource Text}"/>
      <Setter Property="Focusable" Value="False"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="HeaderedContentControl">
            <Grid Margin="0,11,0,0">
              <Border BorderBrush="#1448c996" BorderThickness="4" Margin="-4"/>
              <Border BorderBrush="#2248c996" BorderThickness="1" Margin="-1"/>
              <Border Background="{StaticResource Glass}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="1">
                <Border BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="1" Margin="3" Padding="14,20,14,12">
                  <ContentPresenter/>
                </Border>
              </Border>
              <Border Background="#000000" HorizontalAlignment="Left" VerticalAlignment="Top" Margin="12,-11,0,0" Padding="7,1">
                <ContentPresenter ContentSource="Header" TextBlock.FontSize="18" TextBlock.FontWeight="Bold"
                                  TextBlock.Foreground="{TemplateBinding Foreground}"/>
              </Border>
            </Grid>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style TargetType="Button">
      <Setter Property="Foreground" Value="{StaticResource Text}"/>
      <Setter Property="Background" Value="Transparent"/>
      <Setter Property="BorderBrush" Value="{StaticResource Frame}"/>
      <Setter Property="FontSize" Value="14"/>
      <Setter Property="Padding" Value="12,0"/>
      <Setter Property="MinHeight" Value="40"/>
      <Setter Property="Margin" Value="0,0,10,0"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="b" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}"
                    BorderThickness="1" Padding="{TemplateBinding Padding}">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center" TextBlock.Foreground="{TemplateBinding Foreground}"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="BorderBrush" Value="#c8fae4"/></Trigger>
              <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="b" Property="BorderBrush" Value="#c8fae4"/></Trigger>
              <Trigger Property="IsPressed" Value="True"><Setter TargetName="b" Property="Background" Value="#48c996"/><Setter Property="Foreground" Value="#000000"/></Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter Property="Foreground" Value="#17604a"/><Setter TargetName="b" Property="BorderBrush" Value="#17604a"/><Setter Property="Cursor" Value="Arrow"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="BoostButton" TargetType="Button" BasedOn="{StaticResource {x:Type Button}}">
      <Setter Property="Background" Value="#4da843"/>
      <Setter Property="BorderBrush" Value="#4da843"/>
      <Setter Property="Foreground" Value="#000000"/>
      <Setter Property="FontSize" Value="17"/>
      <Setter Property="FontWeight" Value="Bold"/>
      <Setter Property="Padding" Value="16,0"/>
      <Setter Property="MinHeight" Value="44"/>
      <Style.Triggers>
        <Trigger Property="IsEnabled" Value="False"><Setter Property="Background" Value="#14290f"/></Trigger>
      </Style.Triggers>
    </Style>

    <Style x:Key="Tab" TargetType="RadioButton">
      <Setter Property="Foreground" Value="{StaticResource Text}"/>
      <Setter Property="FontSize" Value="19"/>
      <Setter Property="FontWeight" Value="Bold"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="RadioButton">
            <Border x:Name="b" Background="Transparent" Height="40" Margin="2">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center" TextBlock.Foreground="{TemplateBinding Foreground}"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="#1a48c996"/></Trigger>
              <Trigger Property="IsChecked" Value="True"><Setter TargetName="b" Property="Background" Value="#48c996"/><Setter Property="Foreground" Value="#000000"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style TargetType="ScrollBar">
      <Setter Property="Width" Value="8"/>
      <Setter Property="MinWidth" Value="8"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ScrollBar">
            <Border Background="#99000000">
              <Track x:Name="PART_Track" IsDirectionReversed="True">
                <Track.Thumb>
                  <Thumb><Thumb.Template><ControlTemplate TargetType="Thumb"><Border Background="#2a8462"/></ControlTemplate></Thumb.Template></Thumb>
                </Track.Thumb>
              </Track>
            </Border>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <DataTemplate x:Key="DotRow">
      <DockPanel Margin="0,3">
        <TextBlock DockPanel.Dock="Left" Text="{Binding Key}" Foreground="{Binding Brush}"/>
        <TextBlock DockPanel.Dock="Right" Text="{Binding Value}" Foreground="{Binding Brush}" Margin="8,0,0,0"/>
        <TextBlock Text="{Binding Dots}" Foreground="#5d6862" Margin="8,0,0,0" ClipToBounds="True" TextWrapping="NoWrap"/>
      </DockPanel>
    </DataTemplate>
    <DataTemplate x:Key="StepRow">
      <StackPanel Margin="0,3,0,5">
        <TextBlock Text="{Binding Key}" Foreground="#3a9e78" TextTrimming="CharacterEllipsis"/>
        <TextBlock Text="{Binding Value}" Foreground="{Binding Brush}" Margin="16,1,0,0" TextWrapping="Wrap"/>
      </StackPanel>
    </DataTemplate>
    <DataTemplate x:Key="LogRow">
      <TextBlock Text="{Binding Text}" Foreground="{Binding Brush}" FontSize="12" TextTrimming="CharacterEllipsis"/>
    </DataTemplate>
    <Style x:Key="GameItem" TargetType="ListBoxItem">
      <Setter Property="AutomationProperties.Name" Value="{Binding Key}"/>
      <Setter Property="Foreground" Value="{StaticResource Text}"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ListBoxItem">
            <Border x:Name="b" Background="Transparent" Padding="10,7" Margin="0,0,0,2">
              <ContentPresenter TextBlock.Foreground="{TemplateBinding Foreground}"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="#1a48c996"/></Trigger>
              <Trigger Property="IsSelected" Value="True"><Setter TargetName="b" Property="Background" Value="#48c996"/><Setter Property="Foreground" Value="#000000"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
  </Window.Resources>

  <Grid x:Name="Root">
    <Image x:Name="SkyImage" Stretch="None" HorizontalAlignment="Left" VerticalAlignment="Top" IsHitTestVisible="False"/>
    <Canvas x:Name="RadarLayer" IsHitTestVisible="False"/>

    <Grid x:Name="Content" Margin="22,12,22,16">
      <Grid.RowDefinitions>
        <RowDefinition Height="Auto"/>
        <RowDefinition Height="Auto"/>
        <RowDefinition Height="Auto"/>
        <RowDefinition Height="*"/>
      </Grid.RowDefinitions>

      <!-- header -->
      <Border x:Name="Header" Grid.Row="0" Background="{StaticResource Glass}" BorderBrush="{StaticResource Frame}" BorderThickness="1">
        <Border BorderBrush="{StaticResource Frame}" BorderThickness="1" Margin="3" Padding="14,6">
          <DockPanel>
            <Button x:Name="MotionBtn" DockPanel.Dock="Right" Content="MOTION: LIVE" Margin="0" MinHeight="34" FontSize="15"/>
            <Border x:Name="AdminChip" DockPanel.Dock="Right" BorderBrush="{StaticResource Text}" BorderThickness="1" Padding="10,3" Margin="0,0,14,0" VerticalAlignment="Center">
              <TextBlock x:Name="AdminText" FontSize="15" Text="ADMIN: ASKED ON BOOST"/>
            </Border>
            <Grid VerticalAlignment="Center" Margin="2,0,26,0">
              <TextBlock Text="GAME BOOSTER" FontSize="34" FontWeight="Bold" Foreground="#2648c996" Margin="-1,-1,0,0"/>
              <TextBlock Text="GAME BOOSTER" FontSize="34" FontWeight="Bold" Foreground="#2648c996" Margin="1,1,0,0"/>
              <TextBlock Text="GAME BOOSTER" FontSize="34" FontWeight="Bold" Foreground="#4da843"/>
            </Grid>
            <TextBlock Text="MODE: HIGH" FontSize="17" VerticalAlignment="Center" Margin="0,0,24,0"/>
            <TextBlock x:Name="HeadTier" Text="TIER: MID" FontSize="17" VerticalAlignment="Center" Margin="0,0,24,0"/>
            <TextBlock Text="BOOST + DEBLOAT, SETTINGS PUT BACK AFTER" FontSize="13" Foreground="#3a9e78" VerticalAlignment="Center" TextTrimming="CharacterEllipsis"/>
          </DockPanel>
        </Border>
      </Border>

      <!-- status + log | radar port -->
      <Grid Grid.Row="1" Margin="0,8,0,0">
        <Grid.ColumnDefinitions>
          <ColumnDefinition Width="580"/>
          <ColumnDefinition Width="26"/>
          <ColumnDefinition Width="*"/>
        </Grid.ColumnDefinitions>
        <StackPanel Grid.Column="0">
          <HeaderedContentControl x:Name="StatusPanel" Style="{StaticResource Panel}" Header=":: STATUS ::">
            <StackPanel>
              <StackPanel Orientation="Horizontal" Margin="0,0,0,8">
                <TextBlock Text="BANK 1" Foreground="#3a9e78" Width="66" VerticalAlignment="Center" FontSize="14"/>
                <Border x:Name="TierChip" Background="#48c996" Padding="9,2"><TextBlock x:Name="Bank1Tier" Foreground="#000000" FontSize="17" FontWeight="Bold" Text="TIER: MID"/></Border>
                <TextBlock x:Name="Bank1Apps" Margin="20,0,0,0" FontSize="17" FontWeight="Bold" VerticalAlignment="Center"/>
                <TextBlock x:Name="Bank1Svc" Margin="20,0,0,0" FontSize="17" FontWeight="Bold" VerticalAlignment="Center"/>
              </StackPanel>
              <StackPanel Orientation="Horizontal">
                <TextBlock Text="BANK 2" Foreground="#3a9e78" Width="66" VerticalAlignment="Center" FontSize="14"/>
                <Border x:Name="StateChip" Background="#48c996" Padding="9,2"><TextBlock x:Name="Bank2State" Foreground="#000000" FontSize="17" FontWeight="Bold"/></Border>
                <TextBlock x:Name="Bank2Games" Margin="20,0,0,0" FontSize="17" FontWeight="Bold" VerticalAlignment="Center"/>
                <TextBlock x:Name="Bank2Priority" Margin="20,0,0,0" FontSize="17" FontWeight="Bold" VerticalAlignment="Center"/>
              </StackPanel>
              <WrapPanel Margin="0,14,0,0">
                <Button x:Name="BoostBtn" Style="{StaticResource BoostButton}" Content="BOOST + START GAME"/>
                <Button x:Name="RestoreBtn" Content="RESTORE NOW"/>
                <Button x:Name="TierBtn" Content="TIER: AUTO"/>
                <Button x:Name="RescanBtn" Content="RESCAN" Margin="0"/>
              </WrapPanel>
            </StackPanel>
          </HeaderedContentControl>
          <HeaderedContentControl x:Name="LogPanel" Style="{StaticResource Panel}" Header=":: LOG ::" Margin="0,14,0,0">
            <ItemsControl x:Name="LogList" ItemTemplate="{StaticResource LogRow}" Height="150"/>
          </HeaderedContentControl>
        </StackPanel>

        <Grid x:Name="Port" Grid.Column="2" Margin="0,11,0,0">
          <Path Data="M0,26 L0,0 26,0" Stroke="#2a8462" StrokeThickness="2" HorizontalAlignment="Left" VerticalAlignment="Top"/>
          <Path Data="M0,0 L26,0 26,26" Stroke="#2a8462" StrokeThickness="2" HorizontalAlignment="Right" VerticalAlignment="Top"/>
          <Border x:Name="PortBar" VerticalAlignment="Bottom" Height="28" Background="{StaticResource Glass}" BorderBrush="#2a8462" BorderThickness="1">
            <DockPanel Margin="10,0" VerticalAlignment="Center">
              <TextBlock x:Name="PortRight" DockPanel.Dock="Right" Foreground="#3a9e78" FontSize="12"/>
              <TextBlock x:Name="PortLeft" Foreground="#3a9e78" FontSize="12"/>
            </DockPanel>
          </Border>
        </Grid>
      </Grid>

      <!-- tabs -->
      <Border x:Name="TabBar" Grid.Row="2" Margin="0,18,0,0" Background="{StaticResource Glass}" BorderBrush="{StaticResource Frame}" BorderThickness="1">
        <Border BorderBrush="{StaticResource Frame}" BorderThickness="1" Margin="3">
          <UniformGrid Columns="4">
            <RadioButton x:Name="TabGames" Style="{StaticResource Tab}" GroupName="tabs" Content="GAMES" IsChecked="True"/>
            <RadioButton x:Name="TabChanges" Style="{StaticResource Tab}" GroupName="tabs" Content="WHAT IT CHANGES"/>
            <RadioButton x:Name="TabDebloat" Style="{StaticResource Tab}" GroupName="tabs" Content="DEBLOAT"/>
            <RadioButton x:Name="TabRestore" Style="{StaticResource Tab}" GroupName="tabs" Content="RESTORE"/>
          </UniformGrid>
        </Border>
      </Border>

      <!-- page | session -->
      <Grid Grid.Row="3" Margin="0,10,0,0">
        <Grid.ColumnDefinitions>
          <ColumnDefinition Width="*"/>
          <ColumnDefinition Width="26"/>
          <ColumnDefinition Width="400"/>
        </Grid.ColumnDefinitions>
        <HeaderedContentControl x:Name="PagePanel" Grid.Column="0" Style="{StaticResource Panel}" Header=":: PICK YOUR GAME ::">
          <Grid>
            <DockPanel x:Name="PageGames">
              <TextBlock x:Name="GameHint" DockPanel.Dock="Bottom" Foreground="#3a9e78" TextWrapping="Wrap" Margin="0,8,0,0"/>
              <ListBox x:Name="GameList" Background="Transparent" BorderThickness="0" ItemContainerStyle="{StaticResource GameItem}"
                       ScrollViewer.HorizontalScrollBarVisibility="Disabled">
                <ListBox.ItemTemplate>
                  <DataTemplate>
                    <DockPanel>
                      <TextBlock DockPanel.Dock="Left" Text="{Binding Key}" FontSize="15"/>
                      <TextBlock DockPanel.Dock="Right" Text="{Binding Value}" FontSize="15" Margin="8,0,0,0"/>
                      <TextBlock Text="{Binding Dots}" FontSize="15" Opacity="0.45" Margin="8,0,0,0" ClipToBounds="True"/>
                    </DockPanel>
                  </DataTemplate>
                </ListBox.ItemTemplate>
              </ListBox>
            </DockPanel>
            <ScrollViewer x:Name="PageChanges" Visibility="Collapsed" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
              <StackPanel Margin="0,0,12,0">
                <ItemsControl x:Name="ChangeList" ItemTemplate="{StaticResource DotRow}"/>
                <TextBlock Foreground="#3a9e78" TextWrapping="Wrap" Margin="0,10,0,0" Text="ALL OF IT IS TEMPORARY. WHAT WAS CHANGED IS WRITTEN DOWN FIRST (ADMIN-ONLY REGISTRY KEY) AND PUT BACK WHEN THE GAME CLOSES. CLOSED APPS STAY CLOSED UNTIL YOU OPEN THEM."/>
              </StackPanel>
            </ScrollViewer>
            <ScrollViewer x:Name="PageDebloat" Visibility="Collapsed" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
              <StackPanel Margin="0,0,12,0">
                <TextBlock Foreground="#3a9e78" TextWrapping="Wrap" Margin="0,0,0,10" Text="TEMPORARY DEBLOAT: APPS ARE CLOSED, NOT UNINSTALLED: OPEN THEM AGAIN WHEN YOU NEED THEM. SERVICES ARE PAUSED ONLY IF THEY WERE RUNNING, AND STARTED AGAIN AFTER. NOTHING IS REMOVED FROM WINDOWS."/>
                <Grid>
                  <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="28"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                  <StackPanel Grid.Column="0">
                    <TextBlock x:Name="AppHead" FontWeight="Bold" FontSize="15" Margin="0,0,0,4"/>
                    <ItemsControl x:Name="AppList" ItemTemplate="{StaticResource DotRow}"/>
                  </StackPanel>
                  <StackPanel Grid.Column="2">
                    <TextBlock x:Name="SvcHead" FontWeight="Bold" FontSize="15" Margin="0,0,0,4"/>
                    <ItemsControl x:Name="SvcList" ItemTemplate="{StaticResource DotRow}"/>
                  </StackPanel>
                </Grid>
              </StackPanel>
            </ScrollViewer>
            <ScrollViewer x:Name="PageRestore" Visibility="Collapsed" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
              <StackPanel>
                <ItemsControl x:Name="RestoreList" ItemTemplate="{StaticResource DotRow}"/>
                <TextBlock x:Name="RestoreHint" Foreground="#3a9e78" TextWrapping="Wrap" Margin="0,10,0,0"/>
              </StackPanel>
            </ScrollViewer>
          </Grid>
        </HeaderedContentControl>

        <HeaderedContentControl x:Name="SessionPanel" Grid.Column="2" Style="{StaticResource Panel}" Header=":: SESSION ::">
          <DockPanel>
            <TextBlock x:Name="PhaseText" DockPanel.Dock="Top" FontSize="18" FontWeight="Bold" TextWrapping="Wrap" Text="READY"/>
            <Border DockPanel.Dock="Top" Height="1" Background="#17604a" Margin="0,8,0,6"/>
            <Button x:Name="EndBtn" DockPanel.Dock="Bottom" Content="END BOOST + PUT SETTINGS BACK" Margin="0,8,0,0" Visibility="Collapsed"/>
            <ScrollViewer x:Name="StepScroll" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
              <ItemsControl x:Name="StepList" ItemTemplate="{StaticResource StepRow}"/>
            </ScrollViewer>
          </DockPanel>
        </HeaderedContentControl>
      </Grid>
    </Grid>
  </Grid>
</Window>
'@
$HB_Names = @('Root', 'SkyImage', 'RadarLayer', 'Content', 'Header', 'MotionBtn', 'AdminChip', 'AdminText', 'HeadTier',
              'StatusPanel', 'TierChip', 'Bank1Tier', 'Bank1Apps', 'Bank1Svc', 'StateChip', 'Bank2State', 'Bank2Games', 'Bank2Priority',
              'BoostBtn', 'RestoreBtn', 'TierBtn', 'RescanBtn', 'LogPanel', 'LogList', 'Port', 'PortBar', 'PortLeft', 'PortRight', 'TabBar',
              'TabGames', 'TabChanges', 'TabDebloat', 'TabRestore', 'PagePanel', 'PageGames', 'GameHint', 'GameList', 'PageChanges',
              'ChangeList', 'PageDebloat', 'AppHead', 'AppList', 'SvcHead', 'SvcList', 'PageRestore', 'RestoreList', 'RestoreHint',
              'SessionPanel', 'PhaseText', 'EndBtn', 'StepScroll', 'StepList')
$HB_Pages = [ordered]@{ GAMES = @('PageGames', ':: PICK YOUR GAME ::'); CHANGES = @('PageChanges', ':: WHAT A BOOST CHANGES ::')
                        DEBLOAT = @('PageDebloat', ':: DEBLOAT (TEMPORARY) ::'); RESTORE = @('PageRestore', ':: RESTORE / UNDO ::') }

function New-HBUi {
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
    $reader = New-Object System.Xml.XmlNodeReader ([xml]$HB_Xaml)
    $win = [Windows.Markup.XamlReader]::Load($reader)
    $ui = @{ Window = $win }
    foreach ($n in $HB_Names) { $ui[$n] = $win.FindName($n) }
    $ui
}

function Get-HBColor([string]$Hex, [double]$Alpha = 1.0) {
    $h = $Hex.TrimStart('#')
    $a = [byte][Math]::Round(255 * [Math]::Max(0.0, [Math]::Min(1.0, $Alpha)))
    [Windows.Media.Color]::FromArgb($a, [Convert]::ToByte($h.Substring(0, 2), 16), [Convert]::ToByte($h.Substring(2, 2), 16), [Convert]::ToByte($h.Substring(4, 2), 16))
}
function Get-HBBrush([string]$Hex, [double]$Alpha = 1.0) {
    $b = New-Object Windows.Media.SolidColorBrush (Get-HBColor $Hex $Alpha)
    $b.Freeze(); $b
}
function Get-HBPoint([double]$Cx, [double]$Cy, [double]$Deg, [double]$R) {
    $a = $Deg * [Math]::PI / 180
    New-Object Windows.Point ($Cx + [Math]::Sin($a) * $R), ($Cy - [Math]::Cos($a) * $R)
}
function New-HBText([string]$Text, [double]$Size, $Brush) {
    $tf = New-Object Windows.Media.Typeface 'Consolas'
    New-Object Windows.Media.FormattedText $Text, ([Globalization.CultureInfo]::InvariantCulture), ([Windows.FlowDirection]::LeftToRight), $tf, $Size, $Brush, 1.0
}

# Fills every label and list from $script:HB (the model). Cheap: called after each change.
function Update-HBView {
    $ui = $script:UI; $hb = $script:HB
    $ui.HeadTier.Text = "TIER: $($hb.Tier)"
    $ui.AdminText.Text = if ($hb.Preview) { 'PREVIEW: NOTHING APPLIES' } elseif ($hb.Admin) { 'ADMIN: YES' } else { 'ADMIN: ASKED ON BOOST' }
    $ui.Bank1Tier.Text = "TIER: $($hb.Tier)"
    $ui.Bank1Apps.Text = "APPS: $(@($hb.Plan.Apps).Count)"
    $ui.Bank1Svc.Text = "SERVICES: $(@($hb.Plan.Services).Count)"
    $pending = [bool]$hb.Pending
    $ui.Bank2State.Text = if ($pending) { 'RESTORE PENDING' } else { 'STATE: CLEAN' }
    $ui.StateChip.Background = if ($pending) { Get-HBBrush $HB_C.Red } else { Get-HBBrush $HB_C.Text }
    $ui.Bank2Games.Text = "GAMES: $(@($hb.Games).Count)"
    $ui.Bank2Priority.Text = 'UNDO: AUTOMATIC'
    $ui.TierBtn.Content = if ($hb.ForcedTier) { "TIER: $($hb.ForcedTier.ToUpperInvariant())" } else { 'TIER: AUTO' }

    $ui.BoostBtn.IsEnabled = -not $hb.Preview -and -not $hb.Busy
    $ui.BoostBtn.Content = if ($hb.Preview) { 'BOOST (PREVIEW)' } elseif ($hb.Game) { 'BOOST + START GAME' } else { 'BOOST + WAIT FOR GAME' }
    $ui.RestoreBtn.IsEnabled = $pending -and -not $hb.Preview -and -not $hb.Busy
    $ui.TierBtn.IsEnabled = -not $hb.Busy
    $ui.RescanBtn.IsEnabled = -not $hb.Busy
    $ui.EndBtn.Visibility = if ($hb.Busy) { 'Visible' } else { 'Collapsed' }

    $lines = Set-HBCompact $ui.Root.ActualHeight
    $ui.LogList.ItemsSource = @($hb.Log | Select-Object -Last $lines)
    $ui.ChangeList.ItemsSource = @(Get-HBChangeRows $hb.Plan $hb.Specs $hb.Results)
    $deb = Get-HBDebloatRows $hb.Plan
    $ui.AppHead.Text = "APPS TO CLOSE ($(@($deb.Apps).Count))"
    $ui.SvcHead.Text = "SERVICES TO PAUSE ($(@($deb.Services).Count))"
    $ui.AppList.ItemsSource = $deb.Apps
    $ui.SvcList.ItemsSource = $deb.Services
    $ui.RestoreList.ItemsSource = @(Get-HBRestoreRows $hb.Pending)
    $ui.RestoreHint.Text = if ($pending) { 'A BOOST DID NOT FINISH (THE WINDOW WAS CLOSED OR THE PC TURNED OFF). PRESS RESTORE NOW: WINDOWS ASKS FOR ADMIN RIGHTS, THEN ONLY THESE SETTINGS ARE PUT BACK. STARTING A BOOST DOES THE SAME FIRST.' } else { 'NOTHING TO PUT BACK. AFTER EVERY BOOST THE PC IS PUT BACK BY ITSELF WHEN THE GAME CLOSES, OR WHEN YOU PRESS END BOOST.' }
    if ($pending -and -not $ui.TabRestore.IsChecked) { $ui.TabRestore.Foreground = Get-HBBrush $HB_C.Red }
    else { $ui.TabRestore.ClearValue([Windows.Controls.Control]::ForegroundProperty) }

    $ui.PhaseText.Text = $hb.Phase
    $ui.PhaseText.Foreground = if ($hb.Error) { Get-HBBrush $HB_C.Red } elseif ($hb.Phase -like 'RESTORED*') { Get-HBBrush $HB_C.Brand } else { Get-HBBrush $HB_C.Text }
    $steps = @(Get-HBStepRows $hb.Results)
    if ($hb.Error) { $steps += New-HBRow 'Error' $hb.Error 'Red' }
    if (-not $steps.Count) { $steps = @(New-HBRow 'Nothing changed yet' 'press BOOST when you are ready' 'Dim') }
    $ui.StepList.ItemsSource = $steps
    $ui.StepScroll.ScrollToEnd()
    $ui.PortLeft.Text = 'SWEEP // WHAT A BOOST TOUCHES'
    $ui.PortRight.Text = 'RINGS, INSIDE OUT: P M A S C'
}

# On a short window the log shows fewer lines, so the pages below keep their room. Returns the line count.
function Set-HBCompact([double]$Height) {
    $lines = if ($Height -gt 0 -and $Height -lt 820) { 6 } else { 10 }
    $script:UI.LogList.Height = $lines * 15
    $lines
}

function Update-HBGameList {
    $ui = $script:UI; $hb = $script:HB
    $rows = New-Object System.Collections.Generic.List[object]
    $i = 0
    foreach ($g in @($hb.Games)) { $i++; $rows.Add([pscustomobject]@{ Key = ('{0:00}  {1}' -f $i, ([string]$g.Name).ToUpperInvariant()); Value = ([string]$g.Source).ToUpperInvariant(); Dots = ('.' * 220); Game = $g }) }
    $rows.Add([pscustomobject]@{ Key = '00  I WILL START THE GAME MYSELF'; Value = 'ANY LAUNCHER'; Dots = ('.' * 220); Game = $null })
    $ui.GameList.ItemsSource = $rows.ToArray()
    $ui.GameList.SelectedIndex = 0
    $ui.GameHint.Text = if (@($hb.Games).Count) { 'NOTHING IS CHANGED UNTIL YOU PRESS BOOST. THEN WINDOWS ASKS FOR ADMIN RIGHTS, THE PC IS BOOSTED AND THE GAME STARTS. KEEP THE WINDOW OPEN WHILE YOU PLAY.' } else { 'NO STEAM, EPIC OR GOG GAMES WERE FOUND. PICK 00, PRESS BOOST, THEN START YOUR GAME ANY WAY YOU LIKE.' }
}

function Add-HBLog([string]$Text, [string]$Tone = 'Text') {
    $script:HB.Log = @($script:HB.Log) + [pscustomobject]@{ Text = $Text; Brush = $HB_C[$Tone] }
}

# Reads this PC (read-only), or loads the made-up preview PC.
function Invoke-HBScan {
    $hb = $script:HB
    if ($hb.Preview) {
        $d = Get-HBPreviewData $hb.Scenario
        $hb.Specs = $d.Specs; $hb.Games = $d.Games; $hb.Pending = $d.Pending
        if (-not $hb.Busy) { $hb.Results = $d.Results; $hb.Phase = $d.Phase }
    } else {
        $hb.Specs = Get-GBSpecs
        $hb.Games = @(Get-GBGames)
        $hb.Pending = Get-HBPendingState
    }
    Set-HBTier
    $hb.Log = Get-HBScanLog $hb.Specs $hb.Games $hb.Pending $hb.Tier $hb.Preview
    if ($hb.Admin -and -not $hb.Preview) { Add-HBLog 'GB> RUNNING WITH ADMIN RIGHTS.' 'Dim' }
}
function Set-HBTier {
    $hb = $script:HB
    $forced = Get-GBForcedTier $(if ($hb.ForcedTier) { "-tier $($hb.ForcedTier)" } else { '' })
    $hb.Tier = if ($forced) { $forced } else { Get-GBTier $hb.Specs }
    $hb.Plan = Get-GBProfile $hb.Tier
}

# ------------------------------------------------------------------ the living background
# Built for software drawing too (many PCs draw WPF without the GPU, and every frame then costs CPU):
# only the radar port changes every frame (sweep, blips, drifting glyphs, roll band). The nebula is a
# small picture redrawn every 4 s and stretched (it is all soft glow). Far rings, dial, the background
# glyphs, scanlines and vignette are one picture, redrawn only when the data or the window size changes.
function Get-HBPortRect {
    $ui = $script:UI
    $p = $ui.Port.TranslatePoint((New-Object Windows.Point 0, 0), $ui.Root)
    New-Object Windows.Rect $p.X, $p.Y, $ui.Port.ActualWidth, $ui.Port.ActualHeight
}

# Nebula blobs: x, y, radius (parts of the window), colour, strength, speed.
$HB_Blobs = @(@(0.16, 0.22, 0.62, $HB_C.Text, 0.24, 0.035), @(0.84, 0.70, 0.66, $HB_C.Text, 0.20, 0.025),
              @(0.42, 0.92, 0.52, $HB_C.Brand, 0.22, 0.03), @(0.68, 0.10, 0.40, $HB_C.Hot, 0.10, 0.045))
function Get-HBBlob([int]$B, [double]$T, [double]$W, [double]$H) {
    $bl = $HB_Blobs[$B]
    [pscustomobject]@{
        X = $W * ($bl[0] + 0.09 * [Math]::Sin($T * $bl[5] * 2.1 + $B * 1.7))
        Y = $H * ($bl[1] + 0.07 * [Math]::Cos($T * $bl[5] * 1.7 + $B * 2.3))
        R = [Math]::Max($W, $H) * $bl[2] * (1 + 0.10 * [Math]::Sin($T * $bl[5] * 3 + $B))
        Colour = $bl[3]; Alpha = $bl[4]
    }
}

function Update-HBNebula([double]$T) {
    $ui = $script:UI
    $W = [Math]::Max(12, $ui.Root.ActualWidth / 6); $H = [Math]::Max(12, $ui.Root.ActualHeight / 6)
    $dv = New-Object Windows.Media.DrawingVisual
    $dc = $dv.RenderOpen()
    $dc.DrawRectangle([Windows.Media.Brushes]::Black, $null, (New-Object Windows.Rect 0, 0, $W, $H))
    for ($b = 0; $b -lt $HB_Blobs.Count; $b++) {
        $n = Get-HBBlob $b $T $W $H
        $g = New-Object Windows.Media.RadialGradientBrush
        $g.GradientStops.Add((New-Object Windows.Media.GradientStop (Get-HBColor $n.Colour $n.Alpha), 0))
        $g.GradientStops.Add((New-Object Windows.Media.GradientStop (Get-HBColor $n.Colour ($n.Alpha * 0.35)), 0.55))
        $g.GradientStops.Add((New-Object Windows.Media.GradientStop (Get-HBColor $n.Colour 0), 1))
        $dc.DrawEllipse($g, $null, (New-Object Windows.Point $n.X, $n.Y), $n.R, $n.R)
    }
    $dc.Close()
    $small = New-Object Windows.Media.Imaging.RenderTargetBitmap ([int][Math]::Ceiling($W)), ([int][Math]::Ceiling($H)), 96, 96, ([Windows.Media.PixelFormats]::Pbgra32)
    $small.Render($dv)
    # one full-size picture (nebula + still layer): every frame then only copies it, no scaling, no blending
    $FW = [Math]::Max(1, $ui.Root.ActualWidth); $FH = [Math]::Max(1, $ui.Root.ActualHeight)
    $dpi = [Windows.Media.VisualTreeHelper]::GetDpi($ui.Root)
    $dv2 = New-Object Windows.Media.DrawingVisual
    $dc2 = $dv2.RenderOpen()
    $dc2.DrawImage($small, (New-Object Windows.Rect 0, 0, $FW, $FH))
    if ($script:HB.Overlay) { $dc2.DrawImage($script:HB.Overlay, (New-Object Windows.Rect 0, 0, $FW, $FH)) }
    $dc2.Close()
    $pw = [int][Math]::Ceiling($FW * $dpi.DpiScaleX); $ph = [int][Math]::Ceiling($FH * $dpi.DpiScaleY)
    # Drawn over the last picture (it covers everything), so a new one of 4 MB is not needed every 4 s.
    $bmp = $ui.SkyImage.Source
    if (-not $bmp -or $bmp.PixelWidth -ne $pw -or $bmp.PixelHeight -ne $ph -or $bmp.DpiX -ne $dpi.PixelsPerInchX) {
        $bmp = New-Object Windows.Media.Imaging.RenderTargetBitmap $pw, $ph, ($dpi.PixelsPerInchX), ($dpi.PixelsPerInchY), ([Windows.Media.PixelFormats]::Pbgra32)
        $ui.SkyImage.Source = $bmp
    }
    $bmp.Render($dv2)
}

$HB_Glyphs = @([string][char]0x2591, [string][char]0x2592, [string][char]0x2593, [string][char]0x2588, [string][char]0x2580,
               [string][char]0x2584, [string][char]0x258C, [string][char]0x2590, [string][char]0x25A0, [string][char]0x25AA,
               [string][char]0x00B7, '0', '1', 'F', '7', 'A', 'P', 'S')
function Get-HBGlyphCount([double]$W, [double]$H) { [int][Math]::Round([Math]::Min(170, [Math]::Max(70, $W * $H / 11000))) }

# The still layer over the nebula: far rings, cross hair, the dial, background glyphs, scanlines, vignette.
function Update-HBOverlay {
    $ui = $script:UI; $hb = $script:HB
    $W = [Math]::Max(1, $ui.Root.ActualWidth); $H = [Math]::Max(1, $ui.Root.ActualHeight)
    $d = $hb.Dial; $port = $hb.PortRect
    $dpi = [Windows.Media.VisualTreeHelper]::GetDpi($ui.Root)
    $dv = New-Object Windows.Media.DrawingVisual
    $dc = $dv.RenderOpen()
    # background glyphs (the port has its own, moving ones); the panels dim them like frosted glass
    $rnd = New-Object Random 1979
    $txtCache = @{}
    $glyphBrush = Get-HBBrush $HB_C.Text
    for ($i = 0; $i -lt (Get-HBGlyphCount $W $H); $i++) {
        $x = $rnd.NextDouble() * $W; $y = $rnd.NextDouble() * $H
        $ch = $HB_Glyphs[$rnd.Next($HB_Glyphs.Count)]; $sz = @(14, 18, 24)[$rnd.Next(3)]; $a = 0.14 + $rnd.NextDouble() * 0.22
        if ($port -and $port.Contains($x, $y)) { continue }
        $key = "$ch|$sz"
        if (-not $txtCache.ContainsKey($key)) { $txtCache[$key] = New-HBText $ch $sz $glyphBrush }
        $dc.PushOpacity($a)
        $dc.DrawText($txtCache[$key], (New-Object Windows.Point ([Math]::Round($x)), ([Math]::Round($y))))
        $dc.Pop()
    }
    if ($d) {
        $cx = $d.Cx; $cy = $d.Cy; $R = $d.R
        # far rings and the cross hair
        $ks = @(@(1.38, 0.28), @(1.85, 0.22), @(2.5, 0.18), @(3.4, 0.15), @(4.6, 0.12), @(6.2, 0.10))
        for ($n = 0; $n -lt $ks.Count; $n++) {
            $pen = New-Object Windows.Media.Pen (Get-HBBrush $HB_C.Text $ks[$n][1]), 1
            if ($n % 2) { $pen.DashStyle = [Windows.Media.DashStyle]::new([double[]]@(2, 7), 0) }
            $dc.DrawEllipse($null, $pen, (New-Object Windows.Point $cx, $cy), $R * $ks[$n][0], $R * $ks[$n][0])
        }
        $faint = New-Object Windows.Media.Pen (Get-HBBrush $HB_C.Text 0.07), 1
        $dc.DrawLine($faint, (New-Object Windows.Point 0, $cy), (New-Object Windows.Point $W, $cy))
        $dc.DrawLine($faint, (New-Object Windows.Point $cx, 0), (New-Object Windows.Point $cx, $H))
        # dial: data rings (30..330 degrees), spokes and ticks
        $ringPen = New-Object Windows.Media.Pen (Get-HBBrush $HB_C.Text 0.26), 1
        for ($k = 0; $k -lt 5; $k++) {
            $rr = Get-HBRingRadius $k $R
            $fig = New-Object Windows.Media.PathFigure
            $fig.StartPoint = Get-HBPoint $cx $cy 27 $rr
            $fig.Segments.Add((New-Object Windows.Media.ArcSegment (Get-HBPoint $cx $cy 333 $rr), (New-Object Windows.Size $rr, $rr), 0, $true, ([Windows.Media.SweepDirection]::Clockwise), $true))
            $geo = New-Object Windows.Media.PathGeometry; $geo.Figures.Add($fig)
            $dc.DrawGeometry($null, $ringPen, $geo)
        }
        $spoke = New-Object Windows.Media.Pen (Get-HBBrush $HB_C.Text 0.07), 1
        $tick = New-Object Windows.Media.Pen (Get-HBBrush $HB_C.Text 0.42), 1
        $tickBig = New-Object Windows.Media.Pen (Get-HBBrush $HB_C.Text 0.72), 1
        for ($i = 0; $i -lt 31; $i++) {
            $a = 30 + $i * 10
            $dc.DrawLine($spoke, (Get-HBPoint $cx $cy $a ((Get-HBRingRadius 0 $R) * 0.8)), (Get-HBPoint $cx $cy $a ($R * 1.02)))
            $big = ($i % 5 -eq 0)
            $dc.DrawLine($(if ($big) { $tickBig } else { $tick }), (Get-HBPoint $cx $cy $a ($R * 1.05)), (Get-HBPoint $cx $cy $a ($R * $(if ($big) { 1.13 } else { 1.09 }))))
        }
        $txt = Get-HBBrush $HB_C.Text 0.85
        for ($k = 0; $k -lt 5; $k++) {
            $ft = New-HBText $HB_Letters[$k] 15 $txt
            $p = Get-HBPoint $cx $cy 0 (Get-HBRingRadius $k $R)
            $dc.DrawRectangle([Windows.Media.Brushes]::Black, $null, (New-Object Windows.Rect ($p.X - $ft.Width / 2 - 2), ($p.Y - $ft.Height / 2), ($ft.Width + 4), $ft.Height))
            $dc.DrawText($ft, (New-Object Windows.Point ($p.X - $ft.Width / 2), ($p.Y - $ft.Height / 2)))
        }
        $ft = New-HBText "TIER $($hb.Tier)" 15 $txt
        $p = Get-HBPoint $cx $cy 12 ($R * 1.2)
        $dc.DrawText($ft, (New-Object Windows.Point ($p.X + 2), ($p.Y - $ft.Height / 2)))
        $stateText = if ($hb.Pending) { 'RESTORE PENDING' } elseif ($hb.Busy) { 'BOOSTED' } else { 'CLEAN' }
        $ft = New-HBText $stateText 15 $(if ($hb.Pending) { Get-HBBrush $HB_C.Red 0.95 } else { $txt })
        $p = Get-HBPoint $cx $cy -12 ($R * 1.2)
        $dc.DrawText($ft, (New-Object Windows.Point ($p.X - 2 - $ft.Width), ($p.Y - $ft.Height / 2)))
    }
    # scanlines (a dark line every 3 px) and the vignette
    $line = New-Object Windows.Media.DrawingBrush (New-Object Windows.Media.GeometryDrawing (Get-HBBrush '#000000' 0.30), $null, (New-Object Windows.Media.RectangleGeometry (New-Object Windows.Rect 0, 0, 3, 1)))
    $line.TileMode = 'Tile'; $line.ViewportUnits = 'Absolute'; $line.Viewport = New-Object Windows.Rect 0, 0, 3, 3
    $line.ViewboxUnits = 'Absolute'; $line.Viewbox = New-Object Windows.Rect 0, 0, 3, 3; $line.Stretch = 'Fill'
    $dc.DrawRectangle($line, $null, (New-Object Windows.Rect 0, 0, $W, $H))
    $vig = New-Object Windows.Media.RadialGradientBrush
    $vig.Center = New-Object Windows.Point 0.6, 0.3; $vig.GradientOrigin = $vig.Center; $vig.RadiusX = 0.85; $vig.RadiusY = 0.75
    $vig.GradientStops.Add((New-Object Windows.Media.GradientStop (Get-HBColor '#000000' 0), 0.62))
    $vig.GradientStops.Add((New-Object Windows.Media.GradientStop (Get-HBColor '#000000' 0.40), 1))
    $dc.DrawRectangle($vig, $null, (New-Object Windows.Rect 0, 0, $W, $H))
    $dc.Close()
    $pw = [int][Math]::Ceiling($W * $dpi.DpiScaleX); $ph = [int][Math]::Ceiling($H * $dpi.DpiScaleY)
    $bmp = New-Object Windows.Media.Imaging.RenderTargetBitmap $pw, $ph, ($dpi.PixelsPerInchX), ($dpi.PixelsPerInchY), ([Windows.Media.PixelFormats]::Pbgra32)
    $bmp.Render($dv)
    $bmp.Freeze()
    $hb.Overlay = $bmp
}

# Every few seconds a couple of the moving glyphs in the port change (all copies of one glyph).
function Switch-HBGlyphs {
    $hb = $script:HB
    if (-not $hb.PortGlyphs -or -not $hb.PortGlyphs.Count) { return }
    for ($k = 0; $k -lt 2; $k++) {
        $g = $hb.PortGlyphs[$hb.Rnd.Next($hb.PortGlyphs.Count)]
        $ch = $HB_Glyphs[$hb.Rnd.Next($HB_Glyphs.Count)]
        foreach ($tb in $g) { $tb.Text = $ch }
    }
}

# Radar: sweep wedge + arm, blips with their sweep flash and ping, the CRT roll band. Inside the port.
function Build-HBRadar {
    $ui = $script:UI; $hb = $script:HB
    $layer = $ui.RadarLayer
    $layer.Children.Clear()
    $anims = New-Object System.Collections.Generic.List[object]
    $port = Get-HBPortRect
    $hb.PortRect = $port
    $d = Get-HBDial $port.X $port.Y $port.Width $port.Height
    $hb.Dial = $d
    $cx = $d.Cx; $cy = $d.Cy; $R = $d.R
    $layer.Clip = New-Object Windows.Media.RectangleGeometry (New-Object Windows.Rect $port.X, $port.Y, $port.Width, ($port.Height - 28))

    # drifting block glyphs: three depths, each a strip that scrolls up and wraps (copies above and below)
    $areaH = $port.Height - 28
    $hb.Rnd = New-Object Random 1979
    $hb.PortGlyphs = New-Object System.Collections.Generic.List[object]
    $glyphBrush = Get-HBBrush $HB_C.Text
    $n = [Math]::Max(9, [int][Math]::Round($port.Width * $areaH / 11000))   # same density as the background
    foreach ($depth in @(@(14, 7, 0.14), @(18, 11, 0.20), @(24, 16, 0.26))) {
        $strip = New-Object Windows.Controls.Canvas
        [Windows.Controls.Canvas]::SetLeft($strip, $port.X); [Windows.Controls.Canvas]::SetTop($strip, $port.Y)
        $strip.RenderTransform = New-Object Windows.Media.TranslateTransform 0, 0
        $strip.CacheMode = New-Object Windows.Media.BitmapCache   # moved as a ready picture: far less CPU per frame
        for ($i = 0; $i -lt [Math]::Ceiling($n / 3); $i++) {
            $x = [Math]::Round($hb.Rnd.NextDouble() * ($port.Width - 16)); $y = [Math]::Round($hb.Rnd.NextDouble() * $areaH)
            $ch = $HB_Glyphs[$hb.Rnd.Next($HB_Glyphs.Count)]; $op = $depth[2] + $hb.Rnd.NextDouble() * 0.12
            $copies = foreach ($c in -1, 0, 1) {
                $tb = New-Object Windows.Controls.TextBlock
                $tb.Text = $ch; $tb.FontSize = $depth[0]; $tb.Foreground = $glyphBrush; $tb.Opacity = $op
                [Windows.Controls.Canvas]::SetLeft($tb, $x); [Windows.Controls.Canvas]::SetTop($tb, $y + $c * $areaH)
                [void]$strip.Children.Add($tb)
                $tb
            }
            $hb.PortGlyphs.Add(@($copies))
        }
        [void]$layer.Children.Add($strip)
        Add-HBAnim $anims $strip @([Windows.UIElement]::RenderTransformProperty, [Windows.Media.TranslateTransform]::YProperty) 0 (-$areaH) ($areaH / $depth[1])
    }

    # CRT roll band, inside the port
    $band = New-Object Windows.Shapes.Rectangle
    $band.Width = $port.Width; $band.Height = 160
    $lg = New-Object Windows.Media.LinearGradientBrush; $lg.StartPoint = New-Object Windows.Point 0, 0; $lg.EndPoint = New-Object Windows.Point 0, 1
    $lg.GradientStops.Add((New-Object Windows.Media.GradientStop (Get-HBColor $HB_C.Text 0), 0))
    $lg.GradientStops.Add((New-Object Windows.Media.GradientStop (Get-HBColor $HB_C.Text 0.06), 0.5))
    $lg.GradientStops.Add((New-Object Windows.Media.GradientStop (Get-HBColor $HB_C.Text 0), 1))
    $band.Fill = $lg
    [Windows.Controls.Canvas]::SetLeft($band, $port.X)
    $band.RenderTransform = New-Object Windows.Media.TranslateTransform 0, ($port.Y - 160)
    [void]$layer.Children.Add($band)
    Add-HBAnim $anims $band @([Windows.UIElement]::RenderTransformProperty, [Windows.Media.TranslateTransform]::YProperty) ($port.Y - 170) ($port.Y + $port.Height) 9

    # the sweep: 80 degrees of fading light behind the arm, as flat slices (finer near the arm)
    $sweep = New-Object Windows.Controls.Canvas
    [Windows.Controls.Canvas]::SetLeft($sweep, $cx); [Windows.Controls.Canvas]::SetTop($sweep, $cy)
    $rot = New-Object Windows.Media.RotateTransform 330
    $sweep.RenderTransform = $rot
    $sweep.CacheMode = New-Object Windows.Media.BitmapCache
    $rIn = $R * 1.12; $rOut = $R * 1.6   # ends just outside the dial: a short sweep keeps the redrawn area small
    $slices = @(); for ($s = 0; $s -lt 10; $s++) { $slices += , @(($s * 3.6), ($s * 3.6 + 3.6)) }
    for ($s = 0; $s -lt 6; $s++) { $slices += , @((36 + $s * 44 / 6), (36 + ($s + 1) * 44 / 6)) }
    foreach ($sl in $slices) {
        $mid = ($sl[0] + $sl[1]) / 2 / 80
        $aIn = if ($mid -le 0.45) { 0.30 + (0.05 - 0.30) * ($mid / 0.45) } else { 0.05 * [Math]::Max(0.0, 1 - ($mid - 0.45) / 0.55) }
        $aOut = if ($mid -le 0.45) { 0.16 + (0.04 - 0.16) * ($mid / 0.45) } else { 0.04 * [Math]::Max(0.0, 1 - ($mid - 0.45) / 0.55) }
        $p1 = Get-HBPoint 0 0 (-$sl[0]) $rIn; $p2 = Get-HBPoint 0 0 (-$sl[1] - 0.3) $rIn
        $poly = New-Object Windows.Shapes.Polygon
        $poly.Points = [Windows.Media.PointCollection]::new([Windows.Point[]]@((New-Object Windows.Point 0, 0), $p1, $p2))
        $poly.Fill = Get-HBBrush $HB_C.Text $aIn
        [void]$sweep.Children.Add($poly)
        $q1 = Get-HBPoint 0 0 (-$sl[0]) $rOut; $q2 = Get-HBPoint 0 0 (-$sl[1] - 0.3) $rOut
        $quad = New-Object Windows.Shapes.Polygon
        $quad.Points = [Windows.Media.PointCollection]::new([Windows.Point[]]@($p1, $q1, $q2, $p2))
        $quad.Fill = Get-HBBrush $HB_C.Text $aOut
        [void]$sweep.Children.Add($quad)
    }
    foreach ($arm in @(@(6, $HB_C.Text, 0.25, $rIn), @(2, $HB_C.Hot, 0.92, $rIn), @(1, $HB_C.Text, 0.22, $rOut))) {
        $ln = New-Object Windows.Shapes.Line
        $ln.X1 = 0; $ln.Y1 = $(if ($arm[3] -eq $rOut) { -$rIn } else { 0 }); $ln.X2 = 0; $ln.Y2 = -$arm[3]
        $ln.Stroke = Get-HBBrush $arm[1] $arm[2]; $ln.StrokeThickness = $arm[0]
        [void]$sweep.Children.Add($ln)
    }
    [void]$layer.Children.Add($sweep)
    Add-HBAnim $anims $sweep @([Windows.UIElement]::RenderTransformProperty, [Windows.Media.RotateTransform]::AngleProperty) 0 360 $HB_Turn -Linear
    $hb.SweepParked = $rot

    # blips: one per thing a boost touches
    foreach ($b in @(Get-HBBlips $hb.Plan $hb.Specs $hb.Pending $hb.Results)) {
        $col = if ($b.Alert) { $HB_C.Red } elseif ($b.Skipped) { $HB_C.Dim } else { $HB_C.Text }
        $p = Get-HBPoint $cx $cy $b.Angle (Get-HBRingRadius $b.Ring $R)
        $grp = New-Object Windows.Controls.Canvas
        $grp.CacheMode = New-Object Windows.Media.BitmapCache
        [Windows.Controls.Canvas]::SetLeft($grp, $p.X); [Windows.Controls.Canvas]::SetTop($grp, $p.Y)
        $glow = New-Object Windows.Shapes.Ellipse; $glow.Width = 30; $glow.Height = 30
        $rg = New-Object Windows.Media.RadialGradientBrush
        $rg.GradientStops.Add((New-Object Windows.Media.GradientStop (Get-HBColor $col 0.55), 0))
        $rg.GradientStops.Add((New-Object Windows.Media.GradientStop (Get-HBColor $col 0), 1))
        $glow.Fill = $rg
        [Windows.Controls.Canvas]::SetLeft($glow, -15); [Windows.Controls.Canvas]::SetTop($glow, -15)
        $dot = New-Object Windows.Shapes.Ellipse; $dot.Width = 6.4; $dot.Height = 6.4
        $dot.Fill = Get-HBBrush $(if ($b.Done -and -not $b.Alert) { $HB_C.Hot } else { $col })
        [Windows.Controls.Canvas]::SetLeft($dot, -3.2); [Windows.Controls.Canvas]::SetTop($dot, -3.2)
        [void]$grp.Children.Add($glow); [void]$grp.Children.Add($dot)
        $grp.Opacity = 0.5
        [void]$layer.Children.Add($grp)
        $begin = $b.Angle / 360 * $HB_Turn
        Add-HBFlash $anims $grp $begin
        if ($b.Alert -or $b.Done) {   # a ping ring only where it matters (it costs 3 animations)
            $ping = New-Object Windows.Shapes.Ellipse; $ping.Width = 8; $ping.Height = 8
            $ping.Stroke = Get-HBBrush $(if ($b.Alert) { $HB_C.Red } else { $HB_C.Hot }); $ping.StrokeThickness = 1
            $ping.Opacity = 0
            $ping.RenderTransformOrigin = New-Object Windows.Point 0.5, 0.5
            $ping.RenderTransform = New-Object Windows.Media.ScaleTransform 1, 1
            [Windows.Controls.Canvas]::SetLeft($ping, $p.X - 4); [Windows.Controls.Canvas]::SetTop($ping, $p.Y - 4)
            [void]$layer.Children.Add($ping)
            Add-HBPing $anims $ping $begin
        }
    }
    # centre
    $c = New-Object Windows.Shapes.Ellipse; $c.Width = 5; $c.Height = 5; $c.Fill = Get-HBBrush $HB_C.Hot 0.9
    [Windows.Controls.Canvas]::SetLeft($c, $cx - 2.5); [Windows.Controls.Canvas]::SetTop($c, $cy - 2.5)
    [void]$layer.Children.Add($c)
    $hb.Anims = $anims
}

function Set-HBTarget($Anim, $Target, [object[]]$Props) {
    [Windows.Media.Animation.Storyboard]::SetTarget($Anim, $Target)
    $path = if ($Props.Count -eq 1) { [Windows.PropertyPath]::new('(0)', [object[]]$Props) } else { [Windows.PropertyPath]::new('(0).(1)', [object[]]$Props) }
    [Windows.Media.Animation.Storyboard]::SetTargetProperty($Anim, $path)
}
function Add-HBAnim($List, $Target, [object[]]$Props, [double]$From, [double]$To, [double]$Seconds, [switch]$Linear) {
    $a = New-Object Windows.Media.Animation.DoubleAnimation
    $a.From = $From; $a.To = $To
    $a.Duration = New-Object Windows.Duration ([TimeSpan]::FromSeconds($Seconds))
    $a.RepeatBehavior = [Windows.Media.Animation.RepeatBehavior]::Forever
    Set-HBTarget $a $Target $Props
    $List.Add($a)
}
function New-HBKeys([double]$Begin, [object[]]$Keys) {
    $k = New-Object Windows.Media.Animation.DoubleAnimationUsingKeyFrames
    $k.Duration = New-Object Windows.Duration ([TimeSpan]::FromSeconds($HB_Turn))
    $k.RepeatBehavior = [Windows.Media.Animation.RepeatBehavior]::Forever
    $k.BeginTime = [TimeSpan]::FromSeconds($Begin)
    foreach ($kv in $Keys) {
        $kt = [Windows.Media.Animation.KeyTime]::FromTimeSpan([TimeSpan]::FromSeconds($kv[0]))
        $f = switch ($kv[2]) {
            'D' { New-Object Windows.Media.Animation.DiscreteDoubleKeyFrame $kv[1], $kt }
            'E' { $e = New-Object Windows.Media.Animation.ExponentialEase; $e.EasingMode = 'EaseOut'; $e.Exponent = 3
                  New-Object Windows.Media.Animation.EasingDoubleKeyFrame $kv[1], $kt, $e }
            default { New-Object Windows.Media.Animation.LinearDoubleKeyFrame $kv[1], $kt }
        }
        [void]$k.KeyFrames.Add($f)
    }
    $k
}
# A blip lights up when the sweep passes, then fades back over about 3 s.
function Add-HBFlash($List, $Target, [double]$Begin) {
    $k = New-HBKeys $Begin @(@(0, 1.0, 'D'), @(3.2, 0.42, 'E'), @($HB_Turn, 0.42, 'L'))
    Set-HBTarget $k $Target @([Windows.UIElement]::OpacityProperty)
    $List.Add($k)
}
# ... and sends out one small ring.
function Add-HBPing($List, $Target, [double]$Begin) {
    foreach ($prop in @([Windows.Media.ScaleTransform]::ScaleXProperty, [Windows.Media.ScaleTransform]::ScaleYProperty)) {
        $k = New-HBKeys $Begin @(@(0, 1.0, 'D'), @(0.9, 6.5, 'L'), @(0.95, 1.0, 'D'))
        Set-HBTarget $k $Target @([Windows.UIElement]::RenderTransformProperty, $prop)
        $List.Add($k)
    }
    $k = New-HBKeys $Begin @(@(0, 0.6, 'D'), @(0.9, 0.0, 'L'))
    Set-HBTarget $k $Target @([Windows.UIElement]::OpacityProperty)
    $List.Add($k)
}

# Starts (or restarts) the radar storyboard, continuing where the sweep was.
function Start-HBStory($Plan) {
    $ui = $script:UI; $hb = $script:HB
    $at = $hb.ResumeAt; $hb.ResumeAt = $null
    if ($hb.Story) {
        try { $at = $hb.Story.GetCurrentTime($ui.Root) } catch {}
        $hb.Story.Stop($ui.Root); $hb.Story.Remove($ui.Root); $hb.Story.Children.Clear()
    }
    $sb = New-Object Windows.Media.Animation.Storyboard
    [Windows.Media.Animation.Timeline]::SetDesiredFrameRate($sb, $Plan.Fps)
    $sb.SpeedRatio = $Plan.Speed
    foreach ($a in $hb.Anims) { [void]$sb.Children.Add($a) }
    $sb.Begin($ui.Root, $true)
    if ($null -ne $at) { $sb.Seek($ui.Root, [TimeSpan]$at, [Windows.Media.Animation.TimeSeekOrigin]::BeginTime) }
    $hb.Story = $sb
    $hb.StoryFps = $Plan.Fps
}

function Stop-HBStory {
    $ui = $script:UI; $hb = $script:HB
    if ($hb.Story) { $hb.Story.Stop($ui.Root); $hb.Story.Remove($ui.Root); $hb.Story.Children.Clear(); $hb.Story = $null }
}

# Applies MOTION and the window state: running, paused (minimized) or a still picture.
function Update-HBMotion {
    $ui = $script:UI; $hb = $script:HB
    $plan = Get-HBMotionPlan $hb.Motion ($ui.Window.WindowState -eq 'Minimized') ($hb.Busy -and -not $ui.Window.IsActive)
    $hb.MotionPlan = $plan
    $ui.MotionBtn.Content = "MOTION: $($plan.Label)"
    switch ($plan.State) {
        'STOPPED' {
            Stop-HBStory
            $hb.GlyphTimer.Stop(); $hb.SkyTimer.Stop()
            $hb.Running = $false
        }
        'PAUSED' {
            # minimized: the storyboard is taken away (a paused one still ticks); it goes on where it was
            if ($hb.Story) { try { $hb.ResumeAt = $hb.Story.GetCurrentTime($ui.Root) } catch {}; Stop-HBStory }
            $hb.GlyphTimer.Stop(); $hb.SkyTimer.Stop()
            $hb.Running = $false
        }
        'RUNNING' {
            if (-not $hb.Story -or $hb.StoryFps -ne $plan.Fps -or [Math]::Abs($hb.Story.SpeedRatio - $plan.Speed) -gt 0.01) { Start-HBStory $plan }
            $hb.GlyphTimer.Interval = [TimeSpan]::FromSeconds($plan.SwapSeconds)
            $hb.SkyTimer.Interval = [TimeSpan]::FromSeconds($plan.SkySeconds)
            $hb.Clock.Restart()
            $hb.GlyphTimer.Start(); $hb.SkyTimer.Start()
            $hb.Running = $true
        }
    }
}

# Rebuild the radar and the still pictures after new data or a resize.
function Update-HBScene {
    $ui = $script:UI; $hb = $script:HB
    if ($ui.Root.ActualWidth -le 0) { return }
    Build-HBRadar
    Update-HBOverlay
    Update-HBNebula $hb.SimT
    if ($hb.Story) { Start-HBStory $hb.MotionPlan } else { Update-HBMotion }
}

function Show-HBPage([string]$Key) {
    $ui = $script:UI
    foreach ($k in $HB_Pages.Keys) { $ui[$HB_Pages[$k][0]].Visibility = if ($k -eq $Key) { 'Visible' } else { 'Collapsed' } }
    $ui.PagePanel.Header = $HB_Pages[$Key][1]
    $script:HB.Page = $Key
    $ui.PagePanel.BorderBrush = if ($Key -eq 'RESTORE' -and $script:HB.Pending) { Get-HBBrush $HB_C.Red } else { Get-HBBrush $HB_C.Frame }
}

function Save-HBShot([string]$Path) {
    $ui = $script:UI
    $w = [int]$ui.Root.ActualWidth; $h = [int]$ui.Root.ActualHeight
    $bmp = New-Object Windows.Media.Imaging.RenderTargetBitmap $w, $h, 96, 96, ([Windows.Media.PixelFormats]::Pbgra32)
    $bmp.Render($ui.Root)
    $enc = New-Object Windows.Media.Imaging.PngBitmapEncoder
    $enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($bmp))
    $dir = Split-Path -Parent $Path
    if ($dir -and -not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $fs = [IO.File]::Create($Path)
    try { $enc.Save($fs) } finally { $fs.Dispose() }
}

# Reads what the worker reported and shows it.
function Receive-HBWorker {
    $hb = $script:HB; $job = $hb.Job
    if (-not $job) { return }
    $sync = $job.Sync
    $steps = @($sync.Steps.ToArray())
    $changed = ($steps.Count -ne @($hb.Results).Count) -or ($sync.Phase -ne $hb.Phase)
    $hb.Results = $steps; $hb.Phase = $sync.Phase
    if ($sync.Done) {
        try { [void]$job.PS.EndInvoke($job.Handle) } catch { if (-not $sync.Error) { $sync.Error = "$_" } }
        if ($sync.Error) { $hb.Error = [string]$sync.Error }
        $job.PS.Dispose()
        $hb.Job = $null; $hb.Busy = $false
        $hb.PollTimer.Stop()
        $hb.Pending = Get-HBPendingState
        Add-HBLog $(if ($hb.Error) { 'GB> STOPPED WITH AN ERROR. SEE SESSION.' } else { 'GB> DONE. YOUR PC IS PUT BACK.' }) $(if ($hb.Error) { 'Red' } else { 'Text' })
        $changed = $true
        if ($hb.CloseWhenDone) { $script:UI.Window.Close(); return }
    }
    if ($changed) { Update-HBView; Update-HBScene; Update-HBMotion }
}

# After the worker started: show its progress.
function Show-HBWorkerStarted([string]$Kind) {
    $hb = $script:HB
    if (-not $hb.Job) { return }
    $hb.Error = $null; $hb.Results = @()
    Add-HBLog $(if ($Kind -eq 'restore') { 'GB> PUTTING THE LAST SESSION BACK...' } else { 'GB> BOOST STARTED.' })
    $hb.PollTimer.Start()
    Show-HBPage 'CHANGES'; $script:UI.TabChanges.IsChecked = $true
    Update-HBView
}

function Show-HBWindow {
    $script:UI = New-HBUi
    $ui = $script:UI
    $win = $ui.Window
    $reduce = -not [Windows.SystemParameters]::ClientAreaAnimation
    $admin = Test-HBAdmin
    $script:HB = @{
        Preview = [bool]$Preview; Scenario = $Scenario; Admin = $admin; ForcedTier = $Tier; Busy = $false
        Specs = $null; Games = @(); Pending = $null; Results = @(); Phase = 'READY'; Error = $null; Log = @(); Game = $null
        Motion = (New-HBMotion $(if ($Motion) { $Motion } else { 'LIVE' }) $reduce ([bool]$Motion)); MotionPlan = $null
        Story = $null; StoryFps = 0; Overlay = $null; ResumeAt = $null; Anims = @(); PortGlyphs = $null; Rnd = (New-Object Random 7); SimT = 0.0; Running = $false
        Clock = [Diagnostics.Stopwatch]::StartNew(); Job = $null; CloseWhenDone = $false; Page = 'GAMES'
    }
    $hb = $script:HB
    $hb.GlyphTimer = New-Object Windows.Threading.DispatcherTimer ([Windows.Threading.DispatcherPriority]::Background)
    $hb.SkyTimer = New-Object Windows.Threading.DispatcherTimer ([Windows.Threading.DispatcherPriority]::Background)
    $hb.PollTimer = New-Object Windows.Threading.DispatcherTimer; $hb.PollTimer.Interval = [TimeSpan]::FromMilliseconds(400)
    $hb.SizeTimer = New-Object Windows.Threading.DispatcherTimer; $hb.SizeTimer.Interval = [TimeSpan]::FromMilliseconds(250)

    $hb.GlyphTimer.Add_Tick({ Switch-HBGlyphs })
    $hb.SkyTimer.Add_Tick({
        $hb = $script:HB
        $hb.SimT += [Math]::Min(10, $hb.Clock.Elapsed.TotalSeconds) * $hb.MotionPlan.Speed; $hb.Clock.Restart()
        Update-HBNebula $hb.SimT
    })
    $hb.PollTimer.Add_Tick({ Receive-HBWorker })
    $hb.SizeTimer.Add_Tick({ $script:HB.SizeTimer.Stop(); Update-HBScene })

    if (-not $Shot) {
        $wa = [Windows.SystemParameters]::WorkArea
        $win.Height = [Math]::Max(760, [Math]::Min(900, $wa.Height - 8))
        $win.Width = [Math]::Max(1120, [Math]::Min(1280, $wa.Width - 8))
    } else { $win.ShowActivated = $false }

    $ui.GameList.Add_SelectionChanged({ $it = $script:UI.GameList.SelectedItem; $script:HB.Game = if ($it) { $it.Game } else { $null }; Update-HBView })
    $ui.TabGames.Add_Checked({ Show-HBPage 'GAMES'; Update-HBView })
    $ui.TabChanges.Add_Checked({ Show-HBPage 'CHANGES'; Update-HBView })
    $ui.TabDebloat.Add_Checked({ Show-HBPage 'DEBLOAT'; Update-HBView })
    $ui.TabRestore.Add_Checked({ Show-HBPage 'RESTORE'; Update-HBView })
    $ui.MotionBtn.Add_Click({ [void](Step-HBMotion $script:HB.Motion); Update-HBMotion })
    $ui.TierBtn.Add_Click({
        $order = @('', 'low', 'mid', 'high'); $hb = $script:HB
        $hb.ForcedTier = $order[([array]::IndexOf($order, [string]$hb.ForcedTier) + 1) % $order.Count]
        Set-HBTier
        Add-HBLog ('GB> ' + (Format-HBDots 'TIER' $(if ($hb.ForcedTier) { "$($hb.Tier) (FORCED)" } else { "$($hb.Tier) (AUTO)" }) 46))
        Update-HBView; Update-HBScene
    })
    $ui.RescanBtn.Add_Click({ Invoke-HBScan; Update-HBGameList; Update-HBView; Update-HBScene })
    $ui.BoostBtn.Add_Click({
        $r = Invoke-HBAction 'boost'
        switch ($r) {
            'PREVIEW'  { Add-HBLog 'GB> PREVIEW: NOTHING WAS APPLIED.' 'Dim' }
            'STARTED'  { Show-HBWorkerStarted 'boost' }
            'ELEVATED' { Add-HBLog 'GB> THE ADMIN WINDOW TAKES OVER. THIS ONE CLOSES.'; $script:UI.Window.Close() }
            'DECLINED' { Add-HBLog 'GB> ADMIN RIGHTS WERE NOT GIVEN. NOTHING WAS CHANGED.' 'Red' }
        }
        Update-HBView
    })
    $ui.RestoreBtn.Add_Click({
        $r = Invoke-HBAction 'restore'
        switch ($r) {
            'PREVIEW'  { Add-HBLog 'GB> PREVIEW: NOTHING WAS APPLIED.' 'Dim' }
            'STARTED'  { Show-HBWorkerStarted 'restore' }
            'ELEVATED' { Add-HBLog 'GB> THE ADMIN WINDOW TAKES OVER. THIS ONE CLOSES.'; $script:UI.Window.Close() }
            'DECLINED' { Add-HBLog 'GB> ADMIN RIGHTS WERE NOT GIVEN. NOTHING WAS CHANGED.' 'Red' }
        }
        Update-HBView
    })
    $ui.EndBtn.Add_Click({
        $hb = $script:HB
        if ($hb.Job) { $hb.Job.Sync.Cancel = $true; $hb.Phase = $hb.Job.Sync.Phase = 'ENDING THE BOOST, PUTTING YOUR PC BACK'; Update-HBView }
    })
    $win.Add_Closing({
        param($s, $e)
        $hb = $script:HB
        if ($hb.Job -and -not $hb.Job.Sync.Done) {
            $e.Cancel = $true
            $hb.Job.Sync.Cancel = $true; $hb.CloseWhenDone = $true
            $hb.Phase = $hb.Job.Sync.Phase = 'PUTTING YOUR PC BACK, THEN THIS WINDOW CLOSES'
            Update-HBView
        }
    })
    $win.Add_Closed({ $hb = $script:HB; foreach ($t in $hb.GlyphTimer, $hb.SkyTimer, $hb.PollTimer, $hb.SizeTimer) { $t.Stop() }; Stop-HBStory })
    $win.Add_StateChanged({ if ($script:HB.MotionPlan) { Update-HBMotion } })
    $win.Add_Activated({ if ($script:HB.MotionPlan) { Update-HBMotion } })
    $win.Add_Deactivated({ if ($script:HB.MotionPlan) { Update-HBMotion } })
    $win.Add_SizeChanged({ if ($script:HB.MotionPlan) { Update-HBView; $script:HB.SizeTimer.Stop(); $script:HB.SizeTimer.Start() } })
    $win.Add_ContentRendered({
        $hb = $script:HB; $ui = $script:UI
        if ($hb.Started) { return }
        $hb.Started = $true
        Invoke-HBScan
        Update-HBGameList
        $page = if ($Tab) { $Tab } elseif ($hb.Preview -and $Scenario -eq 'leftover') { 'RESTORE' } elseif ($hb.Preview -and $Scenario -in 'session', 'done') { 'CHANGES' } else { 'GAMES' }
        switch ($page) { 'CHANGES' { $ui.TabChanges.IsChecked = $true } 'DEBLOAT' { $ui.TabDebloat.IsChecked = $true } 'RESTORE' { $ui.TabRestore.IsChecked = $true } default { Show-HBPage 'GAMES' } }
        if ($hb.Preview -and $Scenario -eq 'session') { $hb.Busy = $true }
        Update-HBView
        $ui.Window.UpdateLayout()
        $hb.MotionPlan = Get-HBMotionPlan $hb.Motion $false
        Update-HBScene
        if (-not $hb.Preview -and $hb.Admin -and ($Session -or $RestoreOnly)) {
            if ($Session -and $GameDir) {
                $pick = @($ui.GameList.ItemsSource | Where-Object { $_.Game -and $_.Game.InstallDir -eq $GameDir }) | Select-Object -First 1
                if ($pick) { $ui.GameList.SelectedItem = $pick }
            } elseif ($Session) { $ui.GameList.SelectedIndex = $ui.GameList.Items.Count - 1 }
            $k = if ($RestoreOnly) { 'restore' } else { 'boost' }
            Start-HBWorker $k $(if ($RestoreOnly) { '' } else { $GameDir })
            Show-HBWorkerStarted $k
        }
        if ($Shot) {
            $t = New-Object Windows.Threading.DispatcherTimer; $t.Interval = [TimeSpan]::FromSeconds(3.2)
            $t.Add_Tick({ $this.Stop(); Save-HBShot $Shot; $script:UI.Window.Close() })
            $t.Start()
        }
        if ($Minimize) {
            $t2 = New-Object Windows.Threading.DispatcherTimer; $t2.Interval = [TimeSpan]::FromSeconds(3)
            $t2.Add_Tick({ $this.Stop(); $script:UI.Window.WindowState = 'Minimized' })
            $t2.Start()
        }
    })
    [void]$win.ShowDialog()
}

# ------------------------------------------------------------------ start
if ($NoWindow) { return }

if ($Worker) {
    # Runs inside the admin window, on its own thread. The booster's step lines go to the window.
    function Write-GBStep([string]$Label, [string]$Result) { [void]$Sync.Steps.Add(@{ Label = $Label; Result = $Result; Tone = '' }) }
    # Every wait in the booster ends early when you press END BOOST (or close the window). The boost
    # then goes straight to the same "put everything back" block that runs when the game closes.
    function Start-Sleep {
        param([int]$Seconds = 0, [int]$Milliseconds = 0)
        $until = [DateTime]::UtcNow.AddSeconds($Seconds).AddMilliseconds($Milliseconds)
        while ([DateTime]::UtcNow -lt $until) {
            if ($Sync.Cancel) { throw $HB_StopMessage }
            [Threading.Thread]::Sleep(200)
        }
        if ($Sync.Cancel) { throw $HB_StopMessage }
    }
    try { Invoke-HBWorker $Sync $Kind $GameDir $Tier }
    catch { if ("$_" -ne $HB_StopMessage) { $Sync.Error = "$_" } else { Add-HBNote $Sync 'Boost' 'ended by you' } }
    finally { $Sync.Done = $true }
    return
}

if ($Preview -and ($Session -or $RestoreOnly)) { $Session = $false; $RestoreOnly = $false }
if (($Shot -or $Minimize) -and -not $Preview) { Write-Host '-Shot and -Minimize work only with -Preview.'; exit 1 }
if ([Threading.Thread]::CurrentThread.GetApartmentState() -ne 'STA') { Write-Host 'Please start this with GameBooster-HIGH.bat (it needs a normal PowerShell window).'; exit 1 }
if (($Session -or $RestoreOnly) -and -not (Test-HBAdmin)) { Write-Host 'This part needs admin rights. Start GameBooster-HIGH.bat and press BOOST.'; exit 1 }
Show-HBWindow
