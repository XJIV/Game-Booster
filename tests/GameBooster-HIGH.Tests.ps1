# Tests for the HIGH window (GameBooster-HIGH.ps1). Run:
#   powershell -NoProfile -ExecutionPolicy Bypass -File tests\GameBooster-HIGH.Tests.ps1
# Loads the functions only (-NoWindow). Changes nothing on the PC: every step that could change
# something is replaced by a fake that only writes down that it was called.
$root = Resolve-Path (Join-Path $PSScriptRoot '..')
$highPath = Join-Path $root 'GameBooster-HIGH.ps1'
$batPath  = Join-Path $root 'GameBooster.bat'
$launcher = Join-Path $root 'GameBooster-HIGH.bat'
. $highPath -NoWindow

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
. (Join-Path $root 'high\Picture.ps1')
. (Join-Path $root 'high\Look.ps1')

$script:pass = 0; $script:fail = 0
function Assert-Eq($Name, $Expected, $Actual) {
    if ("$Expected" -eq "$Actual") { $script:pass++; Write-Host "PASS  $Name" -ForegroundColor Green }
    else { $script:fail++; Write-Host "FAIL  $Name : expected [$Expected] got [$Actual]" -ForegroundColor Red }
}
function Assert-True($Name, $Cond) { Assert-Eq $Name 'True' ([bool]$Cond) }

$specsMid = [pscustomobject]@{ CpuName = 'Test CPU'; Cores = 12; RamGB = 16; GpuName = 'Test GPU'; VramGB = 8; IsLaptop = $false; OnBattery = $false }
$specsBat = [pscustomobject]@{ CpuName = $null; Cores = $null; RamGB = 8; GpuName = $null; VramGB = $null; IsLaptop = $true; OnBattery = $true }
$mid = Get-GBProfile 'MID'; $high = Get-GBProfile 'HIGH'; $low = Get-GBProfile 'LOW'

# ---------- state -> rows ----------
$sys = @(Get-HBSystemRows $specsMid 'MID' $false)
Assert-Eq   'system: 5 rows'                      5 $sys.Count
Assert-Eq   'system: threads shown'               'TEST CPU (12 THREADS)' $sys[0].Value
Assert-Eq   'system: tier words'                  'MID - BALANCED BOOST' $sys[4].Value
Assert-True 'system: forced tier is marked'       ((Get-HBSystemRows $specsMid 'LOW' $true)[4].Value -like '*FORCED')
$sysBat = @(Get-HBSystemRows $specsBat 'LOW' $false)
Assert-True 'system: on battery is an alert'      ($sysBat[3].Alert -and $sysBat[3].Value -eq 'LAPTOP (ON BATTERY)')
Assert-Eq   'system: unknown values say UNKNOWN'  'UNKNOWN' $sysBat[0].Value
Assert-True 'system: nothing else is red'         (-not ($sys | Where-Object { $_.Alert }))

$ch = @(Get-HBChangeRows $mid $specsMid @())
Assert-Eq   'changes: 11 rows'                    11 $ch.Count
Assert-Eq   'changes: power plan planned'         'HIGH PERFORMANCE' $ch[0].Value
Assert-Eq   'changes: MID closes up to 15 apps'   'CLOSE UP TO 15' $ch[3].Value
Assert-Eq   'changes: MID pauses up to 5'         'PAUSE UP TO 5' $ch[4].Value
Assert-Eq   'changes: browsers unchanged on MID'  'UNCHANGED' $ch[7].Value
Assert-Eq   'changes: browsers lowered on LOW'    'BELOW NORMAL' (Get-HBChangeRows $low $specsMid @())[7].Value
Assert-True 'changes: battery leaves power alone' ((Get-HBChangeRows $mid $specsBat @())[0].Alert)
$res = @(@{ Label = 'Power plan'; Result = 'OK (High Performance)' }, @{ Label = 'Pause background services'; Result = 'SKIPPED (none)' },
         @{ Label = 'Game priority High (SampleRacer)'; Result = 'OK' })
$ch2 = @(Get-HBChangeRows $mid $specsMid $res)
Assert-Eq   'changes: step result shown (OK)'     'OK' $ch2[0].Value
Assert-Eq   'changes: step result shown (SKIPPED)' 'SKIPPED' $ch2[4].Value
Assert-Eq   'changes: skipped is dim, not red'    'Dim' $ch2[4].Tone
Assert-Eq   'changes: priority step mapped'       'OK' $ch2[5].Value
Assert-Eq   'changes: steps not run stay planned' 'CLOSE UP TO 15' $ch2[3].Value

