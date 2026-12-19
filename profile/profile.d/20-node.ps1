# ---- Node toolchain (mise shims on PATH; npm/npx run through mise and the job runner) ----
# `npm` and `npx` skip the npm.cmd/npx.cmd batch wrappers: `mise x` resolves node for the current
# directory (installing a pinned version when needed) and runs npm-cli.js / npx-cli.js directly, so
# no cmd.exe batch layer sits between Ctrl+C and node. `npm run`, `npm run-script`, and every `npx`
# invocation execute under the Job Object runner. For the duration of a call, npm scripts run in Git
# Bash with MSYS path conversion disabled; the session environment is restored afterwards.
$script:State.Node = @{
    Mise = $null
    ScriptShell = $null
}

function Resolve-NodeScriptShell {
    if ($env:npm_config_script_shell) { return $env:npm_config_script_shell }
    if ($null -ne $script:State.Node.ScriptShell) { return $script:State.Node.ScriptShell }

    $shell = ''
    $git = Get-Command git.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($git) {
        $directory = Split-Path -Parent $git.Source
        for ($depth = 0; $depth -lt 3 -and $directory; $depth++) {
            $candidate = Join-Path $directory 'bin\bash.exe'
            if ([System.IO.File]::Exists($candidate)) { $shell = $candidate; break }
            $directory = Split-Path -Parent $directory
        }
    }
    if (-not $shell) { Write-Warning 'Git Bash was not found; npm scripts will run under cmd.exe.' }
    $script:State.Node.ScriptShell = $shell
    $shell
}

function Resolve-MiseNodeCli {
    param([Parameter(Mandatory)][string] $CliName)

    if (-not $script:State.Node.Mise) {
        $script:State.Node.Mise = if ($env:PWSH_MISE_PATH) {
            $env:PWSH_MISE_PATH
        }
        else {
            (Resolve-PwshNativeCommand -Name 'mise').Source
        }
    }
    $mise = $script:State.Node.Mise

    $nodeExe = @(& $mise x -- node -p 'process.execPath' | Where-Object { "$_".Trim() }) | Select-Object -Last 1
    if ($global:LASTEXITCODE -ne 0 -or -not $nodeExe) {
        throw "mise could not resolve node for $PWD"
    }
    $cli = Join-Path (Split-Path -Parent "$nodeExe".Trim()) "node_modules\npm\bin\$CliName"
    if (-not [System.IO.File]::Exists($cli)) {
        throw "$CliName not found next to node: $cli"
    }

    [pscustomobject]@{
        Mise = $mise
        Arguments = [string[]]@('x', '--', 'node', $cli)
    }
}

function Test-NpmRunCommand {
    param([string[]] $Tokens)

    # Inspect only the global option prefix. A package, option value or script
    # argument named "run" must not reclassify another npm command.
    for ($i = 0; $i -lt $Tokens.Count; $i++) {
        $token = $Tokens[$i]
        if ($token -eq '--') {
            return $i + 1 -lt $Tokens.Count -and $Tokens[$i + 1] -in 'run', 'run-script'
        }
        if (-not $token.StartsWith('-')) { return $token -in 'run', 'run-script' }
        # --key=value is self-contained. Skip separate values for common npm
        # options, including repeated workspace selectors.
        if ($token -in @(
            '-w', '--workspace', '--prefix', '--registry', '--scope', '--cache',
            '--userconfig', '--globalconfig', '--loglevel', '--logs-dir',
            '--script-shell', '--node-options', '--omit', '--include', '--tag',
            '--proxy', '--https-proxy', '--cafile', '--access', '--otp'
        )) {
            $i++
        }
    }
    return $false
}

# A shared steppable proxy keeps stdin and native failure status intact without
# interpreting CLI flags as PowerShell common parameters.
foreach ($cli in 'npm', 'npx') {
    Set-Item "Function:$cli" {
        begin {
            $pipeline = $scriptShell = $null
            $name = $MyInvocation.MyCommand.Name
            $useJobRunner = $name -eq 'npx' -or (Test-NpmRunCommand -Tokens $args)
            $resolved = Resolve-MiseNodeCli -CliName "$name-cli.js"
            $cliArguments = [string[]]($resolved.Arguments + $args)
            $oldScriptShell = $env:npm_config_script_shell
            $oldPathConversion = $env:MSYS_NO_PATHCONV
            $scriptShell = Resolve-NodeScriptShell
            if ($scriptShell) {
                $env:npm_config_script_shell = $scriptShell
                $env:MSYS_NO_PATHCONV = '1'
            }
            $invoke = if ($useJobRunner) {
                { Invoke-JobProcess -FilePath $resolved.Mise -ArgumentList $cliArguments }
            }
            else {
                { & $resolved.Mise @cliArguments }
            }
            $pipeline = $invoke.GetSteppablePipeline($MyInvocation.CommandOrigin)
            $pipeline.Begin($MyInvocation.ExpectingInput, $ExecutionContext)
        }
        process { $pipeline.Process($_) }
        end { $pipeline.End() }
        clean {
            try { if ($pipeline) { $pipeline.Clean() } }
            finally {
                if ($scriptShell) {
                    $env:npm_config_script_shell = $oldScriptShell
                    $env:MSYS_NO_PATHCONV = $oldPathConversion
                }
            }
        }
    }
}
