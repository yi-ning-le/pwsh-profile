param([switch] $ForceInteractive)

$script:State = @{
    SchemaVersion = 1
    Session = @{}
    Prompt = @{}
    Completion = @{}
    Resources = @{
        Stopped = $false
        PriorAliases = @{}
        DefaultTabExpansion2 = $null
        RestoreCallerState = $null
    }
}

foreach ($alias in @(Get-Alias -Name 'ls', 'pwd', 'cat', 'curl', 'wget', 'gc', 'gp', 'gl', 'gcb', 'g', 'grep', 'find' -ErrorAction SilentlyContinue)) {
    $script:State.Resources.PriorAliases[$alias.Name] = @{
        Definition = $alias.Definition
        Description = $alias.Description
        Options = $alias.Options
    }
}

function Stop-PwshProfileRuntime {
    if ($script:State.Resources.Stopped) { return }
    $script:State.Resources.Stopped = $true

    if ((Get-Command Disable-LeanPromptAsyncRedraw -CommandType Function -ErrorAction SilentlyContinue).ModuleName -eq 'PwshProfile') {
        Disable-LeanPromptAsyncRedraw
    }

    $completion = $script:State.Completion
    if ($completion.CompletionPrewarmSubscriptionId) {
        $subscriber = Get-EventSubscriber -SubscriptionId $completion.CompletionPrewarmSubscriptionId -ErrorAction SilentlyContinue
        if ($subscriber) {
            $actionJob = $subscriber.Action
            Unregister-Event -SubscriptionId $subscriber.SubscriptionId -Force -ErrorAction SilentlyContinue
            if ($actionJob) { Remove-Job -Job $actionJob -Force -ErrorAction SilentlyContinue }
        }
    }
    if ($completion.CompletionPrewarmJobId) {
        Remove-Job -Id $completion.CompletionPrewarmJobId -Force -ErrorAction SilentlyContinue
    }

    if ($script:State.Resources.RestoreCallerState) {
        & $script:State.Resources.RestoreCallerState `
            $script:State.Resources.PriorAliases `
            $script:State.Resources.DefaultTabExpansion2
    }
}

$ExecutionContext.SessionState.Module.OnRemove = { Stop-PwshProfileRuntime }

# Only host switches affect the session. Stop before script or command arguments.
function Test-ProfileInteractiveHost {
    param([string[]] $Arguments)
    $noExit = $false
    for ($i = 0; $i -lt $Arguments.Count; $i++) {
        $arg = $Arguments[$i]
        if ($arg -notmatch '^[-/]') { return $noExit }
        $option = $arg.TrimStart('-', '/').ToLowerInvariant()
        if ($option.StartsWith('noni')) { return $false }
        if ($option.StartsWith('noe')) { $noExit = $true }
        if ($option -in 'executionpolicy','ep','ex','inputformat','inp','outputformat','o','of',
                'workingdirectory','wd','configurationname','config','settingsfile','windowstyle','w','custompipename') {
            $i++
            continue
        }
        if ($option -in 'cwa','ec','' -or 'commandwithargs'.StartsWith($option) -or
            'file'.StartsWith($option) -or 'encodedcommand'.StartsWith($option)) { return $noExit }
    }
    return $true
}

$script:State.Session.Automation = -not $ForceInteractive -and $env:PWSH_PROFILE_AUTOMATION -eq '1'
$script:State.Session.IsInteractive = $ForceInteractive -or (
    -not $script:State.Session.Automation -and
    $Host.Name -eq 'ConsoleHost' -and
    -not [Console]::IsInputRedirected -and
    -not [Console]::IsOutputRedirected -and
    (Test-ProfileInteractiveHost -Arguments ([Environment]::GetCommandLineArgs() | Select-Object -Skip 1))
)
if ($script:State.Session.IsInteractive) {
    $script:State.Resources.DefaultTabExpansion2 =
        (Get-Command TabExpansion2 -CommandType Function -ErrorAction SilentlyContinue).ScriptBlock
}

$profileParts = @(
    '15-job-object.ps1',
    '20-node.ps1',
    '25-icons.ps1'
    if (-not $script:State.Session.Automation) { '10-prompt.ps1' }
    if ($script:State.Session.IsInteractive) {
        '30-psreadline.ps1'
        '35-terminal.ps1'
        '40-completion.ps1'
    }
    '50-aliases.ps1',
    '60-utils.ps1'
)

foreach ($profilePart in $profileParts) {
    $profilePartPath = Join-Path $PSScriptRoot $profilePart
    if (-not (Test-Path -LiteralPath $profilePartPath)) {
        Write-Warning "PowerShell profile part not found: $profilePartPath"
        continue
    }

    try {
        . $profilePartPath
    }
    catch {
        Write-Warning "PowerShell profile part failed: $profilePartPath"
        Write-Warning $_.Exception.Message
    }
}

$publicFunctions = @(
    'prompt', 'TabExpansion2', 'Set-LeanPromptSymbolSet', 'Test-LeanPromptGlyphs'
    'Invoke-JobProcess', 'jrun'
    'npm', 'npx'
    'ssh', 'Reset-Terminal'
    'icons'
    'ls', 'l', 'll', 'la', 'lt'
    'pwd', 'mkdir', '..', '...', '....'
    'gst', 'gss', 'ga', 'gaa', 'gco', 'gcb', 'gb', 'gc', 'gcmsg', 'gca'
    'gp', 'gl', 'gf', 'gd', 'gds', 'glog', 'gloga'
    'cat'
    'which', 'whereis', 'touch', 'mkcd', 'head', 'tail'
    'export', 'env', 'open', 'df', 'Update-Path'
)

Export-ModuleMember -Function $publicFunctions -Alias 'grep', 'find', 'g', 'xdg-open', 'refreshenv', 'vim'
