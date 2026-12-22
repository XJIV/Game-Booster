# =============================================================================
# The living picture: a big moving picture made only of letters.
#
# Windows draws it on the graphics card with two small shaders that lie next to
# this file. Read them in scene.hlsl and letters.hlsl; the .cso files are the
# same two files, compiled. PowerShell only sets a few numbers per frame.
# Nothing here reads or changes anything on the PC.
#
# Load WPF (PresentationFramework, PresentationCore, WindowsBase) before this file.
# Keep this file ASCII only.
# =============================================================================

class PictureScene : System.Windows.Media.Effects.ShaderEffect { }
class PictureLetters : System.Windows.Media.Effects.ShaderEffect { }

$script:PictureRamp = ' .'':;!i|l1I$%#@'

function Invoke-PictureHidden {
    # ShaderEffect keeps these methods for its child classes only. PowerShell reaches them this way.
    param($On, [string]$Name, [object[]]$With)
    $f = [Reflection.BindingFlags]'Instance,Static,NonPublic,Public,FlattenHierarchy'
    $m = [System.Windows.Media.Effects.ShaderEffect].GetMethods($f) | Where-Object { $_.Name -eq $Name -and $_.GetParameters().Count -eq $With.Count } | Select-Object -First 1
    , $m.Invoke($On, $With)
}

function Get-PictureProperties {
    # The numbers (c0..c4) and images (s0..s2) of each shader. A property can be registered only once.
    if ($global:PictureDP) { return $global:PictureDP }
    $dp = @{}
    $p4 = [System.Windows.Media.Media3D.Point4D]
    foreach ($k in @{ T = [PictureScene]; N = 5; S = @('Noise') }, @{ T = [PictureLetters]; N = 1; S = @('Dots', 'Atlas') }) {
        $t = $k.T.Name
        for ($i = 0; $i -lt $k.N; $i++) {
            $cb = Invoke-PictureHidden $null 'PixelShaderConstantCallback' @([int]$i)
            $meta = New-Object System.Windows.UIPropertyMetadata ([System.Windows.Media.Media3D.Point4D]::new(0, 0, 0, 0)), $cb
            $dp["$t.C$i"] = [System.Windows.DependencyProperty]::Register("C$i", $p4, $k.T, $meta)
        }
        $s = 0
        foreach ($name in @('Input') + $k.S) {
            $dp["$t.$name"] = Invoke-PictureHidden $null 'RegisterPixelShaderSamplerProperty' @($name, $k.T, [int]$s, [System.Windows.Media.Effects.SamplingMode]$(if ($name -eq 'Noise') { 'Bilinear' } else { 'NearestNeighbor' }))
            $s++
        }
    }
    $global:PictureDP = $dp
    $dp
}

function New-PictureEffect {
    param([type]$Type, [string]$File, [int]$Numbers)
    $ps = New-Object System.Windows.Media.Effects.PixelShader
    $ps.SetStreamSource([IO.MemoryStream]::new([IO.File]::ReadAllBytes($File)))
    $fx = $Type::new()
    $flags = [Reflection.BindingFlags]'Instance,NonPublic'
    [System.Windows.Media.Effects.ShaderEffect].GetProperty('PixelShader', $flags).SetValue($fx, $ps)
    $dp = Get-PictureProperties
    foreach ($k in $dp.Keys) { if ($k.StartsWith($Type.Name + '.')) { [void](Invoke-PictureHidden $fx 'UpdateShaderValue' @($dp[$k])) } }
    $fx
}

