# Tests for the HIGH window (GameBooster-HIGH.ps1). Run:
#   powershell -NoProfile -ExecutionPolicy Bypass -File tests\GameBooster-HIGH.Tests.ps1
# Loads the functions only (-NoWindow). Changes nothing on the PC: every step that could change
# something is replaced by a fake that only writes down that it was called.
$root = Resolve-Path (Join-Path $PSScriptRoot '..')
$highPath = Join-Path $root 'GameBooster-HIGH.ps1'
$batPath  = Join-Path $root 'GameBooster.bat'
$launcher = Join-Path $root 'GameBooster-HIGH.bat'
. $highPath -NoWindow

$script:pass = 0; $script:fail = 0
function Assert-Eq($Name, $Expected, $Actual) {
    if ("$Expected" -eq "$Actual") { $script:pass++; Write-Host "PASS  $Name" -ForegroundColor Green }
    else { $script:fail++; Write-Host "FAIL  $Name : expected [$Expected] got [$Actual]" -ForegroundColor Red }
}
function Assert-True($Name, $Cond) { Assert-Eq $Name 'True' ([bool]$Cond) }

$specsMid = [pscustomobject]@{ CpuName = 'Test CPU'; Cores = 12; RamGB = 16; GpuName = 'Test GPU'; VramGB = 8; IsLaptop = $false; OnBattery = $false }
$specsBat = [pscustomobject]@{ CpuName = $null; Cores = $null; RamGB = 8; GpuName = $null; VramGB = $null; IsLaptop = $true; OnBattery = $true }
$mid = Get-GBProfile 'MID'; $high = Get-GBProfile 'HIGH'; $low = Get-GBProfile 'LOW'

# ---------- dotted rows ----------
$line = Format-HBDots 'READ CPU' '[ OK ]' 40
Assert-Eq   'dots: always width + 1 characters'   41 $line.Length
Assert-True 'dots: key ..... value'               ($line -match '^READ CPU \.{3,} \[ OK \]$')
Assert-Eq   'dots: long value is cut, not wrapped' 41 (Format-HBDots 'K' ('V' * 80) 40).Length
Assert-True 'dots: at least 3 dots'               ((Format-HBDots ('K' * 60) 'VALUE' 40) -match ' \.{3,} VALUE$')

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

# ---------- radar ----------
$bl = @(Get-HBBlips $mid $specsMid $null @())
Assert-Eq   'blips: one per thing touched (MID)'  (1 + 3 + 15 + 5 + 2) $bl.Count
Assert-Eq   'blips: rings 0..4'                   '0 1 2 3 4' ((@($bl | ForEach-Object { $_.Ring }) | Sort-Object -Unique) -join ' ')
Assert-Eq   'blips: LOW lowers 4 browsers too'    6 @(Get-HBBlips $low $specsMid $null @() | Where-Object { $_.Ring -eq 4 }).Count
Assert-True 'blips: angles stay in 30..330'       (-not ($bl | Where-Object { $_.Angle -lt 30 -or $_.Angle -gt 330 }))
Assert-Eq   'blips: only Edge is red when clean'  'msedge' (@($bl | Where-Object { $_.Alert }) | ForEach-Object { $_.Item })
$blp = @(Get-HBBlips $mid $specsMid $planted @())
Assert-True 'blips: pending service is red'       ($blp | Where-Object { $_.Ring -eq 3 -and $_.Item -eq 'SysMain' -and $_.Alert })
Assert-True 'blips: pending plan is red'          ($blp | Where-Object { $_.Ring -eq 0 -and $_.Alert })
Assert-True 'blips: pending setting is red'       ($blp | Where-Object { $_.Ring -eq 1 -and $_.Item -eq 'GameDVR_Enabled' -and $_.Alert })
Assert-True 'blips: done after OK'                (@(Get-HBBlips $mid $specsMid $null $res) | Where-Object { $_.Ring -eq 0 -and $_.Done })
Assert-True 'blips: battery skips power'          (@(Get-HBBlips $mid $specsBat $null @()) | Where-Object { $_.Ring -eq 0 -and $_.Skipped })
$dial = Get-HBDial 0 0 600 400
Assert-Eq   'dial: centre above the caption bar'  186 $dial.Cy
Assert-Eq   'dial: never smaller than 70'         70 (Get-HBDial 0 0 100 100).R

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
$threw = $false; try { $null = Get-HBElevatedArgs 'C:\a.ps1' 'boost' 'X:\Bad"Name' '' } catch { $threw = $true }
Assert-True 'elevate: a quote in a path is refused' $threw