$deb = Get-HBDebloatRows $mid
Assert-Eq   'debloat: MID apps'                   15 @($deb.Apps).Count
Assert-Eq   'debloat: MID services'               5 @($deb.Services).Count
Assert-True 'debloat: closing Edge is red'        (@($deb.Apps | Where-Object { $_.Key -eq 'EDGE' -and $_.Alert }).Count -eq 1)
Assert-True 'debloat: HIGH keeps Edge'            (-not (@((Get-HBDebloatRows $high).Apps) | Where-Object { $_.Key -eq 'EDGE' }))
Assert-Eq   'debloat: HIGH pauses 3'              3 @((Get-HBDebloatRows $high).Services).Count
Assert-True 'debloat: nothing is uninstalled'     (-not (($deb.Apps + $deb.Services) | Where-Object { $_.Value -match 'UNINSTALL|REMOVE|DELETE' }))
Assert-True 'debloat: Discord never listed'       (-not ((Get-HBDebloatRows $low).Apps | Where-Object { $_.Key -match 'DISCORD' }))

$rr = @(Get-HBRestoreRows $null)
Assert-Eq   'restore: clean state'                'FINISHED CLEANLY' $rr[0].Value
Assert-True 'restore: clean state is not red'     (-not ($rr | Where-Object { $_.Alert }))
$planted = [pscustomobject]@{
    OldPlan = '381b4222-f694-41f0-9685-ff5bb260df2e'; TempPlan = 'x; calc.exe'
    Registry = @([pscustomobject]@{ Path = 'HKCU:\System\GameConfigStore'; Name = 'GameDVR_Enabled'; Existed = $true; Value = 1 },
                 [pscustomobject]@{ Path = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System'; Name = 'EnableLUA'; Existed = $true; Value = 0 })
    StoppedServices = @('SysMain', 'EvilSvc') }
$rr = @(Get-HBRestoreRows $planted)
Assert-True 'restore: unfinished session is red'  ($rr[0].Alert -and $rr[0].Value -eq 'DID NOT FINISH')
Assert-True 'restore: power plan listed'          ($rr | Where-Object { $_.Key -eq 'POWER PLAN' })
Assert-True 'restore: known setting listed'       ($rr | Where-Object { $_.Key -eq 'GAME DVR SETTING' -and $_.Value -eq 'PUT BACK TO 1' })
Assert-True 'restore: unknown setting not shown'  (-not ($rr | Where-Object { $_.Key -match 'ENABLELUA' }))
Assert-True 'restore: unknown service not shown'  (-not ($rr | Where-Object { $_.Key -match 'EVILSVC' }))
Assert-True 'restore: bad plan id not shown'      (-not ($rr | Where-Object { $_.Key -eq 'TEMPORARY POWER PLAN' }))
Assert-True 'restore: old-version file noted'     ((Get-HBRestoreRows ([pscustomobject]@{ LegacyFile = $true })) | Where-Object { $_.Key -like 'RESTORE FILE*' })

$st = @(Get-HBStepRows @(@{ Label = 'Game start'; Result = 'SKIPPED (x)' }, @{ Label = 'Error'; Result = 'FAILED (y)' }))
Assert-Eq   'steps: skipped is dim'               'Dim' $st[0].Tone
Assert-Eq   'steps: failed is red'                'Red' $st[1].Tone

# ---------- motion ----------
$m = New-HBMotion 'LIVE' $false
$p = Get-HBMotionPlan $m $false
Assert-Eq   'motion: LIVE runs at 24 fps'         'RUNNING 24 1' "$($p.State) $($p.Fps) $($p.Speed)"
Assert-Eq   'motion: minimized pauses'            'PAUSED' (Get-HBMotionPlan $m $true).State
Assert-Eq   'motion: boost running, window behind the game = paused' 'PAUSED' (Get-HBMotionPlan $m $false $true).State
$null = Step-HBMotion $m
$p = Get-HBMotionPlan $m $false
Assert-Eq   'motion: CALM is half speed, 12 fps'  'CALM RUNNING 12 0.5' "$($m.Mode) $($p.State) $($p.Fps) $($p.Speed)"
$null = Step-HBMotion $m
Assert-Eq   'motion: OFF is a still picture'      'OFF STOPPED' "$($m.Mode) $((Get-HBMotionPlan $m $false).State)"
$null = Step-HBMotion $m
Assert-Eq   'motion: OFF -> LIVE'                 'LIVE' $m.Mode
$r = New-HBMotion 'LIVE' $true
Assert-Eq   'motion: Windows animations off = paused' 'STOPPED PAUSED (TAP)' "$((Get-HBMotionPlan $r $false).State) $((Get-HBMotionPlan $r $false).Label)"
$null = Step-HBMotion $r
Assert-Eq   'motion: one tap is LIVE'             'LIVE RUNNING' "$($r.Mode) $((Get-HBMotionPlan $r $false).State)"
Assert-Eq   'motion: picked mode wins over Windows' 'RUNNING' (Get-HBMotionPlan (New-HBMotion 'LIVE' $true $true) $false).State
Assert-Eq   'motion: unknown mode is LIVE'        'LIVE' (New-HBMotion 'FAST').Mode

# ---------- admin only when needed: the elevated start ----------
$a = Get-HBElevatedArgs 'C:\Tools\GameBooster-HIGH.ps1' 'boost' 'X:\Games\Sample Racer\' 'mid'
Assert-Eq   'elevate: boost args' '-NoProfile -ExecutionPolicy Bypass -File "C:\Tools\GameBooster-HIGH.ps1" -Session -GameDir "X:\Games\Sample Racer" -Tier mid' $a
Assert-Eq   'elevate: restore args' '-NoProfile -ExecutionPolicy Bypass -File "C:\Tools\GameBooster-HIGH.ps1" -RestoreOnly' (Get-HBElevatedArgs 'C:\Tools\GameBooster-HIGH.ps1' 'restore' 'X:\G' '')
Assert-Eq   'elevate: start it myself' '-NoProfile -ExecutionPolicy Bypass -File "C:\Tools\GameBooster-HIGH.ps1" -Session' (Get-HBElevatedArgs 'C:\Tools\GameBooster-HIGH.ps1' 'boost' '' '')
Assert-True 'elevate: a picked motion goes along' ((Get-HBElevatedArgs 'C:\a.ps1' 'boost' '' '' 'OFF') -like '*-Motion OFF')
$threw = $false; try { $null = Get-HBElevatedArgs 'C:\a.ps1' 'boost' 'X:\Bad"Name' '' } catch { $threw = $true }
Assert-True 'elevate: a quote in a path is refused' $threw


function Test-Layout($Ui, [double]$W, [double]$H) {
    # Measured sizes only, no drawing. Returns the names of parts that do not fit.
    $r = $Ui.Window.Content; $Ui.Window.Content = $null
    try {
        $box = New-Object Windows.Controls.ContentControl; $box.Resources = $Ui.Window.Resources; $box.FontFamily = $Ui.Window.Resources['Mono']; $box.FontSize = 14; $box.Content = $r
        $box.Measure((New-Object Windows.Size $W, $H)); $box.Arrange((New-Object Windows.Rect 0, 0, $W, $H)); $box.UpdateLayout()
        if ($Ui.Stage.ActualHeight -lt 200) { "Stage $($Ui.Stage.ActualHeight)" }
        foreach ($k in $Ui.Keys) {
            $e = $Ui[$k]
            if ($e -isnot [Windows.Controls.Button] -and $e -isnot [Windows.Controls.RadioButton] -and $e -isnot [Windows.Controls.CheckBox]) { continue }
            $up = $e; $on = $true; while ($up -and $up -ne $r) { if ($up.Visibility -ne 'Visible') { $on = $false }; $up = [Windows.Media.VisualTreeHelper]::GetParent($up) }
            if (-not $on) { continue }
            if ($e.ActualWidth -lt 5 -or [Windows.Controls.Primitives.LayoutInformation]::GetLayoutClip($e)) { "$k is cut off"; continue }
            $a = $e.TranslatePoint((New-Object Windows.Point 0, 0), $r); $b = $e.TranslatePoint((New-Object Windows.Point $e.ActualWidth, $e.ActualHeight), $r)
            if ($a.X -lt -0.5 -or $a.Y -lt -0.5 -or $b.X -gt $r.ActualWidth + 0.5 -or $b.Y -gt $r.ActualHeight + 0.5 -or $e.DesiredSize.Width -gt $e.ActualWidth + $e.Margin.Left + $e.Margin.Right + 0.5) { $k }
        }
        # buttons on one line must not cover each other
        $line = @($Ui.Keys | Where-Object { ($Ui[$_] -is [Windows.Controls.Button] -or $Ui[$_] -is [Windows.Controls.RadioButton]) -and $Ui[$_].ActualWidth -gt 0 -and $Ui[$_].Visibility -eq 'Visible' } | ForEach-Object {
            $q = $Ui[$_].TranslatePoint((New-Object Windows.Point 0, 0), $r); [pscustomobject]@{ K = $_; X = $q.X; Y = [Math]::Round($q.Y); R = $q.X + $Ui[$_].ActualWidth } } | Sort-Object Y, X)
        for ($i = 1; $i -lt $line.Count; $i++) { if ([Math]::Abs($line[$i].Y - $line[$i - 1].Y) -lt 5 -and $line[$i].X -lt $line[$i - 1].R - 0.5) { "$($line[$i - 1].K) covers $($line[$i].K)" } }
    } finally { $box.Content = $null; $Ui.Window.Content = $r }
}

# ---------- words for every state (pure) ----------
$d = Get-HBPreviewData 'clean'
function New-Model([hashtable]$With) { $m = @{ Specs = $d.Specs; Games = $d.Games; Game = $d.Games[0]; Tier = 'MID'; Plan = $mid; Pending = $null; Results = @(); Phase = 'READY'; Error = $null; Busy = $false; ForcedTier = '' }; foreach ($k in $With.Keys) { $m[$k] = $With[$k] }; $m }
$v = Get-HBView (New-Model @{})
Assert-True 'words: ready names the tier and the game' ($v.Big -eq 'READY' -and $v.Small -like '*MID*Sample Racer*' -and -not $v.Bad)
$v = Get-HBView (New-Model @{ Busy = $true; Phase = 'GAME RUNNING - KEEP THIS WINDOW OPEN' })
Assert-True 'words: full power only while the game runs' ($v.Big -eq 'FULL POWER' -and $v.Speed -eq 1)
foreach ($ph in 'STARTING', 'CHECKING THE LAST SESSION', 'READING THIS PC', '') { Assert-Eq "words: '$ph' does not claim a boost" 'ONE MOMENT' (Get-HBView (New-Model @{ Busy = $true; Phase = $ph })).Big }
foreach ($ph in 'BOOSTING', 'STARTING SAMPLE RACER', 'START YOUR GAME NOW (WAITING UP TO 10 MIN)') {
    $v = Get-HBView (New-Model @{ Busy = $true; Phase = $ph }); Assert-True "words: '$ph' is not full power" ($v.Big -eq 'SPINNING UP' -and $v.Speed -lt 1)
}
foreach ($ph in 'PUTTING YOUR PC BACK', 'ENDING THE BOOST, PUTTING YOUR PC BACK') { Assert-Eq "words: '$ph'" 'PUTTING IT BACK' (Get-HBView (New-Model @{ Busy = $true; Phase = $ph })).Big }
$v = Get-HBView (New-Model @{ Pending = $planted })
Assert-True 'words: unfinished boost is red' ($v.Bad -and $v.Big -eq 'LAST BOOST DID NOT END' -and $v.Text -like '*RESTORE NOW*')
$v = Get-HBView (New-Model @{ Error = 'boom' })
Assert-True 'words: an error is red and shown' ($v.Bad -and $v.Small -eq 'boom')
Assert-Eq   'words: after a game' 'ALL PUT BACK' (Get-HBView (New-Model @{ Phase = 'RESTORED - THANKS FOR PLAYING' })).Big
Assert-True 'words: "did you win" only after a game was played' ((Get-HBView (New-Model @{ Phase = 'RESTORED' })).Small -notlike '*win*')
Assert-True 'words: battery is mentioned' ((Get-HBView (New-Model @{ Specs = $specsBat })).Text -like '*battery*')

# ---------- looking at the PC on another thread ----------
function New-Scan([scriptblock]$Code) { $q = [PowerShell]::Create(); [void]$q.AddScript($Code); @{ PS = $q; Handle = $q.BeginInvoke() } }
function Wait-Scan { for ($i = 0; $i -lt 100 -and $script:HB.Scan; $i++) { [Threading.Thread]::Sleep(30); Receive-HBScan } }
$script:HB = New-Model @{ Preview = $false; Pending = $null }; $script:HB.AfterScan = { $script:after = $true }; $script:after = $false
$script:HB.Scan = New-Scan { @{ Specs = [pscustomobject]@{ RamGB = 32; Cores = 16; VramGB = 12; OnBattery = $false }; Games = @([pscustomobject]@{ Name = 'New'; InstallDir = 'X:\New'; Source = 'Steam' }); Pending = $null } }
Wait-Scan
Assert-True 'scan: result is used, first game is picked' ($script:HB.Tier -eq 'HIGH' -and $script:HB.Game.Name -eq 'New' -and $script:after)
$script:HB.AfterScan = { }; $script:HB.Self = $true; $script:HB.Game = $null
$script:HB.Scan = New-Scan { @{ Specs = [pscustomobject]@{ RamGB = 32 }; Games = @([pscustomobject]@{ Name = 'New'; InstallDir = 'X:\New'; Source = 'Steam' }); Pending = $null } }
Wait-Scan
Assert-True 'scan: "I start the game myself" stays picked' ($null -eq $script:HB.Game)
function Get-HBPendingState { $null }
$script:HB.AfterScan = { }; $script:HB.Scan = New-Scan { throw 'WMI is broken' }
Wait-Scan
Assert-True 'scan: a broken PC read still gives a working window' ($script:HB.Tier -eq 'MID' -and @($script:HB.Games).Count -eq 0 -and $script:HB.ScanError)
. $highPath -NoWindow

# ---------- boxes ----------
$m = New-Model @{}
Assert-Eq   'boxes: games + start it myself' 4 @(Get-HBBoxes $m 'GAMES').Count
Assert-Eq   'boxes: changes + this PC' 16 @(Get-HBBoxes $m 'CHANGES').Count
Assert-Eq   'boxes: apps + services' 20 @(Get-HBBoxes $m 'DEBLOAT').Count
Assert-True 'boxes: every change and app has an explanation' (-not (@(Get-HBBoxes $m 'CHANGES') + @(Get-HBBoxes $m 'DEBLOAT') | Where-Object { -not $_.Text }))
Assert-True 'boxes: restore shows an unfinished session in red' (@(Get-HBBoxes (New-Model @{ Pending = $planted }) 'RESTORE')[0].Alert)
Assert-Eq   'boxes: no steps yet' 1 @(Get-HBBoxes $m 'STEPS').Count

# ---------- the window (built, never shown) ----------
$script:UI = New-HBUi
$script:HB = New-HBModel
$script:HB.Preview = $true; $script:HB.Specs = $d.Specs; $script:HB.Games = $d.Games; $script:HB.Game = $d.Games[0]
Set-HBTier
Update-HBView
Assert-True 'window: BOOST is off in preview'     (-not $script:UI.BoostBtn.IsEnabled)
Assert-True 'window: BOOST says preview'          ($script:UI.BoostBtn.Content -like '*PREVIEW*')
Assert-True 'window: RESTORE NOW off when clean'  (-not $script:UI.RestoreBtn.IsEnabled)
Assert-Eq   'window: header shows preview'        'PREVIEW: NOTHING APPLIES' $script:UI.ModeText.Text
Assert-Eq   'window: the picked game is marked'   0 $script:UI.Boxes.SelectedIndex
Assert-True 'preview: made-up games only'         (-not ($d.Games | Where-Object { $_.InstallDir -notlike 'X:\Games\*' -or $_.Launch -ne 'preview' }))
foreach ($size in @(@(1264, 821), @(1024, 641))) { Assert-Eq "layout $($size -join 'x'): everything fits" '' ((Test-Layout $script:UI $size[0] $size[1]) -join ', ') }
$script:HB.Preview = $false; $script:HB.Pending = $planted; $script:HB.Page = 'RESTORE'
Update-HBView
Assert-True 'window: RESTORE NOW on when pending' ($script:UI.RestoreBtn.IsEnabled)
Assert-Eq   'window: says the last boost did not end' 'LAST BOOST DID NOT END' $script:UI.SayBig.Text
# the window follows the worker (a made-up one)
$script:HB.Pending = $null; $script:HB.Busy = $true
$script:HB.PollTimer = New-Object Windows.Threading.DispatcherTimer
$script:HB.Job = @{ Sync = [hashtable]::Synchronized(@{ Steps = [Collections.ArrayList]::Synchronized([Collections.ArrayList]@(@{ Label = 'Power plan'; Result = 'OK (x)' })); Phase = 'GAME RUNNING - KEEP THIS WINDOW OPEN'; Done = $false; Error = $null }) }
$script:HB.Page = 'STEPS'
Receive-HBWorker
Assert-Eq   'window: shows the worker is running' 'FULL POWER' $script:UI.SayBig.Text
Assert-True 'window: END BOOST is there while boosting' ($script:UI.EndBtn.Visibility -eq 'Visible' -and $script:UI.EndBtn.IsEnabled -and $script:UI.BoostBtn.Visibility -eq 'Collapsed')
Assert-Eq   'window: steps are shown'             'Power plan' @($script:UI.Boxes.ItemsSource)[0].Key
foreach ($size in @(@(1264, 821), @(1024, 641))) { Assert-Eq "layout boosting $($size -join 'x'): everything fits" '' ((Test-Layout $script:UI $size[0] $size[1]) -join ', ') }

# ---------- preview never runs anything ----------
$script:calls = New-Object System.Collections.Generic.List[string]
function Start-Process { $script:calls.Add('Start-Process') }
function Stop-Service { $script:calls.Add('Stop-Service') }
function Invoke-GBBoost { $script:calls.Add('Invoke-GBBoost') }
function Restore-GBState { $script:calls.Add('Restore-GBState') }
function Save-GBState { $script:calls.Add('Save-GBState') }
function Invoke-GBPowercfg { $script:calls.Add('Invoke-GBPowercfg') }
$script:HB = @{ Preview = $true; Busy = $false; Game = $d.Games[0]; ForcedTier = ''; Job = $null }
Assert-Eq   'preview: BOOST runs nothing'         'PREVIEW' (Invoke-HBAction 'boost')
Assert-Eq   'preview: RESTORE runs nothing'       'PREVIEW' (Invoke-HBAction 'restore')
Start-HBWorker 'boost' 'X:\Games\Sample Racer'
Assert-True 'preview: no worker is started'       ($null -eq $script:HB.Job)
Assert-Eq   'preview: no command was called'      0 $script:calls.Count
$script:HB.Preview = $false; $script:HB.Busy = $true
Assert-Eq   'busy: a second boost is refused'     'BUSY' (Invoke-HBAction 'boost')
Remove-Item function:\Start-Process, function:\Stop-Service, function:\Invoke-GBBoost, function:\Restore-GBState, function:\Save-GBState, function:\Invoke-GBPowercfg

# ---------- the worker runs the booster's steps in GameBooster.bat's order (all faked) ----------
$fakes = 'Read-GBState', 'Restore-GBState', 'Remove-GBState', 'Get-GBSpecs', 'Get-GBForcedTier', 'Get-GBTier', 'Get-GBProfile', 'Get-GBGames',
         'New-GBState', 'Save-GBState', 'Invoke-GBBoost', 'Get-GBExeNames', 'Start-Process', 'Wait-GBGameStart', 'Find-GBStartedGame',
         'Get-GBLibraryRoots', 'Watch-GBGame', 'Restore-GBOtherPriorities'
$saved = @{}
foreach ($f in $fakes) { if (Test-Path "function:\$f") { $saved[$f] = (Get-Item "function:\$f").ScriptBlock } }
function Read-GBState { Use-Fake 'Read-GBState' }
function Restore-GBState { Use-Fake 'Restore-GBState' }
function Remove-GBState { Use-Fake 'Remove-GBState' }
function Get-GBSpecs { Use-Fake 'Get-GBSpecs' }
function Get-GBForcedTier { Use-Fake 'Get-GBForcedTier' }
function Get-GBTier { Use-Fake 'Get-GBTier' }
function Get-GBProfile { Use-Fake 'Get-GBProfile' }
function Get-GBGames { Use-Fake 'Get-GBGames' }
function New-GBState { Use-Fake 'New-GBState' }
function Save-GBState { Use-Fake 'Save-GBState' }
function Invoke-GBBoost { Use-Fake 'Invoke-GBBoost' }
function Get-GBExeNames { Use-Fake 'Get-GBExeNames' }
function Start-Process { Use-Fake 'Start-Process' }
function Wait-GBGameStart { Use-Fake 'Wait-GBGameStart' }
function Find-GBStartedGame { Use-Fake 'Find-GBStartedGame' }
function Get-GBLibraryRoots { Use-Fake 'Get-GBLibraryRoots' }
function Watch-GBGame { Use-Fake 'Watch-GBGame' }
function Restore-GBOtherPriorities { Use-Fake 'Restore-GBOtherPriorities' }
function Use-Fake([string]$Name) { $script:calls.Add($Name); & $script:fakeOut $Name }
$script:fakeOut = {
    param($Name)
    switch ($Name) {
        'Read-GBState'       { $script:leftover }
        'Get-GBSpecs'        { $specsMid }
        'Get-GBForcedTier'   { $null }
        'Get-GBTier'         { 'MID' }
        'Get-GBProfile'      { @{ Apps = @(); Services = @(); LowerBrowsers = $false } }
        'Get-GBGames'        { [pscustomobject]@{ Name = 'Fake'; Source = 'Steam'; InstallDir = 'X:\Fake'; Launch = 'steam://rungameid/1' } }
        'New-GBState'        { [pscustomobject]@{ OldPlan = $null; TempPlan = $null; Registry = @(); StoppedServices = @() } }
        'Wait-GBGameStart'   { if ($script:cancelWait) { Start-Sleep -Seconds 2 }; [pscustomobject]@{ Id = 1 } }
        'Find-GBStartedGame' { [pscustomobject]@{ Dir = 'X:\Fake'; Name = 'Fake' } }
        default              { $null }
    }
}
function New-Sync { [hashtable]::Synchronized(@{ Steps = [Collections.ArrayList]::Synchronized((New-Object Collections.ArrayList)); Phase = ''; Done = $false; Cancel = $false; Error = $null }) }

$script:calls.Clear(); $script:leftover = $null; $script:cancelWait = $false
$sync = New-Sync
Invoke-HBWorker $sync 'boost' 'X:\Fake' ''
Assert-Eq 'worker: same order as GameBooster.bat' 'Read-GBState Get-GBSpecs Get-GBForcedTier Get-GBTier Get-GBProfile Get-GBGames New-GBState Save-GBState Invoke-GBBoost Get-GBExeNames Start-Process Wait-GBGameStart Watch-GBGame Restore-GBOtherPriorities Restore-GBState Remove-GBState' ($script:calls -join ' ')
Assert-Eq 'worker: ends restored'               'RESTORED - THANKS FOR PLAYING' $sync.Phase

$script:calls.Clear(); $script:leftover = [pscustomobject]@{ StoppedServices = @('SysMain') }
$sync = New-Sync
Invoke-HBWorker $sync 'restore' '' ''
Assert-Eq 'worker: RESTORE NOW only restores'   'Read-GBState Restore-GBState Remove-GBState' ($script:calls -join ' ')

$script:calls.Clear(); $script:leftover = $null
$sync = New-Sync
Invoke-HBWorker $sync 'boost' 'X:\Not there' ''
Assert-True 'worker: unknown game changes nothing' (-not ($script:calls -contains 'Invoke-GBBoost' -or $script:calls -contains 'Save-GBState'))

# END BOOST while waiting: the wait stops and everything is put back (same Start-Sleep as the worker uses).
$script:calls.Clear(); $script:cancelWait = $true
$Sync = New-Sync; $Sync.Cancel = $true
function Start-Sleep { param([int]$Seconds = 0) if ($Sync.Cancel) { throw $HB_StopMessage } }
$stopped = $false
try { Invoke-HBWorker $Sync 'boost' 'X:\Fake' '' } catch { $stopped = ("$_" -eq $HB_StopMessage) }
Assert-True 'end boost: the wait was stopped'    $stopped
Assert-Eq   'end boost: everything put back'      'Restore-GBOtherPriorities Restore-GBState Remove-GBState' (($script:calls | Select-Object -Last 3) -join ' ')
Remove-Item function:\Start-Sleep
foreach ($f in $fakes) { Remove-Item "function:\$f" -ErrorAction SilentlyContinue; if ($saved.ContainsKey($f)) { Set-Item "function:\$f" $saved[$f] } }

# ---------- command parity with GameBooster.bat (read from both files) ----------
function Get-Ast([string]$Path) { $t = $null; $e = $null; [System.Management.Automation.Language.Parser]::ParseFile($Path, [ref]$t, [ref]$e) }
function Get-Fn($Ast, [string]$Name) { $Ast.Find({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $Name }, $true) }
$ui = 'Write-GBStep', 'Show-GBSpecs', 'Select-GBGame'
function Get-Steps($Node, $Skip) {
    @($Node.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] }, $true) | Where-Object {
        $name = $_.GetCommandName()
        $inSkip = $Skip -and $_.Extent.StartOffset -ge $Skip.Extent.StartOffset -and $_.Extent.EndOffset -le $Skip.Extent.EndOffset
        $name -and -not $inSkip -and ($name -match '^[A-Za-z]+-GB\w+$' -or $name -eq 'Start-Process') -and $ui -notcontains $name
    } | ForEach-Object { $_.GetCommandName() })
}
$batAst = Get-Ast $batPath; $highAst = Get-Ast $highPath
$main = Get-Fn $batAst 'Main'
$dryBlock = $main.Find({ param($n) $n -is [System.Management.Automation.Language.IfStatementAst] -and $n.Clauses[0].Item1.Extent.Text -eq '$dry' }, $true)
$batSteps = Get-Steps $main.Body $dryBlock
$highSteps = @(Get-Steps (Get-Fn $highAst 'Invoke-HBWorker').Body $null | Where-Object { $_ -ne 'Invoke-HBSession' }) + @(Get-Steps (Get-Fn $highAst 'Invoke-HBSession').Body $null)
Assert-True 'parity: GameBooster.bat Main read'   ($batSteps.Count -gt 15)
Assert-Eq   'parity: same steps, same order as GameBooster.bat Main' ($batSteps -join ' ') ($highSteps -join ' ')
$sp = { param($n) $n -is [System.Management.Automation.Language.CommandAst] -and $n.GetCommandName() -eq 'Start-Process' }
Assert-Eq   'parity: games are started the same way' (($main.FindAll($sp, $true) | ForEach-Object { $_.Extent.Text }) -join ' | ') (((Get-Fn $highAst 'Invoke-HBSession').FindAll($sp, $true) | ForEach-Object { $_.Extent.Text }) -join ' | ')
$own = @($highAst.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -match '-GB' }, $true) | ForEach-Object { $_.Name })
Assert-Eq   'parity: no copy of any booster function (only the window''s step line)' 'Write-GBStep' ($own -join ' ')
$batFns = @($batAst.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true) | ForEach-Object { $_.Name })
$used = @($highAst.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] }, $true) | ForEach-Object { $_.GetCommandName() } | Where-Object { $_ -match '^[A-Za-z]+-GB\w+$' } | Sort-Object -Unique)
Assert-True 'parity: every booster function used exists in GameBooster.bat' (-not ($used | Where-Object { $batFns -notcontains $_ -and $_ -ne 'Write-GBStep' }))
Assert-True 'parity: restore is GameBooster.bat''s own (Select-GBSafeState used)' ($used -contains 'Select-GBSafeState')


