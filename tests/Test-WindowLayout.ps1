#requires -Version 5.1
# Run on an interactive Windows desktop. Only the disposable fixture process is selected.
param(
    [string] $SkillPath = (Join-Path $PSScriptRoot '../scripts/maximize-windows.ps1'),
    [string] $Engine = 'powershell.exe'
)

$ErrorActionPreference = 'Stop'
$skill = (Resolve-Path -LiteralPath $SkillPath).Path
$enginePath = (Get-Command $Engine -CommandType Application | Select-Object -First 1).Source
$fixtureScript = Join-Path $PSScriptRoot 'New-FixtureWindows.ps1'
$manifestPath = Join-Path ([IO.Path]::GetTempPath()) ("window-fixture-{0}.xml" -f [guid]::NewGuid())

Add-Type -AssemblyName System.Windows.Forms
if (-not ('FixtureProbe' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class FixtureProbe {
    [StructLayout(LayoutKind.Sequential)] public struct Rect { public int Left, Top, Right, Bottom; }
    [DllImport("user32.dll")] public static extern IntPtr SetThreadDpiAwarenessContext(IntPtr context);
    [DllImport("user32.dll")] public static extern bool IsZoomed(IntPtr window);
    [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr window);
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr window, out Rect rect);
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr window, out uint owner);
}
'@
}

function Assert-That([bool] $Condition, [string] $Message) {
    if (-not $Condition) { throw $Message }
}

function Read-Windows($Fixture) {
    foreach ($record in $Fixture.windows) {
        $handle = [IntPtr]([long]$record.handle)
        [uint32]$owner = 0
        [void][FixtureProbe]::GetWindowThreadProcessId($handle, [ref]$owner)
        Assert-That ($owner -eq $Fixture.processId) "Fixture window $($record.role) closed or changed owner."
        $rect = [FixtureProbe+Rect]::new()
        Assert-That ([FixtureProbe]::GetWindowRect($handle, [ref]$rect)) "Could not inspect $($record.role)."
        [pscustomobject]@{
            role = $record.role
            monitor = [System.Windows.Forms.Screen]::FromHandle($handle).DeviceName
            maximized = [FixtureProbe]::IsZoomed($handle)
            minimized = [FixtureProbe]::IsIconic($handle)
            rect = @($rect.Left, $rect.Top, $rect.Right, $rect.Bottom)
        }
    }
}

function Invoke-Skill([string[]] $Options, [int] $ExpectedExit = 0) {
    $tokens = @('-NoLogo', '-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', $skill) + $Options
    $start = [Diagnostics.ProcessStartInfo]::new()
    $start.FileName = $enginePath
    # All arguments are known switches, Windows paths, or display/process identifiers.
    $start.Arguments = ($tokens | ForEach-Object { '"{0}"' -f $_ }) -join ' '
    $start.UseShellExecute = $false
    $start.CreateNoWindow = $true
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    $command = [Diagnostics.Process]::Start($start)
    try {
        $outputTask = $command.StandardOutput.ReadToEndAsync()
        $errorTask = $command.StandardError.ReadToEndAsync()
        Assert-That ($command.WaitForExit(30000)) "Command timed out: $Options"
        $output = $outputTask.GetAwaiter().GetResult()
        $errors = $errorTask.GetAwaiter().GetResult()
        Assert-That ($command.ExitCode -eq $ExpectedExit) "Exit $($command.ExitCode) for $Options. $errors $output"
        if ($ExpectedExit -eq 0) { $output | ConvertFrom-Json }
    } finally {
        if (-not $command.HasExited) { $command.Kill(); $command.WaitForExit() }
        $command.Dispose()
    }
}

function Confirm-Candidates($Report, $Fixture) {
    $expected = @($Fixture.windows | Where-Object role -ne 'fixed' | ForEach-Object { [long]$_.handle } | Sort-Object)
    Assert-That ($Report.matched -eq $expected.Count) "Expected $($expected.Count) candidates, found $($Report.matched)."
    Assert-That ($Report.skippedUnsupported -eq 1) 'The fixed window must be counted as unsupported.'
    $actual = foreach ($item in $Report.windows) {
        Assert-That ($item.processId -eq $Fixture.processId) 'The process filter selected a foreign window.'
        [Convert]::ToInt64($item.handle, 16)
    }
    Assert-That (($expected -join ',') -eq (($actual | Sort-Object) -join ',')) 'Reported window handles differ from the fixture.'
}