# ---------- the window (built, never shown) ----------
$script:UI = New-HBUi
$d = Get-HBPreviewData 'clean'
$script:HB = @{ Preview = $true; Admin = $false; ForcedTier = ''; Busy = $false; Finished = $false; Specs = $d.Specs; Games = $d.Games
                Pending = $null; Results = @(); Phase = 'READY'; Error = $null; Log = @(); Game = $d.Games[0] }
Set-HBTier
Update-HBView
Assert-True 'window: BOOST is off in preview'     (-not $script:UI.BoostBtn.IsEnabled)
Assert-True 'window: BOOST says preview'          ($script:UI.BoostBtn.Content -like '*PREVIEW*')
Assert-True 'window: RESTORE NOW off when clean'  (-not $script:UI.RestoreBtn.IsEnabled)
Assert-Eq   'window: header shows preview'        'PREVIEW: NOTHING APPLIES' $script:UI.AdminText.Text
Assert-Eq   'window: change rows'                 11 @($script:UI.ChangeList.ItemsSource).Count
Assert-True 'preview: made-up games only'         (-not ($d.Games | Where-Object { $_.InstallDir -notlike 'X:\Games\*' -or $_.Launch -ne 'preview' }))
# layout by measured sizes (no drawing needed): the default size and the smallest allowed size
Update-HBGameList
foreach ($size in @(@(1280, 860), @(1120, 720))) {   # client area of the default and the smallest window
    $rootEl = $script:UI.Root
    $null = Set-HBCompact $size[1]
    $rootEl.Measure((New-Object Windows.Size $size[0], $size[1]))
    $rootEl.Arrange((New-Object Windows.Rect 0, 0, $size[0], $size[1]))
    $rootEl.UpdateLayout()
    $tag = "$($size[0])x$($size[1])"
    $c = $script:UI.Content
    Assert-True "layout $($tag): everything fits the height" ($c.DesiredSize.Height -le $size[1] + 0.5)
    Assert-True "layout $($tag): radar port is big enough" ($script:UI.Port.ActualWidth -ge 440 -and $script:UI.Port.ActualHeight -ge 300)
    Assert-True "layout $($tag): page panel keeps room for rows" ($script:UI.PagePanel.ActualHeight -ge 150)
    Assert-True "layout $($tag): session panel as tall as the page" ([Math]::Abs($script:UI.SessionPanel.ActualHeight - $script:UI.PagePanel.ActualHeight) -lt 1)
    $btnRow = $script:UI.BoostBtn.TranslatePoint((New-Object Windows.Point 0, 0), $script:UI.RescanBtn)
    Assert-True "layout $($tag): the 4 buttons stay on one line" ([Math]::Abs($btnRow.Y) -lt 6)
    $hdr = $script:UI.Header
    Assert-True "layout $($tag): header is one line" ($hdr.ActualHeight -le 70)
    $dial = Get-HBDial 0 0 $script:UI.Port.ActualWidth $script:UI.Port.ActualHeight
    Assert-True "layout $($tag): dial labels fit in the port" ($dial.R * 1.3 * 2 -le $script:UI.Port.ActualHeight)
    Write-Host ("      {0}: port {1:N0}x{2:N0}, page {3:N0}x{4:N0}, dial R {5:N0}" -f $tag, $script:UI.Port.ActualWidth, $script:UI.Port.ActualHeight, $script:UI.PagePanel.ActualWidth, $script:UI.PagePanel.ActualHeight, $dial.R)
}
$script:HB.Pending = (Get-HBPreviewData 'leftover').Pending; $script:HB.Preview = $false
Update-HBView
Assert-True 'window: RESTORE NOW on when pending' ($script:UI.RestoreBtn.IsEnabled)
Assert-Eq   'window: state chip says pending'     'RESTORE PENDING' $script:UI.Bank2State.Text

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