# ---------- the picture and the look (files next to the window) ----------
$highDir = Join-Path $root 'high'
foreach ($f in 'Picture.ps1', 'Look.ps1', 'scene.hlsl', 'scene.cso', 'letters.hlsl', 'letters.cso', 'fonts\IBMPlexMono-Regular.ttf', 'fonts\IBMPlexMono-Medium.ttf', 'fonts\VT323-Regular.ttf', 'fonts\OFL-IBMPlexMono.txt', 'fonts\OFL-VT323.txt') {
    Assert-True "high: $f is there" (Test-Path (Join-Path $highDir $f))
}
foreach ($f in 'scene.cso', 'letters.cso') {
    $b = [IO.File]::ReadAllBytes((Join-Path $highDir $f))
    Assert-True "high: $f is a small pixel shader (ps_3_0), not a program" ($b.Length -lt 20000 -and $b[0] -eq 0 -and $b[1] -eq 3 -and $b[2] -eq 0xFF -and $b[3] -eq 0xFF)
}
foreach ($f in 'Picture.ps1', 'Look.ps1') {
    $text = [IO.File]::ReadAllText((Join-Path $highDir $f))
    Assert-True "high: $f is plain ASCII" ($text -notmatch '[^\x00-\x7F]')
    Assert-True "high: $f has no download, encoded, hidden or registry commands" ($text -notmatch '(?i)Invoke-Expression|\biex\b|EncodedCommand|FromBase64String|WindowStyle|DownloadString|Invoke-WebRequest|Net\.WebClient|Start-Process|Set-ItemProperty|Remove-Item|Start-BitsTransfer|DllImport')
}
$p = New-Picture -Panel (New-Object Windows.Controls.Grid) -Folder $highDir -Pose { param($P) 0.1, 0.2 }
Assert-True 'picture: starts, or says why not' ($p.Ok -or $p.Error)
$p2 = New-Picture -Panel (New-Object Windows.Controls.Grid) -Folder (Join-Path $root 'not-here') -Pose { param($P) 0.1, 0.2 }
Assert-True 'picture: missing files give a message, not a crash' (-not $p2.Ok -and $p2.Error)
$n = Get-PictureNoise; $px = New-Object 'byte[]' (258 * 258 * 4); $n.CopyPixels($px, 1032, 0)
$at = { param($x, $y, $c) $px[$y * 1032 + $x * 4 + $c] }
Assert-True 'picture: the dots repeat at the edge' ((& $at 0 5 2) -eq (& $at 256 5 2) -and (& $at 257 5 2) -eq (& $at 1 5 2) -and (& $at 9 0 2) -eq (& $at 9 256 2))
Assert-True 'picture: green is red, 37 right and 17 down' ((& $at 11 21 1) -eq (& $at 48 38 2) -and (& $at 230 250 1) -eq (& $at 11 11 2))
# the clock: asleep when you are in another program, awake for news
$lu = @{ Window = (New-Object Windows.Window); Stage = (New-Object Windows.Controls.Grid) }
$l = Start-LookPicture -Ui $lu -Folder $highDir -Pose { param($P) 0.1, 0.2 }
if ($l.Pic.Ok) {
    Set-LookMotion $true 1.0 24
    Assert-True 'clock: runs, slower behind another window' ($l.Timer.IsEnabled -and $l.Slow -and $l.Timer.Interval.TotalMilliseconds -eq 100)
    $l.Away = 19.999; [Threading.Thread]::Sleep(5); Step-Look
    Assert-True 'clock: sleeps after 20 seconds away' ($l.Asleep -and -not $l.Timer.IsEnabled)
    Set-LookGoal @{ Bad = 0 }
    Assert-True 'clock: no news, keeps sleeping' ($l.Asleep)
    Set-LookGoal @{ Bad = 1 }
    Assert-True 'clock: news wakes it for 3 seconds' (-not $l.Asleep -and $l.Timer.IsEnabled -and $l.Away -eq 17)
    Set-LookMotion $false
    Assert-True 'clock: MOTION OFF stops it' (-not $l.Timer.IsEnabled -and -not $l.Run)
}
$script:Look = $null
if ($p.Ok) {
    $p.W = 900; $p.H = 400; $p.Unit = 180; $p.Goal.Bad = 1; $p.Goal.A = 0.5
    Step-Picture $p 0.05
    Assert-True 'picture: moves towards the goal' ($p.Now.Bad -gt 0 -and $p.Now.Bad -lt 1)
    Step-Picture $p 0.05 -Snap
    Assert-True 'picture: jumps to the goal when motion is off' ($p.Now.Bad -eq 1 -and $p.Now.A -eq 0.5)
}