function Get-PictureNoise {
    # 256 x 256 random dots with a repeated edge. Red = the dot, green = the dot 37 right and 17 down.
    $r = New-Object Random 4711
    $v = New-Object 'byte[]' 65536; $r.NextBytes($v)
    $px = New-Object 'byte[]' (258 * 258 * 4)
    $xs = [int[]](@(255) + (0..255) + @(0)); $shift = [int[]](0..255 | ForEach-Object { ($_ + 37) % 256 })
    for ($y = 0; $y -lt 258; $y++) {
        $yy = ($y + 255) % 256; $y2 = (($yy + 17) % 256) * 256; $y1 = $yy * 256; $o = $y * 1032
        foreach ($xx in $xs) { $px[$o + 2] = $v[$y1 + $xx]; $px[$o + 1] = $v[$y2 + $shift[$xx]]; $o += 4 }
    }
    $b = [System.Windows.Media.Imaging.BitmapSource]::Create(258, 258, 96, 96, [System.Windows.Media.PixelFormats]::Bgr32, $null, $px, 1032)
    $b.Freeze(); $b
}

function Get-PictureAtlas {
    param([int]$W, [int]$H, [string]$FontFile)
    $gt = [System.Windows.Media.GlyphTypeface]::new([Uri]$FontFile)
    $dv = New-Object System.Windows.Media.DrawingVisual
    $dc = $dv.RenderOpen(); $size = $H * 1.05
    for ($i = 1; $i -lt 15; $i++) {
        $g = $gt.CharacterToGlyphMap[[int]$script:PictureRamp[$i]]; $adv = $gt.AdvanceWidths[$g] * $size
        $run = [System.Windows.Media.GlyphRun]::new($gt, 0, $false, $size, [uint16[]]@($g), [System.Windows.Point]::new($i * $W + ($W - $adv) / 2, $H * 0.84), [double[]]@($adv), $null, $null, $null, $null, $null, $null)
        $dc.PushClip([System.Windows.Media.RectangleGeometry]::new([System.Windows.Rect]::new($i * $W, 0, $W, $H)))
        $dc.DrawGlyphRun([System.Windows.Media.Brushes]::White, $run)
        $dc.DrawGlyphRun([System.Windows.Media.Brushes]::White, $run)      # twice = a little bolder
        $dc.Pop()
    }
    $dc.Close()
    $b = [System.Windows.Media.Imaging.RenderTargetBitmap]::new($W * 15, $H, 96, 96, [System.Windows.Media.PixelFormats]::Pbgra32)
    $b.Render($dv); $b.Freeze(); $b
}

function New-PictureImage {
    # An image the shader gets dot for dot. (A plain ImageBrush is first resized to the size of the picture.)
    param($Bitmap, [int]$W, [int]$H)
    $i = New-Object System.Windows.Controls.Image
    $i.Source = $Bitmap; $i.Width = $W; $i.Height = $H; $i.Stretch = 'Fill'
    [System.Windows.Media.RenderOptions]::SetBitmapScalingMode($i, 'NearestNeighbor')
    $i.Measure([System.Windows.Size]::new($W, $H)); $i.Arrange([System.Windows.Rect]::new(0, 0, $W, $H))
    $b = [System.Windows.Media.BitmapCacheBrush]::new($i)
    $b.BitmapCache = [System.Windows.Media.BitmapCache]::new(1.0)
    $b
}

function Test-PictureSupported {
    # No graphics card help (some remote desktops and virtual machines): the window shows words only.
    (([System.Windows.Media.RenderCapability]::Tier -shr 16) -ge 1) -and [System.Windows.Media.RenderCapability]::IsPixelShaderVersionSupported(3, 0)
}

