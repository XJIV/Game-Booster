# =====================================================================================
#  GAME BOOSTER HIGH  -  the same booster, in a window with a living picture (a turbine).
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
    [ValidateSet('', 'GAMES', 'CHANGES', 'DEBLOAT', 'STEPS', 'RESTORE')][string]$Tab = '',
    [ValidateSet('', 'LIVE', 'CALM', 'OFF')][string]$Motion = '',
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
$HB_High = Join-Path $PSScriptRoot 'high'
$HB_Version = '2.0.0'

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

# ------------------------------------------------------------------ rows (pure: state in, rows out)
$HB_StopMessage = 'HB_STOP: the user ended the boost'
function New-HBRow([string]$Key, [string]$Value, [string]$Tone = 'Text') {
    [pscustomobject]@{ Key = $Key; Value = $Value.ToUpperInvariant(); Tone = $Tone; Alert = ($Tone -eq 'Red') }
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
        (& $row 'When the game closes' 'all put back' $null 'Dim')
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
# State: RUNNING, PAUSED (frozen where it is) or STOPPED (still picture).
# PAUSED when minimized, and during a boost when the window is not in front (you are playing).
function Get-HBMotionPlan($M, [bool]$Minimized, [bool]$Background = $false) {
    $calm = $M.Mode -eq 'CALM'
    $state = if (Test-HBMotionStill $M) { 'STOPPED' } elseif ($Minimized -or $Background) { 'PAUSED' } else { 'RUNNING' }
    [pscustomobject]@{
        State = $state; Label = (Get-HBMotionLabel $M)
        Fps = $(if ($calm) { 12 } else { 24 }); Speed = $(if ($calm) { 0.5 } else { 1.0 })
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

function Invoke-HBScan {
    # Reads this PC (read-only), or loads the made-up preview PC.
    $hb = $script:HB
    if ($hb.Preview) {
        $d = Get-HBPreviewData $hb.Scenario
        $hb.Specs = $d.Specs; $hb.Games = $d.Games; $hb.Pending = $d.Pending
        if (-not $hb.Busy) { $hb.Results = $d.Results; $hb.Phase = $d.Phase }
    } else {
        $ps = [PowerShell]::Create()
        [void]$ps.AddScript({ param($File) . $File -NoWindow; @{ Specs = (Get-GBSpecs); Games = @(Get-GBGames); Pending = (Get-HBPendingState) } }).AddArgument($HB_Self)
        $hb.Scan = @{ PS = $ps; Handle = $ps.BeginInvoke() }
        return
    }
    Complete-HBScan
}
function Receive-HBScan {
    # Called by the timer until the look at the PC is ready.
    $hb = $script:HB
    if (-not $hb.Scan -or -not $hb.Scan.Handle.IsCompleted) { return }
    $scan = $hb.Scan; $hb.Scan = $null; $d = $null; $why = ''
    try { $d = @($scan.PS.EndInvoke($scan.Handle)) | Where-Object { $_ -is [hashtable] } | Select-Object -Last 1 } catch { $why = "$_" }
    $scan.PS.Dispose()
    if ($d) { $hb.Specs = $d.Specs; $hb.Games = @($d.Games); $hb.Pending = $d.Pending }
    else {
        # It could not be read: the booster still works, you start the game yourself.
        $hb.Specs = [pscustomobject]@{ CpuName = $null; Cores = $null; RamGB = $null; GpuName = $null; VramGB = $null; IsLaptop = $false; OnBattery = $false }
        $hb.Games = @(); $hb.Pending = Get-HBPendingState; $hb.ScanError = $why
    }
    Complete-HBScan
}
function Complete-HBScan {
    $hb = $script:HB
    Set-HBTier
    $same = @($hb.Games | Where-Object { $hb.Game -and $_.InstallDir -eq $hb.Game.InstallDir }) | Select-Object -First 1
    if ($same) { $hb.Game = $same } elseif (-not $hb.Self) { $hb.Game = @($hb.Games) | Select-Object -First 1 }
    if ($hb.AfterScan) { $next = $hb.AfterScan; $hb.AfterScan = $null; & $next } else { Update-HBView }
}
function Set-HBTier {
    $hb = $script:HB
    $forced = Get-GBForcedTier $(if ($hb.ForcedTier) { "-tier $($hb.ForcedTier)" } else { '' })
    $hb.Tier = if ($forced) { $forced } else { Get-GBTier $hb.Specs }
    $hb.Plan = Get-GBProfile $hb.Tier
}

# ------------------------------------------------------------------ actions
# The only way the window changes anything. In -Preview it returns at once and runs nothing.
function Get-HBArg([string]$Text) {
    if ($Text -match '"') { throw 'A path with a quote character cannot be passed on.' }
    '"' + $Text.TrimEnd('\') + '"'
}
function Get-HBElevatedArgs([string]$Script, [string]$Kind, [string]$GameDir, [string]$ForcedTier, [string]$MotionMode = '') {
    $a = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Get-HBArg $Script))
    if ($Kind -eq 'restore') { $a += '-RestoreOnly' }
    else {
        $a += '-Session'
        if ($GameDir) { $a += @('-GameDir', (Get-HBArg $GameDir)) }
    }
    if ($ForcedTier) { $a += @('-Tier', $ForcedTier.ToLowerInvariant()) }
    if ($MotionMode) { $a += @('-Motion', $MotionMode) }
    $a -join ' '
}

function Invoke-HBAction([ValidateSet('boost', 'restore')][string]$Kind) {
    if ($script:HB.Preview) { return 'PREVIEW' }
    if ($script:HB.Busy) { return 'BUSY' }
    $dir = if ($Kind -eq 'boost' -and $script:HB.Game) { [string]$script:HB.Game.InstallDir } else { '' }
    if (Test-HBAdmin) { Start-HBWorker $Kind $dir; return 'STARTED' }
    # Not admin: start this window again with admin rights. Windows shows its normal prompt.
    $argText = Get-HBElevatedArgs $HB_Self $Kind $dir $script:HB.ForcedTier $(if ($script:HB.Motion.Picked) { $script:HB.Motion.Mode } else { '' })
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

# ------------------------------------------------------------------ what the window says (pure: state in, words out)
$HB_Why = @{
    'Power plan' = 'Full power while you play. On battery it is left alone.'
    'Game Mode' = 'Windows gives your game more room.'
    'Game DVR + background recording' = 'Windows stops recording your game in the background.'
    'Microsoft background apps' = 'OneDrive, Teams, Widgets, Phone Link and more. They stay closed until you open them. The tab APPS + SERVICES shows each one.'
    'Background services' = 'Only services that are running are paused, and they are started again after the game.'
    'Game priority' = 'Your game goes first in line for the processor. If an anti-cheat says no, this step is skipped.'
    'Spotify priority' = 'Music keeps playing, but your game goes first.'
    'Browser priority' = 'Only lowered on lighter PCs (tier LOW).'
    'Discord' = 'Voice chat stays smooth.'
    'Game settings and files' = 'The booster never opens them.'
    'When the game closes' = 'Settings and services go back by themselves. Closed apps stay closed until you open them.'
    'Edge' = 'Edge is closed at once. Save anything open in it first.'
    'Windows Update (wuauserv)' = 'Left running while an update is installing, so the update cannot break.'
}

function Get-HBView($Hb) {
    # Goal A = how fast the turbine turns.
    $game = if ($Hb.Game) { [string]$Hb.Game.Name } else { '' }
    $v = @{ Bad = $false; Speed = 0.16; Stuck = $false }
    $phase = [string]$Hb.Phase
    if ($Hb.Error) {
        $v.Bad = $true; $v.Speed = 0.03; $v.Stuck = $true; $v.Big = 'SOMETHING WENT WRONG'; $v.Small = [string]$Hb.Error
        $v.Head = 'What to do now'; $v.Text = 'Your PC was put back as far as possible. The tab STEPS shows what happened. If RESTORE NOW is on, press it.'
    } elseif ($Hb.Busy) {
        if ($phase -like 'GAME RUNNING*') {
            $v.Speed = 1; $v.Big = 'FULL POWER'; $v.Small = $(if ($game) { "$game is running. Go win something." } else { 'Your game is running. Go win something.' })
            $v.Head = 'Keep this window open'; $v.Text = 'When the game closes, your settings go back by themselves. The picture stops while the game is in front.'
        } elseif ($phase -like 'CHECKING*' -or $phase -like 'READING*' -or $phase -like 'STARTING' -or -not $phase) {
            $v.Speed = 0.3; $v.Big = 'ONE MOMENT'; $v.Small = 'Checking your PC first.'
            $v.Head = 'Keep this window open'; $v.Text = 'If an earlier boost did not end, it is put back first.'
        } elseif ($phase -like 'PUTTING*' -or $phase -like 'ENDING*' -or $phase -like 'RESTORED*') {
            $v.Speed = 0.3; $v.Big = 'PUTTING IT BACK'; $v.Small = 'Settings and services go back to how they were.'
            $v.Head = 'One moment'; $v.Text = 'Do not close the window yet.'
        } else {
            $v.Speed = 0.6; $v.Big = 'SPINNING UP'; $v.Small = $phase.Substring(0, 1) + $phase.Substring(1).ToLowerInvariant() + '.'
            $v.Head = 'Keep this window open'; $v.Text = $(if ($phase -like 'START YOUR GAME*') { 'Start your game any way you like. The booster waits up to 10 minutes and finds it by itself.' } else { 'Your game comes next. END BOOST puts everything back at once.' })
        }
    } elseif ($Hb.Pending) {
        $v.Bad = $true; $v.Speed = 0.03; $v.Stuck = $true; $v.Big = 'LAST BOOST DID NOT END'; $v.Small = 'The window was closed or the PC turned off. Some settings are still changed.'
        $v.Head = 'What to do now'; $v.Text = 'Press RESTORE NOW. It puts back only what the booster changed itself. The tab RESTORE shows each one.'
    } elseif ($phase -like 'RESTORED*') {
        $v.Speed = 0.12; $v.Big = 'ALL PUT BACK'; $v.Small = $(if (@($Hb.Results | Where-Object { $_.Label -eq 'Game closed' }).Count) { 'Settings and services are back. Did you win?' } else { 'Settings and services are back.' })
        $v.Head = 'Done'; $v.Text = 'Closed apps stay closed until you open them. All the rest is as it was.'
    } elseif ($phase -like 'STOPPED*') {
        $v.Big = 'NOTHING CHANGED'; $v.Small = 'The game was not found again.'; $v.Head = 'What to do now'; $v.Text = 'Press RESCAN, pick your game and try again.'
    } else {
        $v.Big = 'READY'; $v.Small = "Your PC: $($Hb.Tier). " + $(if ($game) { "$game is picked. Press BOOST." } else { 'Press BOOST, then start your game yourself.' })
        $v.Head = 'What will it do?'; $v.Text = 'Pick a game, then press BOOST. Windows asks for admin rights then, not before. The tabs show everything it touches. Your game settings are never touched.'
        if ($Hb.Specs -and $Hb.Specs.OnBattery) { $v.Text += "`n`nYou are on battery. Plug in for full power." }
    }
    $v
}

function Get-HBBoxes($Hb, [string]$Page) {
    $box = { param($r, $text) New-LookBox $r.Key $r.Value $(if ($text) { $text } elseif ($HB_Why.ContainsKey($r.Key)) { $HB_Why[$r.Key] } else { '' }) $r.Alert ($r.Tone -eq 'Dim') }
    switch ($Page) {
        'GAMES' {
            foreach ($g in @($Hb.Games)) { New-LookBox ([string]$g.Name) ([string]$g.Source).ToUpperInvariant() 'Found on this PC by itself. Your in-game settings are never touched.' $false $true $g }
            New-LookBox 'I start the game myself' 'ANY' 'Start it any way you like. The booster waits up to 10 minutes and finds it.' $false $true $null
        }
        'CHANGES' {
            foreach ($r in @(Get-HBChangeRows $Hb.Plan $Hb.Specs $Hb.Results)) { & $box $r }
            foreach ($r in @(Get-HBSystemRows $Hb.Specs $Hb.Tier ([bool]$Hb.ForcedTier))) { & $box $r 'What the booster read from your PC. It picks the tier from this.' }
        }
        'DEBLOAT' {
            $d = Get-HBDebloatRows $Hb.Plan
            foreach ($r in $d.Apps) { & $box $r $(if ($HB_Why.ContainsKey($r.Key)) { '' } else { 'Closed for the game, not uninstalled. Open it again when you need it.' }) }
            foreach ($r in $d.Services) { & $box $r $(if ($HB_Why.ContainsKey($r.Key)) { '' } else { 'A Windows service. Paused only if it is running, and started again after the game.' }) }
        }
        'STEPS' {
            $rows = @(Get-HBStepRows $Hb.Results)
            if ($Hb.Error) { $rows += New-HBRow 'Error' $Hb.Error 'Red' }
            if (-not $rows.Count) { $rows = @(New-HBRow 'Nothing changed yet' 'press BOOST' 'Dim') }
            foreach ($r in $rows) { & $box $r "$($r.Key): $($r.Value.ToLowerInvariant())" }
        }
        'RESTORE' { foreach ($r in @(Get-HBRestoreRows $Hb.Pending)) { & $box $r 'After every boost this is put back by itself. RESTORE NOW does it after a boost that did not finish.' } }
    }
}

# ------------------------------------------------------------------ window
$HB_Body = @'
<Grid>
  <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="184"/></Grid.RowDefinitions>
  <DockPanel>
    <StackPanel DockPanel.Dock="Right" Orientation="Horizontal" Margin="0,0,6,0">
      <RadioButton x:Name="TabGames" Style="{StaticResource Tab}" GroupName="tabs" Content="GAMES" IsChecked="True"/>
      <RadioButton x:Name="TabChanges" Style="{StaticResource Tab}" GroupName="tabs" Content="CHANGES"/>
      <RadioButton x:Name="TabDebloat" Style="{StaticResource Tab}" GroupName="tabs" Content="APPS + SERVICES"/>
      <RadioButton x:Name="TabSteps" Style="{StaticResource Tab}" GroupName="tabs" Content="STEPS"/>
      <RadioButton x:Name="TabRestore" Style="{StaticResource Tab}" GroupName="tabs" Content="RESTORE"/>
    </StackPanel>
    <StackPanel Orientation="Horizontal">
      <Button x:Name="BoostBtn" Style="{StaticResource Main}" Content="BOOST"/>
      <Button x:Name="EndBtn" Content="END BOOST" Visibility="Collapsed"/>
      <Button x:Name="RestoreBtn" Content="RESTORE NOW"/>
      <Button x:Name="TierBtn" Content="TIER: AUTO"/>
      <Button x:Name="RescanBtn" Content="RESCAN"/>
    </StackPanel>
  </DockPanel>
  <Grid Grid.Row="1">
    <Grid.ColumnDefinitions><ColumnDefinition Width="5*"/><ColumnDefinition Width="2*"/></Grid.ColumnDefinitions>
    <ListBox x:Name="Boxes" Style="{StaticResource Boxes}"/>
    <Grid Grid.Column="1">{TELL}</Grid>
  </Grid>
</Grid>
'@
$HB_Tabs = [ordered]@{ GAMES = 'TabGames'; CHANGES = 'TabChanges'; DEBLOAT = 'TabDebloat'; STEPS = 'TabSteps'; RESTORE = 'TabRestore' }

function New-HBUi {
    $ui = New-LookWindow -Folder $HB_High -Title "Game Booster HIGH $HB_Version" -Name 'GAME BOOSTER' -Body $HB_Body
    $ui.HeadLine.Text = 'Free up the PC while you play. Everything is put back after.'
    $ui.ModeChip.Visibility = 'Visible'
    $ui
}

# Fills the window from $script:HB (the model). Called after each change.
function Update-HBView {
    $ui = $script:UI; $hb = $script:HB
    $v = Get-HBView $hb
    if ($hb.View -and $hb.View.Big -ne $v.Big) { $hb.Hold = $false }           # news wins over an open explanation
    $hb.View = $v
    $ui.ModeText.Text = if ($hb.Preview) { 'PREVIEW: NOTHING APPLIES' } elseif ($hb.Admin) { 'ADMIN' } else { 'ADMIN: ASKED ON BOOST' }
    Set-LookSay $ui $v.Big $v.Small $v.Bad
    Set-LookGoal @{ Bad = $(if ($v.Bad) { 1 } else { 0 }); A = $v.Speed }

    $pending = [bool]$hb.Pending
    $ui.BoostBtn.IsEnabled = -not $hb.Preview -and -not $hb.Busy -and -not $hb.Scan
    $ui.BoostBtn.Visibility = if ($hb.Busy) { 'Collapsed' } else { 'Visible' }
    $ui.BoostBtn.Content = if ($hb.Preview) { 'BOOST (PREVIEW)' } else { 'BOOST' }
    $ui.EndBtn.Visibility = if ($hb.Busy) { 'Visible' } else { 'Collapsed' }
    $ui.EndBtn.IsEnabled = -not $hb.Preview
    $ui.RestoreBtn.IsEnabled = $pending -and -not $hb.Preview -and -not $hb.Busy
    $ui.TierBtn.Content = if ($hb.ForcedTier) { "TIER: $($hb.ForcedTier.ToUpperInvariant())" } else { 'TIER: AUTO' }
    $ui.TierBtn.IsEnabled = -not $hb.Busy
    $ui.RescanBtn.IsEnabled = -not $hb.Busy -and -not $hb.Scan
    if ($pending) { $ui.TabRestore.Foreground = Get-LookBrush $LookColors.Red } else { $ui.TabRestore.ClearValue([Windows.Controls.Control]::ForegroundProperty) }

    $rows = @(Get-HBBoxes $hb $hb.Page)
    $sig = $hb.Page + '|' + (($rows | ForEach-Object { $_.Say }) -join '|')
    if ($sig -ne $hb.RowSig) {
        $hb.RowSig = $sig; $hb.Quiet = $true
        $ui.Boxes.ItemsSource = $rows
        if ($hb.Page -eq 'GAMES') {
            $pick = $rows.Count - 1
            for ($i = 0; $i -lt $rows.Count; $i++) { if ($hb.Game -and $rows[$i].Tag -and $rows[$i].Tag.InstallDir -eq $hb.Game.InstallDir) { $pick = $i } }
            $ui.Boxes.SelectedIndex = $pick
        } elseif ($hb.Page -eq 'STEPS') { $ui.Boxes.ScrollIntoView($rows[-1]) }
        $hb.Quiet = $false; $hb.Hold = $false
    }
    if (-not $hb.Hold) { Set-LookTell $ui $v.Head $v.Text }
}

function Show-HBPage([string]$Key) {
    $script:HB.Page = $Key
    if (-not $script:UI[$HB_Tabs[$Key]].IsChecked) { $script:UI[$HB_Tabs[$Key]].IsChecked = $true }
    Update-HBView
}

# Applies MOTION and the window state: running, paused (minimized, or behind your game) or a still picture.
function Update-HBMotion {
    $ui = $script:UI; $hb = $script:HB
    $p = Get-HBMotionPlan $hb.Motion ($ui.Window.WindowState -eq 'Minimized') ($hb.Busy -and -not $ui.Window.IsActive)
    $ui.MotionBtn.Content = "MOTION: $($p.Label)"
    if ($p.State -ne $hb.MotionState -or $p.Fps -ne $hb.MotionFps) {
        $hb.MotionState = $p.State; $hb.MotionFps = $p.Fps
        Set-LookMotion ($p.State -eq 'RUNNING') $p.Speed $p.Fps
    }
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
        $changed = $true
        if ($hb.CloseWhenDone) { $script:UI.Window.Close(); return }
    }
    if ($changed) { Update-HBView; Update-HBMotion }
}

# After the worker started: show its progress.
function Show-HBWorkerStarted {
    $hb = $script:HB
    if (-not $hb.Job) { return }
    $hb.Error = $null; $hb.Results = @(); $hb.Phase = $hb.Job.Sync.Phase
    $hb.PollTimer.Start()
    Show-HBPage 'STEPS'
}

function Invoke-HBButton([string]$Kind) {
    switch (Invoke-HBAction $Kind) {
        'STARTED'  { Show-HBWorkerStarted }
        'ELEVATED' { $script:UI.Window.Close() }                          # the admin window takes over
        'DECLINED' { $script:HB.Hold = $true; Set-LookTell $script:UI 'Nothing was changed' 'Windows did not get your permission (admin rights).' }
    }
}

function New-HBModel {
    @{
        Preview = [bool]$Preview; Scenario = $Scenario; Admin = (Test-HBAdmin); ForcedTier = $Tier; Busy = $false
        Specs = $null; Games = @(); Pending = $null; Results = @(); Phase = 'READY'; Error = $null; Game = $null; View = $null
        Motion = (New-HBMotion $(if ($Motion) { $Motion } else { 'LIVE' }) (-not [Windows.SystemParameters]::ClientAreaAnimation) ([bool]$Motion))
        MotionState = ''; MotionFps = 0; Job = $null; CloseWhenDone = $false; Page = 'GAMES'; Self = $false; Scan = $null; ScanError = ''; AfterScan = $null; RowSig = ''; Quiet = $false; Hold = $false
    }
}

function Show-HBWindow {
    $script:UI = New-HBUi
    $script:HB = New-HBModel
    $ui = $script:UI; $hb = $script:HB; $win = $ui.Window
    Set-LookSay $ui 'LOOKING...' 'Reading your PC and your games.'
    $hb.PollTimer = New-Object Windows.Threading.DispatcherTimer; $hb.PollTimer.Interval = [TimeSpan]::FromMilliseconds(400)
    $hb.PollTimer.Add_Tick({ Receive-HBWorker })
    $hb.ScanTimer = New-Object Windows.Threading.DispatcherTimer; $hb.ScanTimer.Interval = [TimeSpan]::FromMilliseconds(120)
    $hb.ScanTimer.Add_Tick({ Receive-HBScan; if (-not $script:HB.Scan) { $script:HB.ScanTimer.Stop() } })

    foreach ($k in $HB_Tabs.Keys) {
        $ui[$HB_Tabs[$k]].Tag = $k
        $ui[$HB_Tabs[$k]].Add_Checked({ param($s, $e) $hb = $script:HB; $hb.Hold = $false; $hb.Page = [string]$s.Tag; if ($hb.Specs) { Update-HBView } })
    }
    $ui.Boxes.Add_SelectionChanged({
        $hb = $script:HB; $it = $script:UI.Boxes.SelectedItem
        if ($hb.Quiet) { return }
        if (-not $it) { $hb.Hold = $false; Update-HBView; return }
        if ($hb.Page -eq 'GAMES') { if (-not $hb.Busy) { $hb.Game = $it.Tag; $hb.Self = -not $it.Tag }; $hb.Hold = $false; Update-HBView }
        elseif ($it.Text) { $hb.Hold = $true; Set-LookTell $script:UI $it.Key $it.Text }
    })
    $ui.MotionBtn.Add_Click({ [void](Step-HBMotion $script:HB.Motion); Update-HBMotion })
    $ui.TierBtn.Add_Click({
        $order = @('', 'low', 'mid', 'high'); $hb = $script:HB
        $hb.ForcedTier = $order[([array]::IndexOf($order, [string]$hb.ForcedTier) + 1) % $order.Count]
        Set-HBTier; $hb.Hold = $true
        $say = if ($hb.ForcedTier) { "You picked $($hb.Tier)." } else { "The booster picked $($hb.Tier) for this PC." }
        Update-HBView; $hb.Hold = $true
        Set-LookTell $script:UI 'How hard it boosts' "$say LOW boosts hardest (for lighter PCs), MID is for most gaming PCs, HIGH is a light touch for strong PCs."
    })
    $ui.RescanBtn.Add_Click({
        $hb = $script:HB; $hb.Hold = $false; Invoke-HBScan
        if ($hb.Scan) { Update-HBView; Set-LookSay $script:UI 'LOOKING...' 'Reading your PC and your games.'; $hb.ScanTimer.Start() }
    })
    $ui.BoostBtn.Add_Click({ Invoke-HBButton 'boost' })
    $ui.RestoreBtn.Add_Click({ Invoke-HBButton 'restore' })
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
    $win.Add_Closed({ $script:HB.PollTimer.Stop(); $script:HB.ScanTimer.Stop() })
    foreach ($ev in 'StateChanged', 'Activated', 'Deactivated') { $win."Add_$ev"({ if ($script:Look) { Update-HBMotion } }) }
    $win.Add_ContentRendered({
        $hb = $script:HB; $ui = $script:UI
        if ($hb.Started) { return }
        $hb.Started = $true
        $l = Start-LookPicture -Ui $ui -Folder $HB_High -Speeds @{ A = 1.1 } -Pose {
            param($P)
            $s = [Math]::Max(0.0, [Math]::Min(1.0, ($P.Now.A - 0.1) / 0.9)); $s = $s * $s * (3 - 2 * $s)
            $P.SpinSpeed = (0.25 + 7.25 * $s) * $(if ($P.Goal.Bad -gt 0) { 0.08 } else { 1.0 })
            (0.28 + $P.GazeX * 0.55), ($P.GazeY * 0.5 + 0.08)
        }
        if (-not $l.Pic.Ok) { $ui.MotionBtn.Visibility = 'Collapsed'; $ui.HeadLine.Text = $l.Pic.Error }
        $hb.AfterScan = { Start-HBAfterScan }
        Update-HBMotion
        $ui.BoostBtn.IsEnabled = $false; $ui.RestoreBtn.IsEnabled = $false; $ui.RescanBtn.IsEnabled = $false; $ui.TierBtn.IsEnabled = $false
        Invoke-HBScan
        if ($hb.Scan) { $hb.ScanTimer.Start() }
    })
    [void]$win.ShowDialog()
}

function Start-HBAfterScan {
    # The PC is read: show it, and in the admin window start what was asked for.
    $hb = $script:HB
    if ($hb.Preview -and $Scenario -eq 'session') { $hb.Busy = $true }
    if ($Session) { $hb.Game = if ($GameDir) { @($hb.Games | Where-Object { $_.InstallDir -eq $GameDir }) | Select-Object -First 1 } else { $null } }
    Show-HBPage $(if ($Tab) { $Tab } elseif ($hb.Pending) { 'RESTORE' } elseif ($hb.Preview -and $Scenario -in 'session', 'done') { 'CHANGES' } else { 'GAMES' })
    Update-HBMotion
    if (-not $hb.Preview -and $hb.Admin -and ($Session -or $RestoreOnly)) {
        Start-HBWorker $(if ($RestoreOnly) { 'restore' } else { 'boost' }) $(if ($RestoreOnly) { '' } else { $GameDir })
        Show-HBWorkerStarted
    }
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
if ([Threading.Thread]::CurrentThread.GetApartmentState() -ne 'STA') { Write-Host 'Please start this with GameBooster-HIGH.bat (it needs a normal PowerShell window).'; exit 1 }
if (($Session -or $RestoreOnly) -and -not (Test-HBAdmin)) { Write-Host 'This part needs admin rights. Start GameBooster-HIGH.bat and press BOOST.'; exit 1 }
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
. (Join-Path $HB_High 'Picture.ps1')
. (Join-Path $HB_High 'Look.ps1')
Show-HBWindow
