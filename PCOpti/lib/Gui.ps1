# WPF window for every PC-Opti feature. Long tasks run in a background runspace
# so the window stays responsive.

$script:ui = @{}

$script:Xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="PC-Opti" Height="760" Width="1120" MinHeight="560" MinWidth="860"
        WindowStartupLocation="CenterScreen" Background="#F6F7F9" FontFamily="Segoe UI" FontSize="13">
  <Window.Resources>
    <Style TargetType="Button">
      <Setter Property="Padding" Value="12,5"/><Setter Property="Margin" Value="0,0,8,0"/><Setter Property="MinWidth" Value="80"/>
    </Style>
    <Style TargetType="DataGrid">
      <Setter Property="AutoGenerateColumns" Value="True"/><Setter Property="IsReadOnly" Value="True"/>
      <Setter Property="HeadersVisibility" Value="Column"/><Setter Property="GridLinesVisibility" Value="Horizontal"/>
      <Setter Property="Background" Value="White"/><Setter Property="CanUserAddRows" Value="False"/>
      <Setter Property="SelectionMode" Value="Single"/><Setter Property="HorizontalGridLinesBrush" Value="#EEE"/>
    </Style>
    <Style TargetType="CheckBox"><Setter Property="VerticalAlignment" Value="Center"/><Setter Property="Margin" Value="0,0,14,0"/></Style>
    <Style TargetType="TextBlock" x:Key="Hint"><Setter Property="Foreground" Value="#666"/><Setter Property="TextWrapping" Value="Wrap"/><Setter Property="Margin" Value="0,0,0,8"/></Style>
  </Window.Resources>
  <DockPanel>
    <StatusBar DockPanel.Dock="Bottom" Background="#ECEEF2"><TextBlock x:Name="Status" Text="Ready"/></StatusBar>
    <Border DockPanel.Dock="Top" Background="#1F2937" Padding="14,8">
      <DockPanel>
        <Button x:Name="HwDetails" DockPanel.Dock="Right" Content="My PC details" Margin="8,0,0,0" MinWidth="100"/>
        <Button x:Name="AutoRun" DockPanel.Dock="Right" Content="Optimize everything" Margin="8,0,0,0" MinWidth="140" FontWeight="SemiBold" Background="#FCD34D"/>
        <StackPanel>
          <TextBlock x:Name="HwSummary" Foreground="White" FontWeight="SemiBold" TextWrapping="Wrap"/>
          <TextBlock x:Name="HwCompat" Foreground="#FCD34D" TextWrapping="Wrap" Margin="0,2,0,0"/>
        </StackPanel>
      </DockPanel>
    </Border>
    <TabControl x:Name="Tabs" Margin="8">

      <TabItem x:Name="MyPcTab" Header="  My PC  ">
        <DockPanel Margin="10">
          <TextBlock DockPanel.Dock="Top" Style="{StaticResource Hint}" Text="PC-Opti reads your hardware every time it starts. Features that don't apply to this PC are greyed out throughout the app, with the reason shown next to them. Optimize everything applies every fix PC-Opti can make by itself; what's left needs the BIOS or you."/>
          <StackPanel DockPanel.Dock="Top" Orientation="Horizontal" Margin="0,0,0,8">
            <Button x:Name="HwRefresh" Content="Detect again"/>
            <Button x:Name="BiosRestart" Content="Restart into BIOS"/>
          </StackPanel>
          <Grid>
            <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="*"/></Grid.RowDefinitions>
            <DataGrid x:Name="HwGrid" Margin="0,0,0,10" MaxHeight="180"/>
            <DataGrid x:Name="CompatGrid" Grid.Row="1" Margin="0,0,0,10"/>
            <DataGrid x:Name="AutoGrid" Grid.Row="2"/>
          </Grid>
        </DockPanel>
      </TabItem>

      <TabItem Header="  Health  ">
        <DockPanel Margin="10">
          <TextBlock DockPanel.Dock="Top" Style="{StaticResource Hint}" Text="Read-only checks for the problems that cost the most FPS. Nothing is changed."/>
          <StackPanel DockPanel.Dock="Top" Orientation="Horizontal" Margin="0,0,0,8">
            <Button x:Name="HealthRun" Content="Run health check"/>
            <CheckBox x:Name="HealthCpu" Content="Include 20-second CPU load test"/>
            <Button x:Name="HealthReport" Content="Save HTML report" IsEnabled="False"/>
          </StackPanel>
          <DataGrid x:Name="HealthGrid"/>
        </DockPanel>
      </TabItem>

      <TabItem Header="  Tweaks  ">
        <DockPanel Margin="10">
          <TextBlock DockPanel.Dock="Top" Style="{StaticResource Hint}" Text="Each tweak saves the original setting first. A restore point is made before the first change. Revert puts everything back."/>
          <StackPanel DockPanel.Dock="Top" Orientation="Horizontal" Margin="0,0,0,8">
            <Button x:Name="TweakRecommended" Content="Select recommended"/>
            <Button x:Name="TweakApply" Content="Apply selected"/>
            <Button x:Name="TweakRevert" Content="Revert selected"/>
            <Button x:Name="TweakRevertAll" Content="Revert everything"/>
            <CheckBox x:Name="TweakDry" Content="Dry run (preview only)"/>
            <Button x:Name="TweakTemp" Content="Clean temp files"/>
          </StackPanel>
          <Grid>
            <Grid.ColumnDefinitions><ColumnDefinition Width="430"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
            <Border BorderBrush="#DDD" BorderThickness="1" Background="White" Margin="0,0,10,0">
              <ScrollViewer VerticalScrollBarVisibility="Auto"><StackPanel x:Name="TweakList" Margin="10"/></ScrollViewer>
            </Border>
            <DataGrid x:Name="TweakGrid" Grid.Column="1"/>
          </Grid>
        </DockPanel>
      </TabItem>

      <TabItem Header="  Game profiles  ">
        <DockPanel Margin="10">
          <TextBlock DockPanel.Dock="Top" Style="{StaticResource Hint}" Text="While a profiled game runs, the watcher applies its settings and calms background apps that hog the CPU. Everything is restored when you quit."/>
          <Border DockPanel.Dock="Bottom" BorderBrush="#DDD" BorderThickness="1" Background="White" Padding="10" Margin="0,10,0,0">
            <StackPanel Orientation="Horizontal">
              <TextBlock x:Name="WatcherStatus" VerticalAlignment="Center" Width="430" TextWrapping="Wrap"/>
              <Button x:Name="WatcherInstall" Content="Start with Windows"/>
              <Button x:Name="WatcherRemove" Content="Stop and remove"/>
              <Button x:Name="ConfigExport" Content="Export setup"/>
              <Button x:Name="ConfigImport" Content="Import setup"/>
            </StackPanel>
          </Border>
          <Grid>
            <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="360"/></Grid.ColumnDefinitions>
            <DataGrid x:Name="ProfileGrid"/>
            <ScrollViewer Grid.Column="1" VerticalScrollBarVisibility="Auto">
            <StackPanel Margin="12,0,6,0">
              <TextBlock Text="Game name"/><TextBox x:Name="PName" Margin="0,2,0,8"/>
              <TextBlock Text="Game .exe"/>
              <DockPanel Margin="0,2,0,8"><Button x:Name="PBrowse" DockPanel.Dock="Right" Content="Browse" Margin="6,0,0,0" MinWidth="60"/><TextBox x:Name="PExe"/></DockPanel>
              <TextBlock Text="Game priority"/>
              <ComboBox x:Name="PPriority" Margin="0,2,0,8" SelectedIndex="1">
                <ComboBoxItem Content="Normal"/><ComboBoxItem Content="AboveNormal"/><ComboBoxItem Content="High"/>
              </ComboBox>
              <CheckBox x:Name="PGpu" Content="Use high-performance GPU" IsChecked="True" Margin="0,0,0,4"/>
              <TextBlock x:Name="PGpuNote" Foreground="#666" TextWrapping="Wrap" FontSize="12" Margin="20,0,0,4"/>
              <CheckBox x:Name="PPower" Content="Performance power plan while playing" IsChecked="True" Margin="0,0,0,4"/>
              <CheckBox x:Name="PCalm" Content="Calm background apps that hog the CPU" IsChecked="True" Margin="0,0,0,4"/>
              <TextBlock Text="Close these apps while playing (comma-separated, e.g. chrome, OneDrive)" TextWrapping="Wrap" Margin="0,6,0,0"/>
              <TextBox x:Name="PClose" Margin="0,2,0,4"/>
              <CheckBox x:Name="PRestart" Content="Reopen them afterwards" IsChecked="True" Margin="0,0,0,10"/>
              <TextBlock Text="CPU cores (Ryzen X3D with two core groups)" TextWrapping="Wrap"/>
              <ComboBox x:Name="PAffinity" Margin="0,2,0,4" SelectedIndex="0">
                <ComboBoxItem Content="Default"/><ComboBoxItem Content="CacheCcd"/><ComboBoxItem Content="FrequencyCcd"/>
              </ComboBox>
              <TextBlock x:Name="PAffinityNote" Foreground="#666" TextWrapping="Wrap" Margin="0,0,0,10" FontSize="12"/>
              <TextBlock Text="NVIDIA driver settings for this game" FontWeight="SemiBold"/>
              <TextBlock x:Name="PNvNote" Foreground="#666" TextWrapping="Wrap" FontSize="12"/>
              <StackPanel Orientation="Horizontal" Margin="0,4,0,4"><TextBlock Text="FPS cap (0 = off)" VerticalAlignment="Center" Margin="0,0,6,0"/><TextBox x:Name="PNvCap" Width="60" Text="0"/></StackPanel>
              <CheckBox x:Name="PNvLatency" Content="Low Latency Mode: On" Margin="0,0,0,4"/>
              <CheckBox x:Name="PNvPower" Content="Power: prefer maximum performance" Margin="0,0,0,10"/>
              <StackPanel Orientation="Horizontal" Margin="0,0,0,10"><Button x:Name="PSave" Content="Save profile"/><Button x:Name="PDelete" Content="Delete selected"/></StackPanel>
            </StackPanel>
            </ScrollViewer>
          </Grid>
        </DockPanel>
      </TabItem>

      <TabItem Header="  Benchmark  ">
        <DockPanel Margin="10">
          <TextBlock DockPanel.Dock="Top" Style="{StaticResource Hint}" Text="Start the game, click Record, then play the same scene each time. Label your first run 'baseline'. A/B test applies one tweak between two recordings and shows whether it helped. Turn on Record video to get a side-by-side before/after video with live FPS (select the after run, then Make before/after video)."/>
          <StackPanel DockPanel.Dock="Top" Orientation="Horizontal" Margin="0,0,0,8">
            <TextBlock Text="Game" VerticalAlignment="Center" Margin="0,0,6,0"/>
            <ComboBox x:Name="BProc" Width="180" IsEditable="True" Margin="0,0,6,0"/>
            <Button x:Name="BRefresh" Content="Refresh" MinWidth="60"/>
            <TextBlock Text="Seconds" VerticalAlignment="Center" Margin="4,0,6,0"/><TextBox x:Name="BSeconds" Width="50" Text="60" Margin="0,0,10,0" VerticalContentAlignment="Center"/>
            <TextBlock Text="Label" VerticalAlignment="Center" Margin="0,0,6,0"/><TextBox x:Name="BLabel" Width="110" Text="baseline" Margin="0,0,10,0" VerticalContentAlignment="Center"/>
            <CheckBox x:Name="BVideo" Content="Record video"/>
            <Button x:Name="BRun" Content="Record"/>
            <Button x:Name="BInstall" Content="Install PresentMon"/>
          </StackPanel>
          <StackPanel DockPanel.Dock="Top" Orientation="Horizontal" Margin="0,0,0,8">
            <TextBlock Text="A/B test tweak" VerticalAlignment="Center" Margin="0,0,6,0"/>
            <ComboBox x:Name="BTweak" Width="360" Margin="0,0,8,0"/>
            <Button x:Name="BAB" Content="Run A/B test"/>
            <Button x:Name="BCompare" Content="Make before/after video"/>
          </StackPanel>
          <DataGrid x:Name="BenchGrid"/>
        </DockPanel>
      </TabItem>

      <TabItem Header="  Network  ">
        <DockPanel Margin="10">
          <TextBlock DockPanel.Dock="Top" Style="{StaticResource Hint}" Text="Checks your connection type, ping, jitter and packet loss (to your router and the internet), and DNS speed. Takes about 30 seconds."/>
          <StackPanel DockPanel.Dock="Top" Orientation="Horizontal" Margin="0,0,0,8">
            <Button x:Name="NRun" Content="Run network check"/>
            <Button x:Name="NDns" Content="Switch to fastest DNS" IsEnabled="False"/>
            <Button x:Name="NUndo" Content="Restore original DNS"/>
          </StackPanel>
          <Grid>
            <Grid.RowDefinitions><RowDefinition Height="*"/><RowDefinition Height="180"/></Grid.RowDefinitions>
            <DataGrid x:Name="NetGrid"/>
            <DataGrid x:Name="PingGrid" Grid.Row="1" Margin="0,10,0,0"/>
          </Grid>
        </DockPanel>
      </TabItem>

      <TabItem Header="  Upscalers  ">
        <DockPanel Margin="10">
          <TextBlock DockPanel.Dock="Top" Style="{StaticResource Hint}" Text="Finds the DLSS, FSR and XeSS files in your games and swaps in the newest version found on your PC, or a file you downloaded. Newer versions often look sharper and ghost less. Only files signed by NVIDIA, AMD or Intel are used, originals are backed up, and games with anti-cheat are skipped."/>
          <StackPanel DockPanel.Dock="Top" Orientation="Horizontal" Margin="0,0,0,8">
            <Button x:Name="UScan" Content="Scan games"/>
            <Button x:Name="UUpdate" Content="Update selected"/>
            <Button x:Name="UUpdateAll" Content="Update all"/>
            <Button x:Name="UAdd" Content="Add a DLL file"/>
            <Button x:Name="URestore" Content="Restore selected"/>
          </StackPanel>
          <DataGrid x:Name="UGrid"/>
        </DockPanel>
      </TabItem>

      <TabItem x:Name="FgTab" Header="  Frame gen  ">
        <DockPanel Margin="10">
          <TextBlock DockPanel.Dock="Top" Style="{StaticResource Hint}" Text="The dlssg-to-fsr3 mod swaps DLSS Frame Generation for AMD FSR 3 frame generation, so RTX 20/30 cards get frame gen in games that support DLSS 3. It can raise FPS noticeably, with a bit more input lag and occasional visual glitches. Download the mod zip from Nexus Mods (free account), then install it here. Removal restores the original files."/>
          <TextBlock DockPanel.Dock="Top" Foreground="#B91C1C" FontWeight="SemiBold" TextWrapping="Wrap" Margin="0,0,0,8" Text="Never use it in online games with anti-cheat. A modified DLL can get your account banned. PC-Opti refuses games where it finds anti-cheat, but it can't detect every online game."/>
          <TextBlock x:Name="FgElig" DockPanel.Dock="Top" TextWrapping="Wrap" Margin="0,0,0,8"/>
          <StackPanel DockPanel.Dock="Top" Orientation="Horizontal" Margin="0,0,0,8">
            <Button x:Name="FgScan" Content="Find supported games"/>
            <Button x:Name="FgAdd" Content="Add game folder"/>
            <Button x:Name="FgDownload" Content="Open mod download page"/>
            <Button x:Name="FgInstall" Content="Install into selected game"/>
            <Button x:Name="FgRemove" Content="Remove from selected game"/>
          </StackPanel>
          <DataGrid x:Name="FgGrid"/>
        </DockPanel>
      </TabItem>

      <TabItem Header="  Fans  ">
        <DockPanel Margin="10">
          <TextBlock DockPanel.Dock="Top" Style="{StaticResource Hint}" Text="Learns what each fan does under load, then finds the quietest speeds that keep your CPU and GPU at your target temperatures. It takes 10-20 minutes and the fans will get loud while it tests. Temperatures are checked every 2 seconds: above the safety limit all fans go to 100% and the test stops. Fans always go back to automatic control afterwards. Everything it needs installs automatically. When it finishes, PC-Opti applies the new curves automatically, now and at every boot, with failsafes (100% near the temperature limit, BIOS takes over if sensors fail)."/>
          <StackPanel DockPanel.Dock="Top" Orientation="Horizontal" Margin="0,0,0,8">
            <Button x:Name="FanInstall" Content="Set up fan control"/>
            <Button x:Name="FanSensors" Content="Show sensors"/>
            <TextBlock x:Name="FanSetup" VerticalAlignment="Center" Foreground="#666"/>
          </StackPanel>
          <StackPanel DockPanel.Dock="Top" Orientation="Horizontal" Margin="0,0,0,8">
            <TextBlock Text="CPU target C" VerticalAlignment="Center" Margin="0,0,6,0"/><TextBox x:Name="FanCpuT" Width="40" Text="80" Margin="0,0,10,0" VerticalContentAlignment="Center"/>
            <TextBlock Text="GPU target C" VerticalAlignment="Center" Margin="0,0,6,0"/><TextBox x:Name="FanGpuT" Width="40" Text="75" Margin="0,0,10,0" VerticalContentAlignment="Center"/>
            <ComboBox x:Name="FanLoad" Width="210" Margin="0,0,10,0" SelectedIndex="0">
              <ComboBoxItem Content="CPU stress (built in)"/><ComboBoxItem Content="My game (keep it running)"/>
            </ComboBox>
            <Button x:Name="FanRun" Content="Run optimizer"/>
            <Button x:Name="FanStop" Content="Stop"/>
            <Button x:Name="FanClaude" Content="Ask Claude to review"/>
            <Button x:Name="FanAutoOff" Content="Turn off automatic fan control"/>
          </StackPanel>
          <TextBlock x:Name="FanService" DockPanel.Dock="Top" FontWeight="SemiBold" TextWrapping="Wrap" Margin="0,0,0,8"/>
          <Grid>
            <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="400"/></Grid.ColumnDefinitions>
            <DataGrid x:Name="FanGrid"/>
            <TextBox x:Name="FanDetail" Grid.Column="1" Margin="10,0,0,0" IsReadOnly="True" TextWrapping="Wrap" VerticalScrollBarVisibility="Auto" FontFamily="Consolas"/>
          </Grid>
        </DockPanel>
      </TabItem>

      <TabItem Header="  Ask Claude  ">
        <DockPanel Margin="10">
          <TextBlock DockPanel.Dock="Top" Style="{StaticResource Hint}" Text="Claude reads your latest health, network and benchmark results and suggests fixes. Nothing runs until you approve it, and a restore point is made first. Run the health check before asking."/>
          <StackPanel DockPanel.Dock="Top" Orientation="Horizontal" Margin="0,0,0,8">
            <TextBlock Text="Anthropic API key" VerticalAlignment="Center" Margin="0,0,6,0"/>
            <PasswordBox x:Name="CKey" Width="220" Margin="0,0,6,0" VerticalContentAlignment="Center"/>
            <Button x:Name="CSaveKey" Content="Save key"/>
            <Button x:Name="CRemoveKey" Content="Remove key"/>
            <TextBlock x:Name="CKeyState" VerticalAlignment="Center" Foreground="#666"/>
          </StackPanel>
          <DockPanel DockPanel.Dock="Top" Margin="0,0,0,8">
            <StackPanel DockPanel.Dock="Right" Orientation="Horizontal" Margin="8,0,0,0">
              <Button x:Name="CAsk" Content="Ask Claude"/>
              <Button x:Name="CPreview" Content="Preview what's sent"/>
              <Button x:Name="CCopy" Content="Copy for Claude app"/>
              <Button x:Name="CIssue" Content="Report a PC-Opti bug"/>
            </StackPanel>
            <TextBox x:Name="CQuestion" VerticalContentAlignment="Center" ToolTip="Optional question, e.g. 'Why does Warzone stutter?'"/>
          </DockPanel>
          <TextBlock x:Name="CSummary" DockPanel.Dock="Top" TextWrapping="Wrap" Margin="0,0,0,8" FontSize="14"/>
          <Grid>
            <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="380"/></Grid.ColumnDefinitions>
            <DataGrid x:Name="FixGrid"/>
            <DockPanel Grid.Column="1" Margin="10,0,0,0">
              <StackPanel DockPanel.Dock="Bottom" Orientation="Horizontal" Margin="0,8,0,0">
                <Button x:Name="CAll" Content="Apply all fixes" IsEnabled="False"/>
                <Button x:Name="CRun" Content="Run selected fix" IsEnabled="False"/>
                <Button x:Name="CUndo" Content="Undo last fix"/>
              </StackPanel>
              <TextBox x:Name="CDetail" IsReadOnly="True" TextWrapping="Wrap" VerticalScrollBarVisibility="Auto" FontFamily="Consolas"/>
            </DockPanel>
          </Grid>
        </DockPanel>
      </TabItem>

    </TabControl>
  </DockPanel>