function New-Picture {
    <# Puts the picture in a Grid. Goal = the numbers it moves to: Bad, A, B, C (0 to 1).
       Pose = a script block: takes the picture, returns yaw and pitch. #>
    param([Parameter(Mandatory)]$Panel, [Parameter(Mandatory)][string]$Folder, [Parameter(Mandatory)][scriptblock]$Pose, [hashtable]$Speeds = @{})
    $p = @{
        Panel = $Panel; Folder = $Folder; Pose = $Pose; Ok = $false; Error = $null
        Goal = @{ Bad = 0.0; A = 0.0; B = 0.0; C = 0.0 }; Now = @{ Bad = 0.0; A = 0.0; B = 0.0; C = 0.0 }
        Speeds = @{ Bad = 5.0; A = 1.7; B = 4.0; C = 3.0 }; T = 0.0; Spin = 0.0; SpinSpeed = 0.0
        LookX = 0.0; LookY = 0.0; GazeX = 0.0; GazeY = 0.0; NextLook = 0.0; Blink = 0.0; NextBlink = 2.0; MouseAt = -9.0
        Mouse = $null; Rng = (New-Object Random); Clock = [Diagnostics.Stopwatch]::new(); Fps = 0; MidX = 0.5; Tag = $null; Frames = 0
    }
    foreach ($k in $Speeds.Keys) { $p.Speeds[$k] = [double]$Speeds[$k] }
    if (-not (Test-PictureSupported)) { $p.Error = 'No graphics card help here: the picture is off.'; return $p }
    try {
        $dp = Get-PictureProperties
        $p.Scene = New-PictureEffect ([PictureScene]) (Join-Path $Folder 'scene.cso') 5
        $p.Letters = New-PictureEffect ([PictureLetters]) (Join-Path $Folder 'letters.cso') 1
        $p.Scene.SetValue($dp['PictureScene.Noise'], (New-PictureImage (Get-PictureNoise) 258 258))
        $p.Small = New-Object System.Windows.Shapes.Rectangle
        $p.Small.Fill = [System.Windows.Media.Brushes]::Black; $p.Small.Effect = $p.Scene
        $p.Small.HorizontalAlignment = 'Left'; $p.Small.VerticalAlignment = 'Top'
        $p.Holder = New-Object System.Windows.Controls.Canvas
        [void]$p.Holder.Children.Add($p.Small)
        $p.Cache = [System.Windows.Media.BitmapCacheBrush]::new($p.Holder)
        $p.Cache.BitmapCache = [System.Windows.Media.BitmapCache]::new(1.0)
        $p.Letters.SetValue($dp['PictureLetters.Dots'], $p.Cache)
        $p.Big = New-Object System.Windows.Shapes.Rectangle
        $p.Big.Fill = [System.Windows.Media.Brushes]::Black; $p.Big.Effect = $p.Letters; $p.Big.IsHitTestVisible = $false
        [void]$Panel.Children.Insert(0, $p.Big)
        $p.Ok = $true
        Set-PictureSize $p
    } catch { $p.Error = "The picture could not start: $($_.Exception.Message)"; $p.Ok = $false }
    $p
}

function Set-PictureSize {
    param($P)
    if (-not $P.Ok) { return }
    $w = $P.Panel.ActualWidth; $h = $P.Panel.ActualHeight
    if ($w -lt 20 -or $h -lt 20) { return }
    $src = [System.Windows.PresentationSource]::FromVisual($P.Panel)
    $dpi = if ($src) { $src.CompositionTarget.TransformToDevice.M11 } else { 1.0 }
    $aw = [int][Math]::Max(4, [Math]::Round(5 * $dpi)); $ah = [int][Math]::Max(6, [Math]::Round(8 * $dpi))
    $cols = [Math]::Ceiling($w * $dpi / $aw); $rows = [Math]::Ceiling($h * $dpi / $ah)
    $P.W = $w; $P.H = $h; $P.Cols = $cols; $P.Rows = $rows; $P.CellW = $aw / $dpi; $P.CellH = $ah / $dpi
    $P.Small.Width = $cols; $P.Small.Height = $rows
    $P.Holder.Width = $cols; $P.Holder.Height = $rows
    $P.Holder.Measure([System.Windows.Size]::new($cols, $rows)); $P.Holder.Arrange([System.Windows.Rect]::new(0, 0, $cols, $rows)); $P.Holder.UpdateLayout()
    $dp = Get-PictureProperties
    if ($P.AtlasKey -ne "$aw,$ah") {
        $b = New-PictureImage (Get-PictureAtlas $aw $ah (Join-Path $P.Folder 'fonts\IBMPlexMono-Medium.ttf')) ($aw * 15) $ah
        $P.Letters.SetValue($dp['PictureLetters.Atlas'], $b); $P.AtlasKey = "$aw,$ah"
    }
    $P.Letters.SetValue($dp['PictureLetters.C0'], [System.Windows.Media.Media3D.Point4D]::new($cols, $rows, $w * $dpi / $aw, $h * $dpi / $ah))
    $P.Scene.SetValue($dp['PictureScene.C0'], [System.Windows.Media.Media3D.Point4D]::new($cols, $rows, $P.CellW, $P.CellH))
    $P.Unit = [Math]::Min($w * 0.44, $h * 0.46)
}