function Test-Apply($Fixture, [string] $Selector, [string] $Destination) {
    $before = @(Read-Windows $Fixture)
    $expectedChanges = @($before | Where-Object {
        $_.role -ne 'fixed' -and ($_.minimized -or -not $_.maximized -or $_.monitor -ne $Destination)
    }).Count
    $report = Invoke-Skill @('-ProcessId', $Fixture.processId, '-Monitor', $Selector)
    Confirm-Candidates $report $Fixture
    Assert-That ($report.target -eq $Destination -and $report.failed -eq 0) 'The skill did not reach the requested target.'
    Assert-That ($report.changed -eq $expectedChanges) "Expected $expectedChanges changed, got $($report.changed)."
    Assert-That ($report.alreadyMaximized -eq ($report.matched - $expectedChanges)) 'Incorrect already-maximized count.'
    foreach ($window in (Read-Windows $Fixture)) {
        if ($window.role -eq 'fixed') {
            $old = $before | Where-Object role -eq 'fixed'
            Assert-That (($old | ConvertTo-Json -Compress) -eq ($window | ConvertTo-Json -Compress)) 'The fixed window changed.'
        } else {
            $reached = $window.maximized -and -not $window.minimized -and $window.monitor -eq $Destination
            Assert-That $reached "Unexpected window state for $($window.role): $($window | ConvertTo-Json -Compress)"
        }
    }
    "Verified $Destination, $expectedChanges changed and $($report.alreadyMaximized) already maximized."
}

$startup = @('-NoLogo', '-NoProfile', '-NonInteractive', '-STA', '-ExecutionPolicy', 'Bypass',
             '-File', ('"{0}"' -f $fixtureScript), '-Manifest', ('"{0}"' -f $manifestPath))
$fixtureHost = (Get-Command powershell.exe -CommandType Application | Select-Object -First 1).Source
$previousDpi = [FixtureProbe]::SetThreadDpiAwarenessContext([IntPtr](-4))
if ($previousDpi -eq [IntPtr]::Zero) { $previousDpi = [FixtureProbe]::SetThreadDpiAwarenessContext([IntPtr](-3)) }
$process = $null
try {
    $process = Start-Process $fixtureHost -ArgumentList $startup -WindowStyle Hidden -PassThru
    $deadline = [DateTime]::UtcNow.AddSeconds(15)
    while (-not [IO.File]::Exists($manifestPath)) {
        Assert-That (-not $process.HasExited) 'The fixture exited before creating its windows.'
        Assert-That ([DateTime]::UtcNow -lt $deadline) 'Timed out waiting for fixture windows.'
        Start-Sleep -Milliseconds 100
    }
    $fixture = Import-Clixml -LiteralPath $manifestPath
    Assert-That ($fixture.processId -eq $process.Id) 'The fixture is not the process launched by this test.'
    $before = @(Read-Windows $fixture)
    foreach ($window in $before) {
        $spec = $fixture.windows | Where-Object role -eq $window.role
        Assert-That ($window.monitor -eq $spec.source) "Unexpected initial monitor for $($window.role)."
        Assert-That ($window.minimized -eq ($window.role -like 'minimized*')) "Unexpected initial minimized state for $($window.role)."
        if (-not $window.minimized) {
            Assert-That ($window.maximized -eq ($window.role -in 'maximized','already')) "Unexpected initial maximized state for $($window.role)."
        }
    }

    $monitors = @( (Invoke-Skill @('-ListMonitors')).monitors )
    Assert-That ($monitors.Count -eq [System.Windows.Forms.Screen]::AllScreens.Count) 'Display count differs from Windows Forms.'
    $primary = @($monitors | Where-Object primary)
    Assert-That ($primary.Count -eq 1 -and $primary[0].device -eq $fixture.primary) 'Incorrect primary display.'
    $scope = @('-ProcessId', $fixture.processId)
    $preview = Invoke-Skill ($scope + @('-Monitor', 'primary', '-Preview'))
    Confirm-Candidates $preview $fixture
    $initialState = $before | ConvertTo-Json -Compress
    Assert-That ($initialState -eq ((Read-Windows $fixture) | ConvertTo-Json -Compress)) 'Preview changed the windows.'
    Invoke-Skill ($scope + @('-Monitor', 'missing-fixture-monitor')) -ExpectedExit 1
    Assert-That ($initialState -eq ((Read-Windows $fixture) | ConvertTo-Json -Compress)) 'An invalid selector changed the windows.'
    "Verified preview, invalid selector, and $($monitors.Count) display(s)."

    Test-Apply $fixture 'primary' $fixture.primary
    Test-Apply $fixture 'primary' $fixture.primary
    foreach ($monitor in ($monitors | Where-Object { -not $_.primary })) {
        Test-Apply $fixture $monitor.device $monitor.device
    }
} finally {
    if ($null -ne $process) {
        if (-not $process.HasExited) { $process.Kill(); $process.WaitForExit() }
        $process.Dispose()
    }
    [IO.File]::Delete($manifestPath)
    [IO.File]::Delete("$manifestPath.tmp")
    if ($previousDpi -ne [IntPtr]::Zero) { [void][FixtureProbe]::SetThreadDpiAwarenessContext($previousDpi) }
}
