# =============================================================================
# The look of the HIGH windows: colours, fonts, buttons, boxes, and the clock
# that moves the picture. Only looks: nothing here changes anything on the PC.
#
# Load WPF and Picture.ps1 before this file. Keep this file ASCII only.
# =============================================================================

$script:LookColors = @{
    Bg = '#010302'; Ink = '#5fe6b0'; Soft = '#a9d9c4'; Dim = '#4fae8a'; Line = '#1c5a45'
    Green = '#4DA843'; Red = '#ff4a5c'; Hot = '#d6ffee'
}

# {TITLE}, {NAME} and {BODY} are filled in by New-LookWindow.
$script:LookXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="{TITLE}" Width="1280" Height="860" MinWidth="1040" MinHeight="680" WindowStartupLocation="CenterScreen"
        Background="#010302" Foreground="#a9d9c4" FontFamily="{DynamicResource Mono}" FontSize="14"
        UseLayoutRounding="True" SnapsToDevicePixels="True" TextOptions.TextFormattingMode="Display">
  <Window.Resources>
    <Style x:Key="Focus"><Setter Property="Control.Template"><Setter.Value><ControlTemplate><Border BorderBrush="#d6ffee" BorderThickness="2" Margin="-3"/></ControlTemplate></Setter.Value></Setter></Style>
    <Style TargetType="Button">
      <Setter Property="Foreground" Value="#5fe6b0"/><Setter Property="Background" Value="#031009"/><Setter Property="BorderBrush" Value="#1c5a45"/>
      <Setter Property="FontSize" Value="14"/><Setter Property="FontWeight" Value="Medium"/><Setter Property="Padding" Value="13,0"/><Setter Property="MinHeight" Value="38"/>
      <Setter Property="Margin" Value="0,0,8,8"/><Setter Property="Cursor" Value="Hand"/><Setter Property="FocusVisualStyle" Value="{StaticResource Focus}"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button">
        <Border x:Name="b" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="1" Padding="{TemplateBinding Padding}">
          <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/></Border>
        <ControlTemplate.Triggers>
          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="BorderBrush" Value="#5fe6b0"/></Trigger>
          <Trigger Property="IsPressed" Value="True"><Setter TargetName="b" Property="BorderBrush" Value="#d6ffee"/></Trigger>
          <Trigger Property="IsEnabled" Value="False"><Setter TargetName="b" Property="Opacity" Value="0.42"/><Setter Property="Cursor" Value="Arrow"/></Trigger>
        </ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style x:Key="Main" TargetType="Button" BasedOn="{StaticResource {x:Type Button}}">
      <Setter Property="Background" Value="#5fe6b0"/><Setter Property="BorderBrush" Value="#5fe6b0"/><Setter Property="Foreground" Value="#02110b"/><Setter Property="Padding" Value="20,0"/>
    </Style>
    <Style x:Key="Tab" TargetType="RadioButton">
      <Setter Property="Foreground" Value="#5fe6b0"/><Setter Property="FontSize" Value="14"/><Setter Property="FontWeight" Value="Medium"/><Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Margin" Value="8,0,0,8"/><Setter Property="FocusVisualStyle" Value="{StaticResource Focus}"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="RadioButton">
        <Border x:Name="b" Background="Transparent" BorderBrush="Transparent" BorderThickness="0,0,0,2" MinHeight="38" Padding="8,0">
          <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/></Border>
        <ControlTemplate.Triggers>
          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="#06241a"/></Trigger>
          <Trigger Property="IsChecked" Value="True"><Setter TargetName="b" Property="BorderBrush" Value="#5fe6b0"/><Setter Property="Foreground" Value="#d6ffee"/></Trigger>
        </ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style TargetType="CheckBox">
      <Setter Property="Foreground" Value="#a9d9c4"/><Setter Property="Cursor" Value="Hand"/><Setter Property="FocusVisualStyle" Value="{StaticResource Focus}"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="CheckBox">
        <StackPanel Orientation="Horizontal" Background="Transparent">
          <Border x:Name="b" Width="18" Height="18" BorderBrush="#4fae8a" BorderThickness="1" Background="#031009" VerticalAlignment="Center"><Rectangle x:Name="m" Fill="#5fe6b0" Margin="3" Visibility="Hidden"/></Border>
          <ContentPresenter Margin="8,0,0,0" VerticalAlignment="Center"/></StackPanel>
        <ControlTemplate.Triggers>
          <Trigger Property="IsChecked" Value="True"><Setter TargetName="m" Property="Visibility" Value="Visible"/></Trigger>
          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="BorderBrush" Value="#d6ffee"/></Trigger>
          <Trigger Property="IsEnabled" Value="False"><Setter Property="Opacity" Value="0.4"/></Trigger>
        </ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style TargetType="ScrollBar">
      <Setter Property="Width" Value="9"/><Setter Property="MinWidth" Value="9"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ScrollBar">
        <Border Background="#020806"><Track x:Name="PART_Track" IsDirectionReversed="True"><Track.Thumb><Thumb><Thumb.Template><ControlTemplate TargetType="Thumb"><Border Background="#1c5a45"/></ControlTemplate></Thumb.Template></Thumb></Track.Thumb></Track></Border>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style x:Key="BoxItem" TargetType="ListBoxItem">
      <Setter Property="AutomationProperties.Name" Value="{Binding Say}"/><Setter Property="Foreground" Value="#5fe6b0"/><Setter Property="Cursor" Value="Hand"/>
      <Setter Property="HorizontalContentAlignment" Value="Stretch"/><Setter Property="FocusVisualStyle" Value="{StaticResource Focus}"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ListBoxItem">
        <Border x:Name="b" Background="#031009" BorderBrush="#1c5a45" BorderThickness="1" Margin="0,0,6,6" Padding="10,0" MinHeight="38">
          <DockPanel LastChildFill="True" VerticalAlignment="Center">
            <TextBlock x:Name="v" DockPanel.Dock="Right" Text="{Binding Value}" FontWeight="SemiBold" Margin="10,2,0,2" MaxWidth="172" TextAlignment="Right" TextWrapping="Wrap" VerticalAlignment="Center"/>
            <TextBlock Text="{Binding Key}" TextWrapping="Wrap" Margin="0,2,0,2" VerticalAlignment="Center"/>
          </DockPanel></Border>
        <ControlTemplate.Triggers>
          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="BorderBrush" Value="#5fe6b0"/></Trigger>
          <DataTrigger Binding="{Binding Quiet}" Value="True"><Setter TargetName="v" Property="Foreground" Value="#4fae8a"/></DataTrigger>
          <DataTrigger Binding="{Binding Alert}" Value="True"><Setter TargetName="b" Property="BorderBrush" Value="#ff4a5c"/><Setter TargetName="v" Property="Foreground" Value="#ff4a5c"/></DataTrigger>
          <Trigger Property="IsSelected" Value="True"><Setter TargetName="b" Property="Background" Value="#0a3a2a"/><Setter TargetName="b" Property="BorderBrush" Value="#d6ffee"/></Trigger>
        </ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style x:Key="Boxes" TargetType="ListBox">
      <Setter Property="Background" Value="Transparent"/><Setter Property="BorderThickness" Value="0"/><Setter Property="Padding" Value="0"/>
      <Setter Property="ItemContainerStyle" Value="{StaticResource BoxItem}"/><Setter Property="ScrollViewer.HorizontalScrollBarVisibility" Value="Disabled"/>
      <Setter Property="ScrollViewer.CanContentScroll" Value="False"/><Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="ItemsPanel"><Setter.Value><ItemsPanelTemplate><WrapPanel ItemWidth="{Binding Tag, RelativeSource={RelativeSource AncestorType=ListBox}}" VerticalAlignment="Top"/></ItemsPanelTemplate></Setter.Value></Setter>
    </Style>
  </Window.Resources>
  <Border BorderBrush="#1c5a45" BorderThickness="1" Padding="2"><Border BorderBrush="#1c5a45" BorderThickness="1">
    <Grid x:Name="Root">
      <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
      <Border BorderBrush="#1c5a45" BorderThickness="0,0,0,1" Padding="16,6,16,6">
        <DockPanel>
          <Button x:Name="MotionBtn" DockPanel.Dock="Right" Content="MOTION: LIVE" Margin="0"/>
          <Border x:Name="ModeChip" DockPanel.Dock="Right" BorderBrush="#1c5a45" BorderThickness="1" Padding="10,0" Height="38" Margin="0,0,8,0" Visibility="Collapsed"><TextBlock x:Name="ModeText" VerticalAlignment="Center" Foreground="#4fae8a"/></Border>
          <TextBlock Text="{NAME}" FontFamily="{DynamicResource Big}" FontSize="40" Foreground="#4DA843" VerticalAlignment="Center" Margin="0,-3,20,0"/>
          <TextBlock x:Name="HeadLine" Foreground="#4fae8a" VerticalAlignment="Center" TextTrimming="CharacterEllipsis"/>
        </DockPanel>
      </Border>
      <Grid x:Name="Stage" Grid.Row="1" MinHeight="200" ClipToBounds="True" Background="#010302">
        <Border HorizontalAlignment="Left" VerticalAlignment="Bottom" Margin="18,0,0,12" Padding="10,2,12,8" Background="#CC010302" MaxWidth="470" IsHitTestVisible="False">
          <StackPanel>
            <TextBlock x:Name="SayBig" FontFamily="{DynamicResource Big}" FontSize="44" LineHeight="42" LineStackingStrategy="BlockLineHeight" Foreground="#5fe6b0" TextWrapping="Wrap" AutomationProperties.LiveSetting="Polite"/>
            <TextBlock x:Name="SaySmall" FontSize="15" TextWrapping="Wrap" Margin="0,4,0,0"/>
          </StackPanel>
        </Border>
      </Grid>
      <Border Grid.Row="2" BorderBrush="#1c5a45" BorderThickness="0,1,0,0" Padding="16,12,10,8" Background="#020806">
{BODY}
      </Border>
    </Grid>
  </Border></Border>