</Window>
'@

function Set-PCOptiGuiStatus { param([string]$Text) $script:ui.Status.Text = $Text }

function Show-PCOptiMessage {
    param([string]$Text, [string]$Title = 'PC-Opti', [string]$Buttons = 'OK', [string]$Icon = 'Information')
    return [System.Windows.MessageBox]::Show($Text, $Title, $Buttons, $Icon)
}

function Set-PCOptiGridData {
    param($Grid, $Items)
    $Grid.ItemsSource = $null
    $Grid.ItemsSource = @($Items | Where-Object { $_ })
}

# Wrap long text columns and give them the spare width.
function Register-PCOptiGridWrap {
    param($Grid)
    $Grid.Add_AutoGeneratingColumn({
            param($s, $e)
            if (@('Detail', 'Fix', 'Why', 'Message', 'Note', 'Blocked', 'Item', 'Tweaks', 'CloseApps', 'Folder', 'Role', 'Detected', 'Output') -contains $e.PropertyName) {
                $style = New-Object System.Windows.Style([System.Windows.Controls.TextBlock])
                $style.Setters.Add((New-Object System.Windows.Setter([System.Windows.Controls.TextBlock]::TextWrappingProperty, [System.Windows.TextWrapping]::Wrap)))
                $e.Column.ElementStyle = $style
                $e.Column.Width = New-Object System.Windows.Controls.DataGridLength(1, [System.Windows.Controls.DataGridLengthUnitType]::Star)
            }
            if ($e.PropertyName -eq 'Status') {
                $style = New-Object System.Windows.Style([System.Windows.Controls.TextBlock])
                $style.Setters.Add((New-Object System.Windows.Setter([System.Windows.Controls.TextBlock]::FontWeightProperty, [System.Windows.FontWeights]::SemiBold)))
                $e.Column.ElementStyle = $style
            }
        })
}

