# ---- Windows Job Object process runner ----
# The installer builds the native helper; profile startup and command execution never invoke Cargo.
$script:State.JobRunner = @{
    Executable = if ($env:PWSH_JRUN_PATH) {
        $env:PWSH_JRUN_PATH
    }
    else {
        Join-Path $PSScriptRoot 'job-runner\jrun.exe'
    }
}

function Resolve-PwshNativeCommand {
    param([Parameter(Mandatory)][string] $Name)

    $hasExtensionOrPath = [System.IO.Path]::GetExtension($Name) -or
        $Name.Contains([System.IO.Path]::DirectorySeparatorChar) -or
        $Name.Contains([System.IO.Path]::AltDirectorySeparatorChar)
    $candidates = if ($hasExtensionOrPath) {
        $Name
    }
    else {
        switch ($Name) {
            'node' { 'node.exe'; $Name; break }
            'npm' { 'npm.cmd'; $Name; break }
            default { "$Name.exe"; "$Name.cmd"; "$Name.bat"; $Name }
        }
    }

    foreach ($candidate in $candidates) {
        $command = Get-Command $candidate -CommandType Application, ExternalScript -ErrorAction SilentlyContinue |
            Select-Object -First 1
        if ($command) { return $command }
    }
    throw "Native command not found: $Name"
}

function Invoke-JobProcess {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory, Position = 0)][string] $FilePath,
        [Parameter(Position = 1, ValueFromRemainingArguments)][AllowEmptyCollection()][string[]] $ArgumentList = @(),
        [Parameter(ValueFromPipeline)] $InputObject
    )

    begin {
        $pipeline = $null
        $command = Resolve-PwshNativeCommand -Name $FilePath
        $target = $command.Source
        $targetArguments = @($ArgumentList)
        if ($command.CommandType -eq 'ExternalScript') {
            $targetArguments = @('-NoLogo', '-NoProfile', '-File', $target) + $targetArguments
            $target = (Resolve-PwshNativeCommand -Name 'pwsh').Source
        }

        $location = Get-Location
        if ($location.Provider.Name -ne 'FileSystem') {
            throw 'Invoke-JobProcess requires a FileSystem working directory.'
        }

        $runner = $script:State.JobRunner.Executable
        if (-not [System.IO.File]::Exists($runner)) {
            throw "jrun executable not found: $runner. Run scripts\install.ps1 to build and install it."
        }
        $pipeline = { & $runner $target @targetArguments }.GetSteppablePipeline($MyInvocation.CommandOrigin)
        $pipeline.Begin($MyInvocation.ExpectingInput, $ExecutionContext)
    }
    process { $pipeline.Process($InputObject) }
    end { $pipeline.End() }
    clean { if ($pipeline) { $pipeline.Clean() } }
}

function jrun {
    begin {
        $pipeline = $null
        if ($args.Count -eq 0) { throw 'usage: jrun <command> [arguments]' }
        $command = [string]$args[0]
        $arguments = [string[]]@($args | Select-Object -Skip 1)
        $pipeline = {
            Invoke-JobProcess -FilePath $command -ArgumentList $arguments
        }.GetSteppablePipeline($MyInvocation.CommandOrigin)
        $pipeline.Begin($MyInvocation.ExpectingInput, $ExecutionContext)
    }
    process { $pipeline.Process($_) }
    end { $pipeline.End() }
    clean { if ($pipeline) { $pipeline.Clean() } }
}