</Window>
'@

# The box on the right that explains things. Used by all three tools.
$script:LookTell = @'
<Border x:Name="TellBox" BorderBrush="#1c5a45" BorderThickness="1" Padding="14,9" Margin="8,0,6,6">
  <ScrollViewer VerticalScrollBarVisibility="Auto" Focusable="False"><StackPanel>
    <TextBlock x:Name="TellHead" FontFamily="{DynamicResource Big}" FontSize="26" Foreground="#5fe6b0" TextWrapping="Wrap"/>
    <TextBlock x:Name="TellText" TextWrapping="Wrap" Margin="0,3,0,0"/>
  </StackPanel></ScrollViewer>
</Border>
'@

function New-LookWindow {
    # Builds the window. Returns a table with the window and every named part.
    param([Parameter(Mandatory)][string]$Folder, [Parameter(Mandatory)][string]$Title, [Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][string]$Body)
    $text = $script:LookXaml.Replace('{BODY}', $Body.Replace('{TELL}', $script:LookTell)).Replace('{TITLE}', $Title).Replace('{NAME}', $Name)
    $xml = [xml]$text
    # The fonts lie next to this file. If they are missing, Windows' own Consolas is used.
    $base = [Uri]((Join-Path $Folder 'fonts') + '\')
    $win = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $xml))
    $win.Resources['Mono'] = [Windows.Media.FontFamily]::new($base, './#IBM Plex Mono, Consolas')
    $win.Resources['Big'] = [Windows.Media.FontFamily]::new($base, './#VT323, Consolas')
    $ui = @{ Window = $win }
    foreach ($n in $xml.SelectNodes('//@*[local-name()="Name"]')) {
        if ($n.Prefix -eq 'x' -and $win.FindName($n.Value)) { $ui[$n.Value] = $win.FindName($n.Value) }
    }
    if ($ui.Boxes) {                                       # three boxes next to each other
        $ui.Boxes.Tag = 280.0
        $ui.Boxes.Add_SizeChanged({ param($s, $e) $s.Tag = [Math]::Max(120.0, [Math]::Floor(($s.ActualWidth - 11) / 3)) })
    }
    $wa = [Windows.SystemParameters]::WorkArea
    $win.Height = [Math]::Max($win.MinHeight, [Math]::Min($win.Height, $wa.Height - 10))
    $win.Width = [Math]::Max($win.MinWidth, [Math]::Min($win.Width, $wa.Width - 10))
    $ui
}

