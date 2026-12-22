# Renders pictures of the HIGH window into docs\screenshots\booster-high-*.png. Run:
#   powershell -NoProfile -ExecutionPolicy Bypass -File tests\Render-HighScreenshots.ps1
# Preview mode only (a made-up PC, BOOST switched off): nothing on this PC is read or changed.
# Each window opens for about 3 seconds, saves its picture and closes itself.
# The PC must be unlocked: on a locked screen Windows draws nothing and the pictures come out empty.
# Empty pictures are deleted and reported.
$root = Resolve-Path (Join-Path $PSScriptRoot '..')
$high = Join-Path $root 'GameBooster-HIGH.ps1'
$out = Join-Path $root 'docs\screenshots'
if (-not (Test-Path -LiteralPath $out)) { New-Item -ItemType Directory -Path $out -Force | Out-Null }
Add-Type -AssemblyName PresentationCore

$shots = @(
    @{ Name = 'games';      Args = @('-Scenario', 'clean', '-Tab', 'GAMES', '-Motion', 'LIVE') },
    @{ Name = 'changes';    Args = @('-Scenario', 'session', '-Tab', 'CHANGES', '-Motion', 'LIVE') },
    @{ Name = 'debloat';    Args = @('-Scenario', 'clean', '-Tab', 'DEBLOAT', '-Motion', 'LIVE') },
    @{ Name = 'restore';    Args = @('-Scenario', 'leftover', '-Tab', 'RESTORE', '-Motion', 'LIVE') },
    @{ Name = 'done';       Args = @('-Scenario', 'done', '-Tab', 'CHANGES', '-Motion', 'LIVE') },
    @{ Name = 'motion-off'; Args = @('-Scenario', 'clean', '-Tab', 'GAMES', '-Motion', 'OFF') }
)

function Test-Blank([string]$Path) {
    $dec = [Windows.Media.Imaging.BitmapDecoder]::Create([Uri]$Path, 'None', 'OnLoad')
    $f = $dec.Frames[0]
    $stride = $f.PixelWidth * 4
    $px = New-Object byte[] ($stride * $f.PixelHeight)
    $f.CopyPixels($px, $stride, 0)
    for ($i = 3; $i -lt $px.Length; $i += 4 * 997) { if ($px[$i]) { return $false } }
    $true
}

$bad = 0
foreach ($s in $shots) {
    $file = Join-Path $out "booster-high-$($s.Name).png"
    $argText = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$high`"", '-Preview', '-Shot', "`"$file`"") + $s.Args
    $p = Start-Process -FilePath (Join-Path $PSHOME 'powershell.exe') -ArgumentList ($argText -join ' ') -PassThru -Wait
    if (-not (Test-Path -LiteralPath $file)) { Write-Host "MISSING  $file"; $bad++; continue }
    if (Test-Blank $file) { Remove-Item -LiteralPath $file -Force; Write-Host "EMPTY    $file (deleted - is the PC locked?)"; $bad++ }
    else { Write-Host "OK       $file" }
}
if ($bad) { exit 1 }
