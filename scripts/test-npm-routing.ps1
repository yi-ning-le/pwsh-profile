# Exercise the real wrapper and environment handling with no Node or project dependency.
$ErrorActionPreference = 'Stop'
$script:State = @{}
. (Join-Path $PSScriptRoot '..\profile\profile.d\20-node.ps1')

function Resolve-MiseNodeCli {
    param($CliName)
    [pscustomobject]@{ Mise = 'Invoke-TestMise'; Arguments = @('x', '--', 'node', $CliName) }
}
function Resolve-NodeScriptShell { 'mock bash.exe' }
function Invoke-TestMise { Get-TestCall $false $args }
function Invoke-JobProcess {
    param($FilePath, $ArgumentList)
    if ($FilePath -cne 'Invoke-TestMise') { throw 'job runner did not launch mise' }
    Get-TestCall $true $ArgumentList
}
function Get-TestCall {
    param($Job, $Arguments)
    if ($env:npm_config_script_shell -cne 'mock bash.exe' -or $env:MSYS_NO_PATHCONV -cne '1') {
        throw 'missing script environment'
    }
    [pscustomobject]@{ Job = $Job; Arguments = $Arguments }
}

function Assert-Route {
    param([bool]$Job, [string[]]$Tokens, [string]$Command = 'npm')
    $before = @($env:npm_config_script_shell, $env:MSYS_NO_PATHCONV)
    $result = & $Command @Tokens
    if ($before[0] -cne $env:npm_config_script_shell -or $before[1] -cne $env:MSYS_NO_PATHCONV) {
        throw "$Command leaked its environment"
    }
    if ($result.Job -ne $Job) { throw "Wrong route for $Command $Tokens (expected jrun=$Job)" }
    $expected = @('x', '--', 'node', "$Command-cli.js") + $Tokens
    if ((ConvertTo-Json -Compress -InputObject $result.Arguments) -cne (ConvertTo-Json -Compress -InputObject $expected)) {
        throw "Changed arguments for $Command $Tokens"
    }
}

Assert-Route $true @('run', 'build')
Assert-Route $true @('--prefix', 'my project', 'run', 'build', '--', '', 'a b', 'quote"inside')
Assert-Route $true @('--silent', '-w', 'web', '--workspace', 'api', 'run-script', 'test')
Assert-Route $true @('--prefix=app', '--workspaces', '--if-present', 'run', 'lint')
Assert-Route $true @('--loglevel', 'warn', 'run', 'dev')
Assert-Route $true @('--', 'run', 'dev')
Assert-Route $false @('--')
Assert-Route $false @('install', 'run')
Assert-Route $false @('--prefix', 'run', 'ci')
Assert-Route $false @('-w', 'run-script', 'test')
Assert-Route $false @('--silent', 'exec', '--', 'run')
Assert-Route $false @()
Assert-Route $true @('--yes', 'tool') 'npx'