function Get-LookBrush([string]$Color) {
    if (-not $script:LookBrushes) { $script:LookBrushes = @{} }
    if (-not $script:LookBrushes[$Color]) {
        $b = [Windows.Media.SolidColorBrush]::new([Windows.Media.ColorConverter]::ConvertFromString($Color)); $b.Freeze()
        $script:LookBrushes[$Color] = $b
    }
    $script:LookBrushes[$Color]
}

function New-LookBox([string]$Key, [string]$Value, [string]$Text = '', [bool]$Alert = $false, [bool]$Quiet = $false, $Tag = $null) {
    [pscustomobject]@{ Key = $Key; Value = $Value; Text = $Text; Alert = $Alert; Quiet = ($Quiet -and -not $Alert); Say = "$Key, $Value"; Tag = $Tag }
}

function Set-LookSay($Ui, [string]$Big, [string]$Small, [bool]$Bad = $false) {
    if ($Ui.SayBig.Text -ne $Big) { $Ui.SayBig.Text = $Big }
    if ($Ui.SaySmall.Text -ne $Small) { $Ui.SaySmall.Text = $Small }
    $Ui.SayBig.Foreground = Get-LookBrush $(if ($Bad) { $script:LookColors.Red } else { $script:LookColors.Ink })
}

function Set-LookTell($Ui, [string]$Head, [string]$Text) { $Ui.TellHead.Text = $Head; $Ui.TellText.Text = $Text }