# Runs $Work in a background runspace with the module loaded, then calls
# $Done($result, $errorText) on the UI thread.
function Start-PCOptiGuiJob {
    param([Parameter(Mandatory)][scriptblock]$Work, [object[]]$Arguments = @(), [Parameter(Mandatory)][scriptblock]$Done, [string]$Busy = 'Working...', $Button = $null, [string]$ProgressFile = '')
    Set-PCOptiGuiStatus $Busy
    if ($Button) { $Button.IsEnabled = $false }
    $ps = [powershell]::Create()
    $null = $ps.AddCommand('Import-Module').AddParameter('Name', $script:PCOptiManifest).AddParameter('Force').AddParameter('DisableNameChecking').AddStatement()
    $null = $ps.AddScript($Work.ToString())
    foreach ($a in $Arguments) { $null = $ps.AddArgument($a) }
    $handle = $ps.BeginInvoke()
    $timer = New-Object System.Windows.Threading.DispatcherTimer
    $timer.Interval = [TimeSpan]::FromMilliseconds(250)
    $timer.Tag = @{ Ps = $ps; Handle = $handle; Done = $Done; Button = $Button; Progress = $ProgressFile }
    $timer.Add_Tick({
            param($tickTimer, $e)
            $st = $tickTimer.Tag
            if (-not $st.Handle.IsCompleted) {
                if ($st.Progress -and (Test-Path $st.Progress)) { try { Set-PCOptiGuiStatus ((Get-Content $st.Progress -Raw).Trim()) } catch { Write-Verbose 'progress busy' } }
                return
            }
            $tickTimer.Stop()
            $result = $null; $err = $null
            try {
                $result = $st.Ps.EndInvoke($st.Handle)
                if ($st.Ps.HadErrors -and $st.Ps.Streams.Error.Count) { $err = $st.Ps.Streams.Error[$st.Ps.Streams.Error.Count - 1].ToString() }
            }
            catch {
                $err = if ($_.Exception.InnerException) { $_.Exception.InnerException.Message } else { $_.Exception.Message }
            }
            $st.Ps.Dispose()
            if ($st.Button) { $st.Button.IsEnabled = $true }
            try { & $st.Done @($result) $err }
            catch { Set-PCOptiGuiStatus "Error: $($_.Exception.Message)"; Write-PCOptiLog "GUI: $($_.Exception.Message)" -File 'errors.log' }
        })
    $timer.Start()
}

function Update-PCOptiTweakList {
    $ui = $script:ui
    $checked = @($ui.TweakList.Children | Where-Object { $_.IsChecked } | ForEach-Object { $_.Tag })
    $ui.TweakList.Children.Clear()
    foreach ($t in (Get-PCOptiTweakStatus)) {
        $cb = New-Object System.Windows.Controls.CheckBox
        $label = $t.Desc
        if ($t.Recommended) { $label += '   (recommended)' }
        if ($t.Active) { $label += '   - ON' }
        $cb.Tag = $t.Id
        $cb.Margin = '0,0,0,8'
        $cb.ToolTip = $(if ($t.Note) { $t.Note } else { $t.Desc })
        if ($t.Active) { $cb.FontWeight = 'SemiBold' }
        if ($t.PSObject.Properties.Name -contains 'Supported' -and -not $t.Supported) {
            $tb = New-Object System.Windows.Controls.TextBlock
            $tb.TextWrapping = 'Wrap'
            $tb.Inlines.Add((New-Object System.Windows.Documents.Run($t.Desc)))
            $why = New-Object System.Windows.Documents.Run("`n  Not available on this PC: $($t.Why)")
            $why.FontStyle = 'Italic'; $why.FontSize = 11
            $tb.Inlines.Add($why)
            $cb.Content = $tb
            $cb.IsEnabled = $false
            $cb.IsChecked = $false
            [System.Windows.Controls.ToolTipService]::SetShowOnDisabled($cb, $true)
            $cb.ToolTip = "Not available on this PC: $($t.Why)"
        }
        else {
            $cb.Content = $label
            $cb.IsChecked = ($checked -contains $t.Id)
        }
        $null = $ui.TweakList.Children.Add($cb)
    }
    $ui.BTweak.Items.Clear()
    foreach ($t in (Get-PCOptiTweak | Where-Object { -not $_.Restart -and (Get-PCOptiTweakSupport -Tweak $_).Supported })) {
        $null = $ui.BTweak.Items.Add("$($t.Id) - $($t.Desc)")
    }
    if ($ui.BTweak.Items.Count) { $ui.BTweak.SelectedIndex = 0 }
}

function Update-PCOptiProfiles {
    $ui = $script:ui
    Set-PCOptiGridData $ui.ProfileGrid (Get-PCOptiProfile | Select-Object Name, ProcessName, Priority, HighPerformanceGpu, PowerPlanBoost, CalmBackground, @{ n = 'CloseApps'; e = { @($_.CloseApps) -join ', ' } })
    Update-PCOptiWatcherText
}

function Update-PCOptiWatcherText {
    $ui = $script:ui
    $w = Get-PCOptiWatcherStatus
    $text = if ($w.Running) { "Watcher is running." } elseif ($w.Installed) { 'Watcher is set to start with Windows but is not running right now.' } else { 'Watcher is off. Profiles only apply while it runs.' }
    if ($w.ActiveGames) { $text += " Playing: $($w.ActiveGames)." }
    if ($w.Calmed) { $text += " Calmed: $($w.Calmed)." }
    $ui.WatcherStatus.Text = $text
}

function Update-PCOptiBenchProcesses {
    $ui = $script:ui
    $current = $ui.BProc.Text
    $ui.BProc.Items.Clear()
    $names = Get-Process | Where-Object { $_.MainWindowTitle } | ForEach-Object ProcessName | Sort-Object -Unique
    foreach ($n in $names) { $null = $ui.BProc.Items.Add($n) }
    foreach ($g in (Get-PCOptiProfile | ForEach-Object ProcessName)) { if ($names -notcontains $g) { $null = $ui.BProc.Items.Add($g) } }
    $ui.BProc.Text = $current
}

function Update-PCOptiBenchGrid {
    $ui = $script:ui
    $name = $ui.BProc.Text
    if ($name) { Set-PCOptiGridData $ui.BenchGrid (Compare-PCOptiBenchmark -ProcessName $name) }
}

function Set-PCOptiFeatureControl {
    param([string]$FeatureId, [string[]]$Controls, [string]$NoteControl = '')
    $ui = $script:ui
    $f = $script:Features | Where-Object { $_.Id -eq $FeatureId } | Select-Object -First 1
    $off = ($f -and $f.Status -eq 'NotSupported')
    foreach ($c in $Controls) {
        if (-not $ui[$c]) { continue }
        $ui[$c].IsEnabled = -not $off
        if ($off) { [System.Windows.Controls.ToolTipService]::SetShowOnDisabled($ui[$c], $true); $ui[$c].ToolTip = "Not available on this PC: $($f.Why)" }
    }
    if ($NoteControl -and $ui[$NoteControl] -and $f) {
        $ui[$NoteControl].Text = switch ($f.Status) { 'NotSupported' { "Not available on this PC: $($f.Why)" } 'Limited' { "Limited on this PC: $($f.Why)" } default { $f.Why } }
        $ui[$NoteControl].Foreground = $(if ($f.Status -eq 'NotSupported') { '#B45309' } else { '#666666' })
    }
    return $f
}