# ---------- antivirus hygiene of the HIGH files ----------
$cmds = @($highAst.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] }, $true) | ForEach-Object { $_.GetCommandName() })
Assert-True 'av: no Invoke-Expression / iex'      (-not ($cmds | Where-Object { $_ -in 'Invoke-Expression', 'iex' }))
foreach ($f in $highPath, $launcher) {
    $text = [IO.File]::ReadAllText($f)
    $leaf = Split-Path -Leaf $f
    Assert-True "av: $leaf has no encoded commands"  ($text -notmatch '(?i)-EncodedCommand|-enc\s|FromBase64String')
    Assert-True "av: $leaf has no hidden windows"    ($text -notmatch '(?i)WindowStyle\s+Hidden|-w\s+hidden')
    Assert-True "av: $leaf downloads nothing"        ($text -notmatch '(?i)Invoke-WebRequest|Invoke-RestMethod|DownloadString|DownloadFile|Net\.WebClient|Start-BitsTransfer|bitsadmin|curl\s|wget\s')
    Assert-True "av: $leaf leaves Defender alone"    ($text -notmatch '(?i)Set-MpPreference|Add-MpPreference|DisableRealtimeMonitoring')
    Assert-True "av: $leaf leaves the hosts file alone" ($text -notmatch '(?i)drivers\\etc')
    Assert-True "av: $leaf writes no script to TEMP" ($text -notmatch '(?i)\$env:TEMP|%TEMP%|GetTempPath')
}
$bat = [IO.File]::ReadAllText($launcher)
Assert-True 'av: launcher runs the local file with -File' ($bat -match 'powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0GameBooster-HIGH\.ps1"')
Assert-True 'av: launcher has no -Command'        ($bat -notmatch '(?i)-Command')
Assert-True 'av: launcher does not ask for admin' ($bat -notmatch '(?i)RunAs|net session')

Write-Host ''
Write-Host "$script:pass passed, $script:fail failed" -ForegroundColor $(if ($script:fail) { 'Red' } else { 'Green' })
if ($script:fail) { exit 1 }