# ---- the clock of the picture ------------------------------------------------------
# The picture goes to sleep 20 seconds after you go to another program (or a game): then it costs
# nothing. It wakes up when you come back, or for 3 seconds when there is news to show.
$script:LookSleepAfter = 20.0

function Start-LookPicture {
    param([Parameter(Mandatory)]$Ui, [Parameter(Mandatory)][string]$Folder, [Parameter(Mandatory)][scriptblock]$Pose, [hashtable]$Speeds = @{})
    $p = New-Picture -Panel $Ui.Stage -Folder $Folder -Pose $Pose -Speeds $Speeds
    $l = @{
        Pic = $p; Ui = $Ui; Run = $false; Speed = 1.0; Fps = 24; Asleep = $false; Away = 0.0; Slow = $false
        Timer = (New-Object Windows.Threading.DispatcherTimer ([Windows.Threading.DispatcherPriority]::Background)); Size = (New-Object Windows.Threading.DispatcherTimer)
    }
    $script:Look = $l
    $l.Timer.Add_Tick({ Step-Look })
    $l.Size.Interval = [TimeSpan]::FromMilliseconds(120)
    $l.Size.Add_Tick({ $l = $script:Look; $l.Size.Stop(); Set-LookMiddle; Set-PictureSize $l.Pic; if (-not $l.Timer.IsEnabled) { Update-LookStill } })
    $Ui.Stage.Add_SizeChanged({ $l = $script:Look; $l.Size.Stop(); $l.Size.Start() })
    $Ui.Window.Add_Activated({ Resume-Look })
    # News can come while the window is minimized: draw it when the window is back.
    $Ui.Window.Add_StateChanged({ $l = $script:Look; if (-not $l.Timer.IsEnabled -and $l.Ui.Window.WindowState -ne 'Minimized') { Update-LookStill } })
    $Ui.Window.Add_Closed({ $script:Look.Timer.Stop(); $script:Look.Size.Stop() })
    Set-LookMiddle
    $l
}