function Step-Picture {
    # One frame. Dt = seconds since the last one. Snap = jump to the goal (still picture).
    param($P, [double]$Dt, [switch]$Snap)
    if (-not $P.Ok -or -not $P.Unit) { return }
    $P.T += $Dt; $P.Frames++
    $n = $P.Now; $g = $P.Goal
    foreach ($k in 'Bad', 'A', 'B', 'C') {
        if ($Snap) { $n[$k] = $g[$k] } else { $n[$k] += ($g[$k] - $n[$k]) * (1 - [Math]::Exp(-$Dt * $P.Speeds[$k])) }
    }
    if ($P.Mouse -and $P.T - $P.MouseAt -lt 4) {
        $P.LookX = ($P.Mouse.X - $P.W * $P.MidX) / $P.W * 1.8; $P.LookY = -($P.Mouse.Y - $P.H * 0.5) / $P.H * 1.1
    } elseif ($P.T -gt $P.NextLook) {
        $P.NextLook = $P.T + 1 + $P.Rng.NextDouble() * 2.5
        $P.LookX = ($P.Rng.NextDouble() * 2 - 1) * 0.7; $P.LookY = ($P.Rng.NextDouble() * 2 - 1) * 0.35
    }
    $lx = [Math]::Max(-0.9, [Math]::Min(0.9, $P.LookX)); $ly = [Math]::Max(-0.6, [Math]::Min(0.6, $P.LookY))
    $k = 1 - [Math]::Exp(-$Dt * 3.5); $P.GazeX += ($lx - $P.GazeX) * $k; $P.GazeY += ($ly - $P.GazeY) * $k
    $P.Spin = ($P.Spin + $Dt * $P.SpinSpeed) % ([Math]::PI * 200)
    if ($P.T -gt $P.NextBlink) { $P.NextBlink = $P.T + 2 + $P.Rng.NextDouble() * 4; $P.Blink = 1.0 }
    $P.Blink = [Math]::Max(0.0, $P.Blink - $Dt * 5)
    $pose = & $P.Pose $P
    $s = $P.Scene; $q = [System.Windows.Media.Media3D.Point4D]
    if (-not $P.Dp) { $dp = Get-PictureProperties; $P.Dp = @($dp['PictureScene.C1'], $dp['PictureScene.C2'], $dp['PictureScene.C3'], $dp['PictureScene.C4']) }
    $c1, $c2, $c3, $c4 = $P.Dp
    $s.SetValue($c1, $q::new($P.W * $P.MidX, $P.H * 0.5, $P.Unit, $P.T % 3600))
    $s.SetValue($c2, $q::new($n.Bad, $n.A, $n.B, $n.C))
    $s.SetValue($c3, $q::new($lx, $ly, [Math]::Cos($pose[0]), [Math]::Sin($pose[0])))
    $s.SetValue($c4, $q::new([Math]::Cos($pose[1]), [Math]::Sin($pose[1]), [Math]::Sin($P.Blink * [Math]::PI), $P.Spin))
}
