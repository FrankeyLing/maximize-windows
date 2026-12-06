#requires -Version 5.1
param([Parameter(Mandatory)][string] $Manifest)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using System.Windows.Forms;
public class FixtureForm : Form {
    protected override bool ShowWithoutActivation { get { return true; } }
    [DllImport("user32.dll")] public static extern IntPtr SetThreadDpiAwarenessContext(IntPtr context);
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr window, int command);
}
'@ -ReferencedAssemblies System.Windows.Forms,System.Drawing

if ([FixtureForm]::SetThreadDpiAwarenessContext([IntPtr](-4)) -eq [IntPtr]::Zero) {
    [void][FixtureForm]::SetThreadDpiAwarenessContext([IntPtr](-3))
}
$primary = [System.Windows.Forms.Screen]::PrimaryScreen
$sources = @([System.Windows.Forms.Screen]::AllScreens | Where-Object { -not $_.Primary })
if (-not $sources.Count) {
    $sources = @($primary)
}
$roles = @(
    'normal', 'maximized', 'minimized', 'minimizedFromMax', 'untitled',
    'already', 'minimizedAtTarget', 'minimizedFromMaxAtTarget', 'fixed'
)
$onPrimary = @('already', 'minimizedAtTarget', 'minimizedFromMaxAtTarget')
$initiallyMaximized = @('maximized', 'minimizedFromMax', 'minimizedFromMaxAtTarget', 'already')
$forms = @{}
$records = foreach ($role in $roles) {
    $index = $forms.Count
    $source = if ($role -in $onPrimary) { $primary } else { $sources[$index % $sources.Count] }
    $form = [FixtureForm]::new()
    $form.Text = if ($role -eq 'untitled') { '' } else { "Disposable window test - $role" }
    $form.StartPosition = 'Manual'
    if ($role -eq 'fixed') {
        $form.FormBorderStyle = 'FixedDialog'
        $form.MaximizeBox = $false
    }
    $bounds = $source.WorkingArea
    $form.SetBounds($bounds.Left + 50 + 8 * $index, $bounds.Top + 55 + 8 * $index, 290, 170)
    $form.Show()
    if ($role -in $initiallyMaximized) {
        [void][FixtureForm]::ShowWindow($form.Handle, 3)
    }
    if ($role -like 'minimized*') {
        [void][FixtureForm]::ShowWindow($form.Handle, 7)
    }
    $forms.Add($role, $form)
    [pscustomobject]@{
        role = $role
        handle = $form.Handle.ToInt64()
        source = $source.DeviceName
    }
}
$timer = [System.Windows.Forms.Timer]::new()
$timer.Interval = 400
$timer.add_Tick({
    $timer.Stop()
    $fixture = [pscustomobject]@{ processId = $PID; primary = $primary.DeviceName; windows = $records }
    $fixture | Export-Clixml -LiteralPath "$Manifest.tmp"
    [IO.File]::Move("$Manifest.tmp", $Manifest)
})
$timer.Start()
# Failsafe for interrupted test drivers: this only exits this own GUI process.
$lifetime = [System.Windows.Forms.Timer]::new()
$lifetime.Interval = 120000
$lifetime.add_Tick({ [System.Windows.Forms.Application]::Exit() })
$lifetime.Start()
[System.Windows.Forms.Application]::Run()