function Step-Look {
    $l = $script:Look; $p = $l.Pic
    $dt = $p.Clock.Elapsed.TotalSeconds; $p.Clock.Restart()
    if ($l.Ui.Window.IsActive) {
        if ($l.Away -gt 0) { $l.Away = 0.0; Set-LookPace }
        $m = [Windows.Input.Mouse]::GetPosition($l.Ui.Stage)
        if (-not $p.Mouse -or $m -ne $p.Mouse) { $p.Mouse = $m; $p.MouseAt = $p.T }
    } else {
        $l.Away += $dt
        if (-not $l.Slow) { Set-LookPace }
        if ($l.Away -gt $script:LookSleepAfter) { $l.Timer.Stop(); $l.Asleep = $true; Update-LookStill; return }
    }
    Step-Picture $p ([Math]::Min(0.15, $dt) * $l.Speed)
}

function Set-LookPace {
    # Full speed in front, 10 frames per second behind another window.
    $l = $script:Look; $l.Slow = -not $l.Ui.Window.IsActive
    $fps = if ($l.Slow) { [Math]::Min(10, $l.Fps) } else { $l.Fps }
    $l.Timer.Interval = [TimeSpan]::FromMilliseconds([Math]::Floor(1000 / [Math]::Max(1, $fps)))
}

function Resume-Look([double]$Seconds = 0) {
    # Wakes a sleeping picture. Seconds: only for that long (0 = until you leave again).
    $l = $script:Look
    if (-not $l -or -not $l.Run -or -not $l.Asleep) { return }
    $l.Asleep = $false; $l.Away = $(if ($Seconds) { $script:LookSleepAfter - $Seconds } else { 0.0 })
    Set-LookPace; $l.Pic.Clock.Restart(); $l.Timer.Start()
}

function Set-LookMiddle { $l = $script:Look; $l.Pic.MidX = $(if ($l.Ui.Stage.ActualWidth -gt 900) { 0.57 } else { 0.5 }) }

function Set-LookMotion([bool]$Run, [double]$Speed = 1.0, [int]$Fps = 24) {
    $l = $script:Look
    if (-not $l) { return }
    $l.Speed = $Speed; $l.Fps = $Fps; $l.Run = $Run -and $l.Pic.Ok; $l.Asleep = $false; $l.Away = 0.0
    if ($l.Run) {
        Set-LookPace
        if (-not $l.Timer.IsEnabled) { $l.Pic.Clock.Restart(); $l.Timer.Start() }
    } else { $l.Timer.Stop(); Update-LookStill }
}

function Set-LookGoal([hashtable]$Goal) {
    # New state for the picture: it moves there, or jumps when motion is off.
    $l = $script:Look
    if (-not $l) { return }
    $new = $false
    foreach ($k in $Goal.Keys) { if ($l.Pic.Goal[$k] -ne [double]$Goal[$k]) { $l.Pic.Goal[$k] = [double]$Goal[$k]; $new = $true } }
    if (-not $new) { return }
    if (-not $l.Run) { Update-LookStill } elseif ($l.Asleep) { Resume-Look 3 }
}

function Update-LookStill {
    $l = $script:Look
    if ($l.Ui.Window.WindowState -eq 'Minimized') { return }
    $l.Pic.Blink = 0.0; $l.Pic.NextBlink = $l.Pic.T + 9
    Step-Picture $l.Pic 0.03 -Snap
}
