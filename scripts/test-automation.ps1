$ErrorActionPreference = 'Stop'
$env:PWSH_PROFILE_AUTOMATION = '1'
$env:BAT_THEME = 'custom'
$global:cleanupInvoked = $false
function global:Disable-LeanPromptAsyncRedraw { $global:cleanupInvoked = $true }
. (Join-Path $PSScriptRoot '..\profile\Microsoft.PowerShell_profile.ps1')
$module = Get-Module PwshProfile -ErrorAction Stop
if ($module.ExportedFunctions.ContainsKey('prompt') -or
    $module.ExportedFunctions.ContainsKey('TabExpansion2') -or
    $module.ExportedFunctions.ContainsKey('ssh') -or
    (& $module { $script:State.Prompt.Count -or $script:State.Session.IsInteractive })) {
    throw 'Automation mode initialized the interactive interface'
}
if ((Get-Command head).ModuleName -ne 'PwshProfile') { throw 'Automation mode lost utility commands' }
Remove-Module PwshProfile -Force
if ($cleanupInvoked) { throw 'Automation mode ran an unrelated prompt cleanup function' }
if ($env:BAT_THEME -cne 'custom') { throw 'Profile overwrote BAT_THEME' }
