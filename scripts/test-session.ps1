# Launch in a clean child so reload and module cleanup cannot affect the caller.
$ErrorActionPreference = 'Stop'
$WarningPreference = 'Stop'
$entry = Join-Path $PSScriptRoot '..\profile\Microsoft.PowerShell_profile.ps1'
Set-Alias grep Write-Output -Scope Global
. $entry
$module = Get-Module PwshProfile -ErrorAction Stop
$session = & $module { $script:State.Session }
if ($session.IsInteractive) { throw 'A script argument changed the host mode' }
$cases = @(
    @{ Args = '-NoExit','-Command','echo hi'; Interactive = $true }
    @{ Args = '-NonInteractive','-NoExit','-Command','echo hi'; Interactive = $false }
    @{ Args = '-CommandWithArgs','echo','-NoExit'; Interactive = $false }
    @{ Args = '-File','example.ps1','-noe'; Interactive = $false }
    @{ Args = '-EncodedCommand','payload'; Interactive = $false }
    @{ Args = '-NoLogo','example.ps1','-NoExit'; Interactive = $false }
    @{ Args = '-NoProfile'; Interactive = $true }
)
foreach ($case in $cases) {
    $actual = & $module { param($Arguments) Test-ProfileInteractiveHost -Arguments $Arguments } $case.Args
    if ($actual -ne $case.Interactive) { throw "Wrong mode for $($case.Args)" }
}
$env:PATH = "C:\profile-session-only;$env:PATH"
$expected = $env:PATH
reload -KeepPath 6>$null
if ($env:PATH -cne $expected) { throw 'reload -KeepPath changed the session PATH' }
Remove-Module PwshProfile -Force
foreach ($pair in @{ grep='Write-Output'; gc='Get-Content'; gcb='Get-Clipboard'; gp='Get-ItemProperty'; gl='Get-Location' }.GetEnumerator()) {
    if ((Get-Alias $pair.Key).Definition -ne $pair.Value) { throw "Alias not restored: $($pair.Key)" }
}
