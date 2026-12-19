$ErrorActionPreference = 'Stop'
$script:State = @{}
. (Join-Path $PSScriptRoot '..\profile\profile.d\15-job-object.ps1')
. (Join-Path $PSScriptRoot '..\profile\profile.d\20-node.ps1')
if (-not $env:PWSH_JRUN_PATH) {
    $script:State.JobRunner.Executable = Join-Path (Split-Path $PROFILE) 'profile.d\job-runner\jrun.exe'
}

# Use pwsh as a deterministic CLI, including through the real Windows job runner.
function Resolve-MiseNodeCli {
    param($CliName)
    [pscustomobject]@{ Mise = (Join-Path $PSHOME 'pwsh.exe'); Arguments = $script:Probe }
}
function Resolve-NodeScriptShell { 'mock bash.exe' }

foreach ($exitCode in 23, 0) {
    foreach ($route in 'jrun', 'Invoke-JobProcess', 'npm', 'npm run', 'npx') {
        $command = $route.Split(' ')[0]
        foreach ($piped in $true, $false) {
            $read = if ($piped) { '[Console]::In.ReadToEnd().Trim()' } else { '"direct"' }
            $script:Probe = @('-NoProfile', '-CommandWithArgs', "$read; exit $exitCode")
            $tokens = switch ($route) {
                'jrun' { @('pwsh') + $script:Probe }
                'Invoke-JobProcess' { 'pwsh', $script:Probe }
                'npm' { 'test' }
                'npm run' { 'run', 'test' }
                'npx' { 'tool' }
            }
            if ($piped) {
                $output = 'first', 'two words' | & $command @tokens
                $success = $?
                $expected = 'first,two words'
            }
            else {
                $output = & $command @tokens
                $success = $?
                $expected = 'direct'
            }
            if (($output -join ',') -cne $expected -or $LASTEXITCODE -ne $exitCode -or $success -ne ($exitCode -eq 0)) {
                throw "$route (piped=$piped) expected [$expected], exit $exitCode. Got [$output], exit $LASTEXITCODE, success=$success"
            }
        }
    }
}