# Reads the hardware and greys out what doesn't apply, with the reason.
function Update-PCOptiCompatUi {
    param([switch]$Refresh)
    $ui = $script:ui
    $info = Get-PCOptiSystemInfo -Refresh:$Refresh
    $script:Features = @(Get-PCOptiFeatureSupport -Info $info)
    $off = @($script:Features | Where-Object { $_.Status -eq 'NotSupported' })
    $ui.HwSummary.Text = 'Detected: ' + (Get-PCOptiHardwareSummary -Info $info)
    $ui.HwCompat.Text = $(if ($off) { "$($off.Count) feature(s) don't apply to this PC and are greyed out: " + (($off | ForEach-Object { ($_.Feature -split ' \(')[0] }) -join ', ') } else { 'Every PC-Opti feature works on this PC.' })
    Set-PCOptiGridData $ui.HwGrid (Get-PCOptiHardwareTable -Info $info)
    Set-PCOptiGridData $ui.CompatGrid ($script:Features | Select-Object @{ n = 'Status'; e = { switch ($_.Status) { 'Supported' { 'Works' } 'Limited' { 'Limited' } default { 'Not available' } } } }, Feature, Why)

    # Frame gen tab
    $fg = Set-PCOptiFeatureControl -FeatureId 'FrameGenMod' -Controls @('FgScan', 'FgAdd', 'FgDownload', 'FgInstall')
    $ui.FgTab.Header = $(if ($fg.Status -eq 'NotSupported') { '  Frame gen (n/a)  ' } else { '  Frame gen  ' })
    $ui.FgElig.Text = $(if ($fg.Status -eq 'NotSupported') { "Not available on this PC: $($fg.Why)" } else { $fg.Why })
    $ui.FgElig.Foreground = $(if ($fg.Status -eq 'NotSupported') { '#B45309' } else { '#1F2937' })
    # Game profiles
    $null = Set-PCOptiFeatureControl -FeatureId 'CcdPinning' -Controls @('PAffinity') -NoteControl 'PAffinityNote'
    if (($script:Features | Where-Object Id -eq 'CcdPinning').Status -eq 'NotSupported') { $ui.PAffinity.SelectedIndex = 0 }
    $null = Set-PCOptiFeatureControl -FeatureId 'NvidiaSettings' -Controls @('PNvCap', 'PNvLatency', 'PNvPower') -NoteControl 'PNvNote'
    $null = Set-PCOptiFeatureControl -FeatureId 'GpuPreference' -Controls @() -NoteControl 'PGpuNote'
    # Benchmark video
    $v = $script:Features | Where-Object Id -eq 'VideoCapture'
    $ui.BVideo.Content = $(if ($v.Status -eq 'Limited') { 'Record video (CPU encoding)' } else { 'Record video' })
    $ui.BVideo.ToolTip = $v.Why
    # Fans
    $fan = $script:Features | Where-Object Id -eq 'FanControl'
    if ($fan.Status -eq 'Limited') { $ui.FanSetup.Text = "Limited on this PC: $($fan.Why)" }
    Update-PCOptiTweakList
}

