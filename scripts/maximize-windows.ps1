#requires -Version 5.1
[CmdletBinding(DefaultParameterSetName = 'Arrange', PositionalBinding = $false)]
param(
    [Parameter(ParameterSetName = 'Arrange')]
    [ValidateNotNullOrEmpty()]
    [string] $Monitor = 'primary',

    [Parameter(ParameterSetName = 'Arrange')]
    [ValidateRange(1, 2147483647)]
    [int] $ProcessId,

    [Parameter(ParameterSetName = 'Arrange')]
    [switch] $Preview,

    [Parameter(Mandatory = $true, ParameterSetName = 'List')]
    [switch] $ListMonitors
)

$ErrorActionPreference = 'Stop'
try {
    if ([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT) {
        throw 'Run this script on the Windows computer whose desktop you want to arrange.'
    }
    if (-not [Environment]::UserInteractive -or [Diagnostics.Process]::GetCurrentProcess().SessionId -eq 0) {
        throw 'Run this script in the signed-in Windows desktop session.'
    }

    if (-not ('WindowLayoutSkill.Desktop' -as [type])) {
        $source = Get-Content -Raw -Encoding UTF8 -LiteralPath (Join-Path $PSScriptRoot 'WindowLayout.cs')
        Add-Type -TypeDefinition $source -ErrorAction Stop
    }

    if ($PSCmdlet.ParameterSetName -eq 'List') {
        $result = [ordered]@{ monitors = [WindowLayoutSkill.Desktop]::ListMonitors() }
    } else {
        $result = [WindowLayoutSkill.Desktop]::Run($Monitor, $ProcessId, $Preview.IsPresent)
    }
    ConvertTo-Json -InputObject $result -Depth 5 -Compress
    if ($PSCmdlet.ParameterSetName -eq 'Arrange' -and $result.failed -gt 0) { exit 2 }
    exit 0
} catch {
    [Console]::Error.WriteLine($_.Exception.GetBaseException().Message)
    exit 1
}