function Show-PCOptiGui {
    [CmdletBinding()]
    param()
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, Microsoft.VisualBasic
    $reader = New-Object System.Xml.XmlNodeReader ([xml]$script:Xaml)
    $window = [Windows.Markup.XamlReader]::Load($reader)
    $ui = $script:ui
    $ui.Window = $window
    ([xml]$script:Xaml).SelectNodes('//*[@*[local-name()="Name"]]') | ForEach-Object {
        $n = $_.Attributes | Where-Object { $_.LocalName -eq 'Name' } | Select-Object -First 1
        if ($n) { $ui[$n.Value] = $window.FindName($n.Value) }
    }
    foreach ($g in 'HealthGrid', 'TweakGrid', 'ProfileGrid', 'BenchGrid', 'NetGrid', 'PingGrid', 'FixGrid', 'FgGrid', 'FanGrid', 'UGrid', 'HwGrid', 'CompatGrid', 'AutoGrid') { Register-PCOptiGridWrap $ui[$g] }
    $script:LastHealth = $null; $script:LastNetwork = $null; $script:LastClaude = $null; $script:RestoreDone = $false

    # ---------- Health ----------
    $ui.HealthRun.Add_Click({
            $cpu = [bool]$script:ui.HealthCpu.IsChecked
            Start-PCOptiGuiJob -Button $script:ui.HealthRun -Busy $(if ($cpu) { 'Running health check with CPU load test (about 30 seconds)...' } else { 'Running health check...' }) `
                -Work { param($c) Get-PCOptiHealth -IncludeCpuLoadTest:$c } -Arguments @($cpu) -Done {
                param($r, $err)
                $script:LastHealth = @($r)
                Set-PCOptiGridData $script:ui.HealthGrid $r
                $script:ui.HealthReport.IsEnabled = $true
                $p = @($r | Where-Object { $_.Status -in 'Problem', 'Warn' }).Count
                Set-PCOptiGuiStatus $(if ($err) { "Done with an error: $err" } else { "Health check done: $p item(s) worth fixing." })
            }
        })
    $ui.HealthReport.Add_Click({
            if ($script:LastHealth) { $path = Save-PCOptiReport -Findings $script:LastHealth -Open; Set-PCOptiGuiStatus "Report saved to $path" }
        })

    # ---------- Tweaks ----------
    $ui.TweakRecommended.Add_Click({
            $rec = @(Get-PCOptiTweak | Where-Object Recommended | ForEach-Object Id)
            foreach ($cb in $script:ui.TweakList.Children) { if ($cb.IsEnabled) { $cb.IsChecked = ($rec -contains $cb.Tag) } }
        })
    $ui.TweakApply.Add_Click({
            $ids = @($script:ui.TweakList.Children | Where-Object { $_.IsChecked } | ForEach-Object { $_.Tag })
            if (-not $ids) { Set-PCOptiGuiStatus 'Select at least one tweak.'; return }
            $dry = [bool]$script:ui.TweakDry.IsChecked
            $makeRp = (-not $dry) -and (-not $script:RestoreDone)
            Start-PCOptiGuiJob -Button $script:ui.TweakApply -Busy $(if ($makeRp) { 'Creating a restore point, then applying...' } else { 'Applying...' }) `
                -Work {
                param($ids, $dry, $makeRp)
                if ($makeRp) { $rp = New-PCOptiRestorePoint; [pscustomobject]@{ Id = 'RestorePoint'; Desc = 'System Restore point'; Result = $(if ($rp.Ok) { 'OK' } else { 'Warning' }); Message = $rp.Message; Restart = $false } }
                Invoke-PCOptiTweak -Id $ids -DryRun:$dry
            } -Arguments @($ids, $dry, $makeRp) -Done {
                param($r, $err)
                if (@($r | Where-Object { $_.Id -eq 'RestorePoint' })) { $script:RestoreDone = $true }
                Set-PCOptiGridData $script:ui.TweakGrid $r
                Update-PCOptiTweakList
                $restart = @($r | Where-Object { $_.Restart -and $_.Result -eq 'Applied' }).Count
                Set-PCOptiGuiStatus $(if ($err) { "Error: $err" } elseif ($restart) { 'Done. Restart your PC for every change to take effect.' } else { 'Done.' })
            }
        })
    $ui.TweakRevert.Add_Click({
            $ids = @($script:ui.TweakList.Children | Where-Object { $_.IsChecked } | ForEach-Object { $_.Tag })
            if (-not $ids) { Set-PCOptiGuiStatus 'Select the tweaks to revert.'; return }
            Set-PCOptiGridData $script:ui.TweakGrid (Undo-PCOptiTweak -Id $ids -DryRun:([bool]$script:ui.TweakDry.IsChecked))
            Update-PCOptiTweakList; Set-PCOptiGuiStatus 'Reverted. Restart to finish.'
        })
    $ui.TweakRevertAll.Add_Click({
            if ((Show-PCOptiMessage 'Put back every setting PC-Opti changed?' 'Revert everything' 'YesNo' 'Question') -ne 'Yes') { return }
            Set-PCOptiGridData $script:ui.TweakGrid (Undo-PCOptiTweak -DryRun:([bool]$script:ui.TweakDry.IsChecked))
            Update-PCOptiTweakList; Set-PCOptiGuiStatus 'Everything reverted. Restart to finish.'
        })
    $ui.TweakTemp.Add_Click({
            if ((Show-PCOptiMessage 'Delete temporary files? Files in use are skipped.' 'Clean temp files' 'YesNo' 'Question') -ne 'Yes') { return }
            Start-PCOptiGuiJob -Button $script:ui.TweakTemp -Busy 'Cleaning temp files...' -Work { param($d) Clear-PCOptiTemp -DryRun:$d } -Arguments @([bool]$script:ui.TweakDry.IsChecked) -Done {
                param($r, $err) $x = @($r)[0]; Set-PCOptiGuiStatus "Freed about $($x.FreedMB) MB (of $($x.CouldFreeMB) MB found)."
            }
        })

    # ---------- Game profiles ----------
    $ui.PBrowse.Add_Click({
            $dlg = New-Object Microsoft.Win32.OpenFileDialog
            $dlg.Filter = 'Programs (*.exe)|*.exe'
            if ($dlg.ShowDialog()) {
                $script:ui.PExe.Text = $dlg.FileName
                if (-not $script:ui.PName.Text) { $script:ui.PName.Text = [IO.Path]::GetFileNameWithoutExtension($dlg.FileName) }
            }
        })
    $ui.ProfileGrid.Add_SelectionChanged({
            $sel = $script:ui.ProfileGrid.SelectedItem
            if (-not $sel) { return }
            $p = Get-PCOptiProfile -Name $sel.Name | Select-Object -First 1
            if (-not $p) { return }
            $script:ui.PName.Text = $p.Name
            $script:ui.PExe.Text = $(if ($p.ExePath) { $p.ExePath } else { "$($p.ProcessName).exe" })
            $script:ui.PPriority.SelectedIndex = [math]::Max(0, [array]::IndexOf(@('Normal', 'AboveNormal', 'High'), [string]$p.Priority))
            $script:ui.PGpu.IsChecked = [bool]$p.HighPerformanceGpu; $script:ui.PPower.IsChecked = [bool]$p.PowerPlanBoost
            $script:ui.PCalm.IsChecked = [bool]$p.CalmBackground; $script:ui.PRestart.IsChecked = [bool]$p.RestartClosedApps
            $script:ui.PClose.Text = @($p.CloseApps) -join ', '
            $script:ui.PAffinity.SelectedIndex = [math]::Max(0, [array]::IndexOf(@('Default', 'CacheCcd', 'FrequencyCcd'), [string]$p.CpuAffinity))
            $script:ui.PNvCap.Text = [string][int]$p.NvFpsCap
            $script:ui.PNvLatency.IsChecked = [bool]$p.NvLowLatency; $script:ui.PNvPower.IsChecked = [bool]$p.NvMaxPower
        })
    $ui.PSave.Add_Click({
            $u = $script:ui
            if (-not $u.PName.Text -or -not $u.PExe.Text) { Set-PCOptiGuiStatus 'Enter a name and pick the game .exe.'; return }
            $exe = $u.PExe.Text.Trim('"')
            $full = if ($exe -match '[\\/]') { $exe } else { '' }
            $cap = 0
            if (-not [int]::TryParse($u.PNvCap.Text, [ref]$cap) -or $cap -lt 0) { $cap = 0 }
            try {
                $null = Set-PCOptiProfile -Name $u.PName.Text -ProcessName ([IO.Path]::GetFileNameWithoutExtension($exe)) -ExePath $full `
                    -Priority $u.PPriority.Text -HighPerformanceGpu ([bool]$u.PGpu.IsChecked) -PowerPlanBoost ([bool]$u.PPower.IsChecked) `
                    -CalmBackground ([bool]$u.PCalm.IsChecked) -CloseApps @($u.PClose.Text -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ }) `
                    -RestartClosedApps ([bool]$u.PRestart.IsChecked) -CpuAffinity $u.PAffinity.Text `
                    -NvFpsCap $cap `
                    -NvLowLatency ([bool]$u.PNvLatency.IsChecked) -NvMaxPower ([bool]$u.PNvPower.IsChecked)
                $w = Get-PCOptiWatcherStatus
                if (-not $w.Installed) { try { Install-PCOptiWatcher -EntryScript $script:PCOptiEntryScript } catch { Write-PCOptiLog "watcher install: $($_.Exception.Message)" -File 'errors.log' } }
                Update-PCOptiProfiles
                Set-PCOptiGuiStatus 'Profile saved. It applies automatically whenever the game runs.'
            }
            catch { Show-PCOptiMessage $_.Exception.Message 'Profile' 'OK' 'Warning' | Out-Null }
        })
    $ui.PDelete.Add_Click({
            $sel = $script:ui.ProfileGrid.SelectedItem
            if ($sel) { Remove-PCOptiProfile -Name $sel.Name; Update-PCOptiProfiles; Set-PCOptiGuiStatus "Deleted $($sel.Name)." }
        })
    $ui.WatcherInstall.Add_Click({
            try { Install-PCOptiWatcher -EntryScript $script:PCOptiEntryScript; Start-Sleep -Seconds 2; Update-PCOptiProfiles; Set-PCOptiGuiStatus 'Watcher installed and started.' }
            catch { Show-PCOptiMessage "Couldn't install the watcher: $($_.Exception.Message)" 'Watcher' 'OK' 'Warning' | Out-Null }
        })
    $ui.WatcherRemove.Add_Click({ Uninstall-PCOptiWatcher; Update-PCOptiProfiles; Set-PCOptiGuiStatus 'Watcher stopped and removed.' })
    $ui.ConfigExport.Add_Click({
            $dlg = New-Object Microsoft.Win32.SaveFileDialog
            $dlg.Filter = 'PC-Opti setup (*.json)|*.json'; $dlg.FileName = 'pcopti-setup.json'
            if ($dlg.ShowDialog()) { $null = Export-PCOptiConfig -Path $dlg.FileName; Set-PCOptiGuiStatus "Setup exported to $($dlg.FileName)" }
        })
    $ui.ConfigImport.Add_Click({
            $dlg = New-Object Microsoft.Win32.OpenFileDialog
            $dlg.Filter = 'PC-Opti setup (*.json)|*.json'
            if (-not $dlg.ShowDialog()) { return }
            $apply = (Show-PCOptiMessage 'Also apply the tweaks saved in this setup?' 'Import setup' 'YesNo' 'Question') -eq 'Yes'
            try {
                $r = Import-PCOptiConfig -Path $dlg.FileName -ApplyTweaks:$apply
                Update-PCOptiProfiles; Update-PCOptiTweakList
                Set-PCOptiGuiStatus "Imported $($r.Profiles) profile(s)$(if ($apply) { " and applied $(@($r.Applied).Count) tweak(s)" })."
            }
            catch { Show-PCOptiMessage "Import failed: $($_.Exception.Message)" 'Import' 'OK' 'Warning' | Out-Null }
        })

    # ---------- Benchmark ----------
    $ui.BRefresh.Add_Click({ Update-PCOptiBenchProcesses; Update-PCOptiBenchGrid })
    $ui.BProc.Add_SelectionChanged({ $script:ui.Window.Dispatcher.BeginInvoke([action] { Update-PCOptiBenchGrid }) | Out-Null })
    $ui.BInstall.Add_Click({
            if (Find-PCOptiPresentMon) { Set-PCOptiGuiStatus "PresentMon is already installed: $(Find-PCOptiPresentMon)"; return }
            if ((Show-PCOptiMessage "Download PresentMon (Intel's free frame-time tool, about 5 MB) from its official GitHub releases? Its Intel signature is checked before use." 'Install PresentMon' 'YesNo' 'Question') -ne 'Yes') { return }
            Start-PCOptiGuiJob -Button $script:ui.BInstall -Busy 'Downloading PresentMon...' -Work { Install-PCOptiPresentMon } -Done {
                param($r, $err) Set-PCOptiGuiStatus $(if ($err) { "Install failed: $err" } else { "PresentMon installed: $(@($r)[0])" })
            }
        })
    $ui.BRun.Add_Click({
            $u = $script:ui
            $name = $u.BProc.Text; $secs = 0
            if (-not $name) { Set-PCOptiGuiStatus 'Pick the game process first (start the game, then Refresh).'; return }
            if (-not [int]::TryParse($u.BSeconds.Text, [ref]$secs) -or $secs -lt 10) { $secs = 60 }
            Start-PCOptiGuiJob -Button $u.BRun -Busy "Recording $name for $secs seconds. Switch to the game and play..." `
                -Work { param($n, $s, $l, $v) Invoke-PCOptiBenchmark -ProcessName $n -Seconds $s -Label $l -RecordVideo:$v } -Arguments @($name, $secs, $u.BLabel.Text, [bool]$u.BVideo.IsChecked) -Done {
                param($r, $err)
                if ($err) { Set-PCOptiGuiStatus "Benchmark failed: $err"; return }
                $x = @($r)[0]
                Update-PCOptiBenchGrid
                Set-PCOptiGuiStatus "$($x.Game) '$($x.Label)': $($x.AvgFps) FPS average, $($x.Low1Fps) FPS 1% low, $($x.Stutters) stutters."
                if ($script:ui.BLabel.Text -eq 'baseline') { $script:ui.BLabel.Text = 'after' }
            }
        })
    $ui.BAB.Add_Click({
            $u = $script:ui
            $name = $u.BProc.Text; $secs = 0
            if (-not $name) { Set-PCOptiGuiStatus 'Pick the game process first.'; return }
            if (-not $u.BTweak.SelectedItem) { return }
            if (-not [int]::TryParse($u.BSeconds.Text, [ref]$secs) -or $secs -lt 10) { $secs = 60 }
            $id = ([string]$u.BTweak.SelectedItem -split ' - ')[0]
            $msg = "A/B test '$id' on $name`n`n1. Records $secs s with your current settings`n2. Applies the tweak`n3. Records $secs s again`n`nPlay the same scene for both recordings. Ready?"
            if ((Show-PCOptiMessage $msg 'A/B test' 'OKCancel' 'Information') -ne 'OK') { return }
            Start-PCOptiGuiJob -Button $u.BAB -Busy "A/B test of $id - recording BEFORE ($secs s). Play the game..." -Work {
                param($n, $s, $id, $v)
                $a = Invoke-PCOptiBenchmark -ProcessName $n -Seconds $s -Label "ab-before-$id" -RecordVideo:$v
                $t = Invoke-PCOptiTweak -Id $id
                Start-Sleep -Seconds 3
                $b = Invoke-PCOptiBenchmark -ProcessName $n -Seconds $s -Label "ab-after-$id" -RecordVideo:$v
                $vid = $null
                if ($v) { try { $vid = New-PCOptiComparisonVideo -Before $a -After $b } catch { $vid = "failed: $($_.Exception.Message)" } }
                [pscustomobject]@{ Before = $a; After = $b; Tweak = $t; Video = $vid }
            } -Arguments @($name, $secs, $id, [bool]$u.BVideo.IsChecked) -Done {
                param($r, $err)
                if ($err) { Set-PCOptiGuiStatus "A/B test failed: $err"; return }
                $x = @($r)[0]
                Update-PCOptiBenchGrid; Update-PCOptiTweakList
                $d = if ($x.Before.AvgFps) { 100 * ($x.After.AvgFps - $x.Before.AvgFps) / $x.Before.AvgFps } else { 0 }
                $dl = if ($x.Before.Low1Fps) { 100 * ($x.After.Low1Fps - $x.Before.Low1Fps) / $x.Before.Low1Fps } else { 0 }
                $verdict = if ($d -ge 2 -or $dl -ge 3) { 'It looks like it helped.' } elseif ($d -le -2 -or $dl -le -3) { 'It looks like it made things worse.' } else { 'The difference is within normal run-to-run noise.' }
                if ($x.Video -and (Test-Path ([string]$x.Video))) { Invoke-Item $x.Video }
                $text = "{0}`n`nBefore: {1} FPS avg, {2} FPS 1% low`nAfter:  {3} FPS avg, {4} FPS 1% low`nChange: {5:+0.0;-0.0}% avg, {6:+0.0;-0.0}% 1% low`n`n{7}`n`nKeep this tweak?" -f $x.Tweak.Desc, $x.Before.AvgFps, $x.Before.Low1Fps, $x.After.AvgFps, $x.After.Low1Fps, $d, $dl, $verdict
                if ((Show-PCOptiMessage $text 'A/B result' 'YesNo' 'Question') -ne 'Yes') {
                    $null = Undo-PCOptiTweak -Id $x.Tweak.Id; Update-PCOptiTweakList; Set-PCOptiGuiStatus "Reverted $($x.Tweak.Id)."
                }
                else { Set-PCOptiGuiStatus "Kept $($x.Tweak.Id)." }
            }
        })

    $ui.BCompare.Add_Click({
            $u = $script:ui
            $sel = $u.BenchGrid.SelectedItem
            if (-not $sel) { Set-PCOptiGuiStatus 'Select the AFTER run in the table first.'; return }
            $runs = @(Get-PCOptiBenchmark -ProcessName $u.BProc.Text | Where-Object { $_.PSObject.Properties.Name -contains 'Video' -and $_.Video })
            $after = $runs | Where-Object { $_.Run -eq $sel.Run } | Select-Object -First 1
            if (-not $after) { Set-PCOptiGuiStatus 'That run has no video. Turn on Record video and benchmark again.'; return }
            $before = $runs | Where-Object { $_.Label -eq 'baseline' -and $_.Run -ne $after.Run } | Select-Object -Last 1
            if (-not $before) { $before = $runs | Where-Object { $_.Run -ne $after.Run -and $_.Timestamp -lt $after.Timestamp } | Select-Object -Last 1 }
            if (-not $before) { Set-PCOptiGuiStatus 'Need an earlier run with video (ideally labelled baseline).'; return }
            Start-PCOptiGuiJob -Button $u.BCompare -Busy "Building before/after video ($($before.Label) vs $($after.Label))..." -Work { param($b, $a) New-PCOptiComparisonVideo -Before $b -After $a } -Arguments @($before, $after) -Done {
                param($r, $err)
                if ($err -and -not $r) { Set-PCOptiGuiStatus "Video failed: $err"; return }
                $path = @($r)[0]; Invoke-Item $path; Set-PCOptiGuiStatus "Saved $path"
            }
        })

    # ---------- Upscalers ----------
    $uScan = {
        Start-PCOptiGuiJob -Button $script:ui.UScan -Busy 'Scanning your games for DLSS, FSR and XeSS files...' -Work { Get-PCOptiUpscalerUpdate } -Done {
            param($r, $err)
            $script:UpscalerRows = @($r)
            Set-PCOptiGridData $script:ui.UGrid ($r | Select-Object Game, Kind, Version, Newest, UpdateAvailable, Swapped, AntiCheat, Path)
            $n = @($r | Where-Object UpdateAvailable).Count
            Set-PCOptiGuiStatus $(if ($err -and -not $r) { "Scan failed: $err" } else { "Found $(@($r).Count) upscaler file(s); $n can be updated." })
        }
    }
    $script:UScan = $uScan
    $ui.UScan.Add_Click($uScan)
    $ui.UUpdate.Add_Click({
            $sel = $script:ui.UGrid.SelectedItem
            if (-not $sel) { return }
            $row = $script:UpscalerRows | Where-Object { $_.Path -eq $sel.Path } | Select-Object -First 1
            if (-not $row.UpdateAvailable) { Set-PCOptiGuiStatus 'No newer signed version for this one (or the game has anti-cheat).'; return }
            if ((Show-PCOptiMessage "Update $($row.Kind) in $($row.Game) from $($row.Version) to $($row.Newest)?`n`nOnly for games without anti-cheat. The original is kept and Restore puts it back." 'Update upscaler' 'YesNo' 'Question') -ne 'Yes') { return }
            try { Update-PCOptiUpscaler -Path $row.Path -SourcePath $row.NewestPath; & $script:UScan }
            catch { Show-PCOptiMessage $_.Exception.Message 'Upscalers' 'OK' 'Warning' | Out-Null }
        })
    $ui.UUpdateAll.Add_Click({
            $todo = @($script:UpscalerRows | Where-Object UpdateAvailable)
            if (-not $todo) { Set-PCOptiGuiStatus 'Nothing to update. Scan first.'; return }
            if ((Show-PCOptiMessage "Update $($todo.Count) upscaler file(s) to the newest signed versions on this PC? Games with anti-cheat are skipped and originals are kept." 'Update all' 'YesNo' 'Question') -ne 'Yes') { return }
            $fail = 0
            foreach ($row in $todo) { try { Update-PCOptiUpscaler -Path $row.Path -SourcePath $row.NewestPath } catch { $fail++ } }
            & $script:UScan
            Set-PCOptiGuiStatus "Updated $($todo.Count - $fail) file(s)$(if ($fail) { "; $fail failed" })."
        })
    $ui.UAdd.Add_Click({
            $dlg = New-Object Microsoft.Win32.OpenFileDialog
            $dlg.Filter = 'Upscaler DLL (nvngx_dlss*.dll;amd_fidelityfx_*.dll;libxess.dll)|nvngx_dlss*.dll;amd_fidelityfx_*.dll;libxess.dll'
            if (-not $dlg.ShowDialog()) { return }
            try { $r = Add-PCOptiUpscalerSource -Path $dlg.FileName; Set-PCOptiGuiStatus "Added $($r.File) $($r.Version)."; & $script:UScan }
            catch { Show-PCOptiMessage $_.Exception.Message 'Upscalers' 'OK' 'Warning' | Out-Null }
        })
    $ui.URestore.Add_Click({
            $sel = $script:ui.UGrid.SelectedItem
            if (-not $sel) { return }
            try { Restore-PCOptiUpscaler -Path $sel.Path; & $script:UScan }
            catch { Show-PCOptiMessage $_.Exception.Message 'Upscalers' 'OK' 'Warning' | Out-Null }
        })

    # ---------- Network ----------
    $ui.NRun.Add_Click({
            Start-PCOptiGuiJob -Button $script:ui.NRun -Busy 'Testing your connection (about 30 seconds)...' -Work { Test-PCOptiNetwork } -Done {
                param($r, $err)
                if ($err -and -not $r) { Set-PCOptiGuiStatus "Network check failed: $err"; return }
                $x = @($r)[0]; $script:LastNetwork = $x
                Set-PCOptiGridData $script:ui.NetGrid $x.Findings
                $rows = @($x.Ping | Select-Object @{ n = 'Test'; e = { "Ping $($_.Target)" } }, @{ n = 'Result'; e = { "avg $($_.AvgMs) ms, max $($_.MaxMs) ms, jitter $($_.JitterMs) ms, loss $($_.LossPct)%" } })
                $rows += @($x.Dns | Select-Object @{ n = 'Test'; e = { "DNS $($_.Server)$(if ($_.Current) { ' (yours)' })" } }, @{ n = 'Result'; e = { "median $($_.MedianMs) ms" } })
                Set-PCOptiGridData $script:ui.PingGrid $rows
                $script:ui.NDns.IsEnabled = [bool]$x.Recommendation
                if ($x.Recommendation) { $script:ui.NDns.Content = "Switch DNS to $($x.Recommendation)" }
                Set-PCOptiGuiStatus 'Network check done.'
            }
        })
    $ui.NDns.Add_Click({
            $rec = $script:LastNetwork.Recommendation
            if (-not $rec) { return }
            if ((Show-PCOptiMessage "Change this PC's DNS servers to $rec? You can restore the original any time." 'Switch DNS' 'YesNo' 'Question') -ne 'Yes') { return }
            try { $pair = Set-PCOptiDns -Server $rec; Set-PCOptiGuiStatus "DNS set to $($pair -join ', ')." }
            catch { Show-PCOptiMessage $_.Exception.Message 'DNS' 'OK' 'Warning' | Out-Null }
        })
    $ui.NUndo.Add_Click({ try { Set-PCOptiGuiStatus (Undo-PCOptiDns) } catch { Show-PCOptiMessage $_.Exception.Message 'DNS' 'OK' 'Warning' | Out-Null } })

    # ---------- Frame gen ----------
    $script:FgExtra = @()
    $fgElig = Get-PCOptiFrameGenEligibility
    $ui.FgElig.Text = "$($fgElig.Gpu): $($fgElig.Reason)"
    $fgScan = {
        Start-PCOptiGuiJob -Button $script:ui.FgScan -Busy 'Looking for games that support DLSS Frame Generation...' -Work { param($x) Get-PCOptiFrameGenGame -ExtraFolders $x } -Arguments @(, $script:FgExtra) -Done {
            param($r, $err)
            Set-PCOptiGridData $script:ui.FgGrid $r
            Set-PCOptiGuiStatus $(if ($err) { "Scan error: $err" } else { "Found $(@($r).Count) game(s) with DLSS Frame Generation. Games with anti-cheat are blocked." })
        }
    }
    $ui.FgScan.Add_Click($fgScan)
    $ui.FgAdd.Add_Click({
            Add-Type -AssemblyName System.Windows.Forms
            $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
            $dlg.Description = "Pick the game's install folder"
            if ($dlg.ShowDialog() -eq 'OK') { $script:FgExtra += $dlg.SelectedPath; $script:ui.FgScan.RaiseEvent((New-Object System.Windows.RoutedEventArgs([System.Windows.Controls.Button]::ClickEvent))) }
        })
    $ui.FgDownload.Add_Click({ Open-PCOptiFrameGenDownload; Set-PCOptiGuiStatus 'Download the main dlssg-to-fsr3 file (the .zip), then click Install.' })
    $ui.FgInstall.Add_Click({
            $sel = $script:ui.FgGrid.SelectedItem
            if (-not $sel) { Set-PCOptiGuiStatus 'Select a game first (Find supported games).'; return }
            if ($sel.AntiCheat) { Show-PCOptiMessage "$($sel.Game) has anti-cheat ($($sel.AntiCheat)). Installing the mod could get your account banned, so PC-Opti won't do it." 'Frame gen mod' 'OK' 'Warning' | Out-Null; return }
            $warn = "Install the frame generation mod into $($sel.Game)?`n`n- Only for single-player or offline play. Never use it online: a modified DLL can get you banned, even if PC-Opti found no anti-cheat.`n- Expect more FPS, slightly more input lag and occasional glitches.`n- In the game, turn on DLSS Frame Generation after installing.`n`nNext, pick the dlssg-to-fsr3 .zip you downloaded."
            if ((Show-PCOptiMessage $warn 'Frame gen mod' 'YesNo' 'Warning') -ne 'Yes') { return }
            $dlg = New-Object Microsoft.Win32.OpenFileDialog
            $dlg.Filter = 'dlssg-to-fsr3 zip (*.zip)|*.zip'
            if (-not $dlg.ShowDialog()) { return }
            try {
                $null = Install-PCOptiFrameGenMod -GameFolder $sel.Folder -ArchivePath $dlg.FileName
                Set-PCOptiGuiStatus "Installed in $($sel.Game). Start the game and turn on DLSS Frame Generation."
                $script:ui.FgScan.RaiseEvent((New-Object System.Windows.RoutedEventArgs([System.Windows.Controls.Button]::ClickEvent)))
            }
            catch { Show-PCOptiMessage $_.Exception.Message 'Frame gen mod' 'OK' 'Warning' | Out-Null }
        })
    $ui.FgRemove.Add_Click({
            $sel = $script:ui.FgGrid.SelectedItem
            if (-not $sel) { return }
            try {
                Uninstall-PCOptiFrameGenMod -GameFolder $sel.Folder
                Set-PCOptiGuiStatus "Removed from $($sel.Game); original files restored."
                $script:ui.FgScan.RaiseEvent((New-Object System.Windows.RoutedEventArgs([System.Windows.Controls.Button]::ClickEvent)))
            }
            catch { Show-PCOptiMessage $_.Exception.Message 'Frame gen mod' 'OK' 'Warning' | Out-Null }
        })

    # ---------- Fans ----------
    $showPlan = {
        param($rep)
        Set-PCOptiGridData $script:ui.FanGrid ($rep.Fans | Select-Object Fan, Role, Floor, LoadDuty, CpuEffect, GpuEffect, Follow)
        $script:ui.FanDetail.Text = Format-PCOptiFanPlan -Report $rep
    }
    $script:ShowFanPlan = $showPlan
    $prev = Get-PCOptiFanPlanReport
    if ($prev) { & $showPlan $prev }
    $updateFanSetup = {
        $st = Get-PCOptiFanSetupStatus
        $script:ui.FanSetup.Text = $(if ($st.Library -and $st.PawnIO) { 'Fan control is set up.' } else { 'First use installs the sensor library and the signed PawnIO driver automatically.' })
    }
    $script:UpdateFanSetup = $updateFanSetup
    & $updateFanSetup
    $ui.FanInstall.Add_Click({
            Start-PCOptiGuiJob -Button $script:ui.FanInstall -Busy 'Installing the sensor library and PawnIO driver...' -Work { Install-PCOptiFanPrerequisite } -Done {
                param($r, $err)
                & $script:UpdateFanSetup
                Set-PCOptiGuiStatus $(if ($err -and -not $r) { "Setup failed: $err" } else { "$(@($r)[0]) Click Show sensors." })
            }
        })
    $ui.FanSensors.Add_Click({
            try {
                $st = Get-PCOptiFanSetupStatus
                if (-not ($st.Library -and $st.PawnIO)) { Set-PCOptiGuiStatus 'Setting up fan control first (sensor library + PawnIO driver)...'; $null = Install-PCOptiFanPrerequisite; & $script:UpdateFanSetup }
                $r = @(Get-PCOptiSensorReading)
                Set-PCOptiGridData $script:ui.FanGrid ($r | Select-Object Type, Hardware, Name, Value, Unit)
                $ctl = @($r | Where-Object Type -eq 'Control').Count
                Set-PCOptiGuiStatus $(if ($ctl) { "$ctl controllable fan(s) found." } else { 'No controllable fans found. Restart the PC once so the PawnIO driver loads; some motherboards are not supported.' })
            }
            catch { Show-PCOptiMessage $_.Exception.Message 'Fans' 'OK' 'Warning' | Out-Null }
        })
    $ui.FanRun.Add_Click({
            $u = $script:ui
            $cpuT = 80; $gpuT = 75
            if (-not [double]::TryParse($u.FanCpuT.Text, [ref]$cpuT) -or $cpuT -lt 55 -or $cpuT -gt 88) { Show-PCOptiMessage 'Use a CPU target between 55 and 88 C.' 'Fans' | Out-Null; return }
            if (-not [double]::TryParse($u.FanGpuT.Text, [ref]$gpuT) -or $gpuT -lt 55 -or $gpuT -gt 80) { Show-PCOptiMessage 'Use a GPU target between 55 and 80 C.' 'Fans' | Out-Null; return }
            $load = if ($u.FanLoad.SelectedIndex -eq 1) { 'Game' } else { 'Cpu' }
            $msg = "The fan optimizer takes 10-20 minutes. Fans will speed up and slow down, and get loud.`n`n" + $(if ($load -eq 'Game') { 'Start your game now and keep it running in the same scene until the test finishes.' } else { 'Your CPU will run at 100% during the test, so close other work.' }) + "`n`nStart?"
            if ((Show-PCOptiMessage $msg 'Fan optimizer' 'YesNo' 'Warning') -ne 'Yes') { return }
            Close-PCOptiHardware
            Remove-Item (Get-PCOptiPath 'fans-progress.txt') -ErrorAction SilentlyContinue
            $script:FanJobRunning = $true
            Start-PCOptiGuiJob -Button $u.FanRun -Busy 'Fan optimizer starting...' -ProgressFile (Get-PCOptiPath 'fans-progress.txt') `
                -Work { param($l, $c, $g) Invoke-PCOptiFanOptimizer -Load $l -CpuTarget $c -GpuTarget $g } -Arguments @($load, $cpuT, $gpuT) -Done {
                param($r, $err)
                $script:FanJobRunning = $false
                if ($script:CloseAfterFan) { $script:ui.Window.Close(); return }
                if ($err -and -not @($r | Where-Object { $_ })) { Set-PCOptiGuiStatus "Fan optimizer stopped: $err"; Show-PCOptiMessage "Fan optimizer stopped: $err`n`nFans are back on automatic control." 'Fans' 'OK' 'Warning' | Out-Null; return }
                $rep = @($r)[0]
                & $script:ShowFanPlan $rep
                & $script:UpdateFanService
                Set-PCOptiGuiStatus $(if ($rep.AutoApplied) { 'Done. Your new fan curves are applied automatically, now and at every boot.' } else { "Fan plan ready, but it couldn't be applied automatically. See errors.log." })
            }
        })
    $ui.FanStop.Add_Click({ Stop-PCOptiFanOptimizer; Set-PCOptiGuiStatus 'Stopping the fan optimizer; fans go back to automatic control...' })
    $ui.FanClaude.Add_Click({
            if (-not (Test-PCOptiClaudeKey)) { Show-PCOptiMessage 'Save an Anthropic API key on the Ask Claude tab first.' 'Fans' | Out-Null; return }
            Start-PCOptiGuiJob -Button $script:ui.FanClaude -Busy 'Claude is reviewing your fan results...' -Work { Invoke-PCOptiClaudeFanReview } -Done {
                param($r, $err)
                if ($err -and -not $r) { Set-PCOptiGuiStatus $err; return }
                $script:ui.FanDetail.Text = (Format-PCOptiFanPlan -Report (Get-PCOptiFanPlanReport)) + "`r`n`r`n--- Claude's review ---`r`n" + (@($r) -join "`n")
                Set-PCOptiGuiStatus 'Claude reviewed your fan plan.'
            }
        })
    $updateFanService = {
        $st = Get-PCOptiFanServiceStatus
        $script:ui.FanService.Text = $(if ($st.Running) { "Automatic fan control is ON (CPU $($st.Cpu) C, GPU $($st.Gpu) C): " + ((@($st.Fans) | ForEach-Object { "$($_.Fan -replace '^.*/ ', '') $($_.Duty)%" }) -join ', ') }
            elseif ($st.Installed) { 'Automatic fan control is installed but not running right now (it restarts itself within a minute).' }
            elseif (Get-PCOptiFanPlanReport) { 'Automatic fan control is off. Run the optimizer again to turn it back on.' }
            else { 'Run the optimizer once; PC-Opti then controls your fans automatically.' })
        $script:ui.FanAutoOff.IsEnabled = $st.Installed
    }
    $script:UpdateFanService = $updateFanService
    & $updateFanService
    $ui.FanAutoOff.Add_Click({
            if ((Show-PCOptiMessage 'Turn off automatic fan control and hand the fans back to the BIOS?' 'Fans' 'YesNo' 'Question') -ne 'Yes') { return }
            try { Uninstall-PCOptiFanService; Set-PCOptiGuiStatus 'Automatic fan control is off; the BIOS controls the fans again.' }
            catch { Show-PCOptiMessage $_.Exception.Message 'Fans' 'OK' 'Warning' | Out-Null }
            & $script:UpdateFanService
        })

    # ---------- Ask Claude ----------
    $updateKey = { $script:ui.CKeyState.Text = $(if (Test-PCOptiClaudeKey) { 'Key saved (encrypted for your Windows account).' } else { 'No key saved. Or use "Copy for Claude app" instead.' }) }
    & $updateKey
    $ui.CSaveKey.Add_Click({
            if ($script:ui.CKey.SecurePassword.Length -eq 0) { return }
            Set-PCOptiClaudeKey -Key $script:ui.CKey.SecurePassword
            $script:ui.CKey.Clear()
            $script:ui.CKeyState.Text = 'Key saved (encrypted for your Windows account).'
        })
    $ui.CRemoveKey.Add_Click({ Remove-PCOptiClaudeKey; $script:ui.CKeyState.Text = 'Key removed.' })
    $ui.CPreview.Add_Click({ $script:ui.CDetail.Text = ConvertTo-Json -InputObject (Get-PCOptiSystemSummary) -Depth 6 })
    $ui.CCopy.Add_Click({ $n = Copy-PCOptiSummary; Set-PCOptiGuiStatus "Copied ($n characters). Paste it into a chat in the Claude app." })
    $ui.CAsk.Add_Click({
            if (-not (Test-PCOptiClaudeKey)) { Show-PCOptiMessage 'Save an Anthropic API key first (console.anthropic.com > API keys), or use "Copy for Claude app".' 'Ask Claude' | Out-Null; return }
            Start-PCOptiGuiJob -Button $script:ui.CAsk -Busy 'Asking Claude...' -Work { param($q) Invoke-PCOptiClaudeAnalysis -Question $q } -Arguments @($script:ui.CQuestion.Text) -Done {
                param($r, $err)
                if ($err -and -not $r) { Set-PCOptiGuiStatus $err; Show-PCOptiMessage $err 'Ask Claude' 'OK' 'Warning' | Out-Null; return }
                $x = @($r)[0]; $script:LastClaude = $x
                $script:ui.CSummary.Text = $x.Summary
                Set-PCOptiGridData $script:ui.FixGrid ($x.Fixes | Select-Object Number, Title, Kind, Risk, NeedsRestart, Why, Blocked)
                $script:ui.CAll.IsEnabled = [bool]@($x.Fixes | Where-Object { $_.Kind -ne 'manual' -and -not $_.Blocked })
                Set-PCOptiGuiStatus "Claude suggested $(@($x.Fixes).Count) fix(es). Apply all, or select one to see exactly what it does."
            }
        })
    $ui.FixGrid.Add_SelectionChanged({
            $sel = $script:ui.FixGrid.SelectedItem
            if (-not $sel -or -not $script:LastClaude) { return }
            $f = $script:LastClaude.Fixes | Where-Object { $_.Number -eq $sel.Number } | Select-Object -First 1
            $lines = @("$($f.Title)", '', "Why: $($f.Why)", "Risk: $($f.Risk)    Restart needed: $($f.NeedsRestart)", '')
            switch ($f.Kind) {
                'pcopti_tweak' { $lines += "Applies PC-Opti tweak: $($f.TweakId) (revert any time on the Tweaks tab)" }
                'powershell' { $lines += 'Runs:', $f.Command, '', 'Undo:', $(if ($f.Undo) { $f.Undo } else { '(none - use System Restore)' }) }
                'manual' { $lines += 'Do this yourself:', $f.Steps }
            }
            if ($f.Blocked) { $lines += '', "BLOCKED by PC-Opti's safety check: $($f.Blocked)" }
            $script:ui.CDetail.Text = $lines -join "`r`n"
            $script:ui.CRun.IsEnabled = ($f.Kind -ne 'manual') -and -not $f.Blocked
        })
    $ui.CRun.Add_Click({
            $sel = $script:ui.FixGrid.SelectedItem
            if (-not $sel) { return }
            $f = $script:LastClaude.Fixes | Where-Object { $_.Number -eq $sel.Number } | Select-Object -First 1
            $what = if ($f.Kind -eq 'powershell') { "This will run:`n`n$($f.Command)`n`nA restore point is made first." } else { "This will apply the PC-Opti tweak $($f.TweakId)." }
            if ((Show-PCOptiMessage "$($f.Title)`n`n$what`n`nRun it?" 'Run fix' 'YesNo' 'Warning') -ne 'Yes') { return }
            Start-PCOptiGuiJob -Button $script:ui.CRun -Busy "Running: $($f.Title)..." -Work { param($fix) Invoke-PCOptiFix -Fix $fix } -Arguments @($f) -Done {
                param($r, $err)
                $x = @($r)[0]
                $script:ui.CDetail.Text = $script:ui.CDetail.Text + "`r`n`r`n--- Result ---`r`n" + $(if ($x) { $x.Output } else { $err })
                Update-PCOptiTweakList
                Set-PCOptiGuiStatus $(if ($x -and $x.Ok) { 'Fix applied.' } else { 'The fix did not complete. See the details.' })
            }
        })
    $ui.CAll.Add_Click({
            $fixes = @($script:LastClaude.Fixes | Where-Object { $_.Kind -ne 'manual' -and -not $_.Blocked })
            if (-not $fixes) { return }
            $list = ($fixes | ForEach-Object { "- $($_.Title)" + $(if ($_.Kind -eq 'powershell') { "`n    runs: $($_.Command)" } else { "`n    PC-Opti tweak: $($_.TweakId)" }) }) -join "`n"
            if ((Show-PCOptiMessage "Apply these $($fixes.Count) fix(es)? A restore point is made first, and each one can be undone.`n`n$list" 'Apply all fixes' 'YesNo' 'Warning') -ne 'Yes') { return }
            Start-PCOptiGuiJob -Button $script:ui.CAll -Busy 'Applying Claude''s fixes...' -Work { param($a) Invoke-PCOptiAllFixes -Analysis $a } -Arguments @($script:LastClaude) -Done {
                param($r, $err)
                $script:ui.CDetail.Text = ((@($r) | ForEach-Object { "[$($_.Result)] $($_.Fix)`r`n$($_.Output)" }) -join "`r`n`r`n")
                Update-PCOptiTweakList
                Set-PCOptiGuiStatus "Applied $(@($r | Where-Object Result -eq 'Done').Count) fix(es). Restart if any of them asked for it."
            }
        })
    $ui.CUndo.Add_Click({
            $hist = @(Get-PCOptiFixHistory)
            $last = 0
            for ($i = $hist.Count; $i -ge 1; $i--) { if (-not $hist[$i - 1].Undone -and $hist[$i - 1].Undo) { $last = $i; break } }
            if (-not $last) { Set-PCOptiGuiStatus 'No fixes to undo.'; return }
            $f = $hist[$last - 1]
            if ((Show-PCOptiMessage "Undo '$($f.Title)'?`n`nRuns:`n$($f.Undo)" 'Undo fix' 'YesNo' 'Question') -ne 'Yes') { return }
            $r = Undo-PCOptiFix -Number $last
            $script:ui.CDetail.Text = $r.Output
            Set-PCOptiGuiStatus $(if ($r.Ok) { "Undid '$($f.Title)'." } else { 'Undo failed. See the details.' })
        })
    $ui.CIssue.Add_Click({
            $title = [Microsoft.VisualBasic.Interaction]::InputBox('Describe the PC-Opti problem in one line:', 'Report a PC-Opti bug', '')
            if (-not $title) { return }
            $mention = (Show-PCOptiMessage "Ask @claude to fix it?`n`nThis works if the Claude GitHub app is installed on the repo. The issue opens in your browser so you can review it before submitting." 'Report a bug' 'YesNo' 'Question') -eq 'Yes'
            $null = New-PCOptiGitHubIssue -Title $title -Description $script:ui.CQuestion.Text -MentionClaude:$mention
            Set-PCOptiGuiStatus 'Opened a pre-filled GitHub issue in your browser.'
        })

    # ---------- start ----------
    $ui.HwDetails.Add_Click({ $script:ui.Tabs.SelectedItem = $script:ui.MyPcTab })
    $ui.AutoRun.Add_Click({
            $msg = "Optimize everything will:`n`n- make a restore point`n- apply the recommended tweaks that work on this PC`n- set your monitors to their best refresh rate`n- turn on the game-profile watcher and automatic fan control (if set up)`n- switch to a faster DNS if one is clearly faster`n- update DLSS/FSR/XeSS in games without anti-cheat`n`nIt takes about a minute. Then it lists anything only the BIOS or you can fix. Go?"
            if ((Show-PCOptiMessage $msg 'Optimize everything' 'YesNo' 'Question') -ne 'Yes') { return }
            $script:ui.Tabs.SelectedItem = $script:ui.MyPcTab
            Start-PCOptiGuiJob -Button $script:ui.AutoRun -Busy 'Optimizing...' -ProgressFile (Get-PCOptiPath 'auto-progress.txt') -Work { Invoke-PCOptiAutoOptimize } -Done {
                param($r, $err)
                Set-PCOptiGridData $script:ui.AutoGrid $r
                Update-PCOptiTweakList; Update-PCOptiProfiles; & $script:UpdateFanService
                $done = @($r | Where-Object Result -in 'Done', 'Applied', 'Changed').Count
                $bios = @($r | Where-Object Result -eq 'Needs BIOS').Count
                $restart = @($r | Where-Object { $_.Step -like 'Tweak:*' -and $_.Result -eq 'Applied' }).Count
                Set-PCOptiGuiStatus ("Applied $done change(s)." + $(if ($bios) { " $bios item(s) need the BIOS: click Restart into BIOS." } else { '' }) + $(if ($restart) { ' Restart your PC to finish.' } else { '' }))
            }
        })
    $ui.BiosRestart.Add_Click({
            if ((Show-PCOptiMessage "Restart into the BIOS/UEFI setup in 10 seconds?`n`nSave your work first. In the BIOS, turn on XMP/EXPO and Resizable BAR (Above 4G Decoding + Re-Size BAR), then save and exit." 'Restart into BIOS' 'YesNo' 'Warning') -ne 'Yes') { return }
            try { Restart-PCOptiToBios } catch { Show-PCOptiMessage $_.Exception.Message 'Restart into BIOS' 'OK' 'Warning' | Out-Null }
        })
    $ui.HwRefresh.Add_Click({ Update-PCOptiCompatUi -Refresh; Set-PCOptiGuiStatus 'Hardware detected again.' })
    try { Update-PCOptiCompatUi -Refresh } catch { $ui.HwSummary.Text = "Couldn't read all hardware details: $($_.Exception.Message)" }
    Update-PCOptiTweakList
    Update-PCOptiProfiles
    Update-PCOptiBenchProcesses
    $refresh = New-Object System.Windows.Threading.DispatcherTimer
    $refresh.Interval = [TimeSpan]::FromSeconds(10)
    $refresh.Add_Tick({ try { Update-PCOptiWatcherText; & $script:UpdateFanService } catch { Write-Verbose $_ } })
    $refresh.Start()
    $script:FanJobRunning = $false; $script:CloseAfterFan = $false
    # Never quit while the fan test has fans under manual control.
    $window.Add_Closing({
            param($s, $e)
            if ($script:FanJobRunning) {
                $e.Cancel = $true
                $script:CloseAfterFan = $true
                Stop-PCOptiFanOptimizer
                Set-PCOptiGuiStatus 'Stopping the fan test first. The window closes once fans are back on automatic control...'
            }
        })
    $window.Add_Closed({ $refresh.Stop(); Close-PCOptiHardware })
    $null = $window.ShowDialog()
}
