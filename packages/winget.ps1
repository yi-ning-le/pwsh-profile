[CmdletBinding()]
param([switch] $CheckOnly)

$ErrorActionPreference = 'Stop'
$oldNativeErrorPreference = $PSNativeCommandUseErrorActionPreference
$PSNativeCommandUseErrorActionPreference = $false

$packages = @(
    @{ Id = 'Git.Git'; Name = 'Git' },
    @{ Id = 'lsd-rs.lsd'; Name = 'lsd' },
    @{ Id = 'sharkdp.bat'; Name = 'bat' },
    @{ Id = 'BurntSushi.ripgrep.MSVC'; Name = 'ripgrep' },
    @{ Id = 'sharkdp.fd'; Name = 'fd' },
    @{ Id = 'jdx.mise'; Name = 'mise' },
    @{ Id = 'rsteube.Carapace'; Name = 'Carapace' },
    @{ Id = 'Rustlang.Rustup'; Name = 'Rustup' }
)

try {
    foreach ($package in $packages) {
        if ($CheckOnly) {
            $exe = if ($package.Name -eq 'ripgrep') { 'rg.exe' } else { "$($package.Name).exe" }
            $command = Get-Command $exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
            [pscustomobject]@{ Id = $package.Id; Executable = $exe; Found = [bool]$command; Path = ${command}?.Source }
            continue
        }
        Write-Host "Installing $($package.Name) [$($package.Id)]"
        winget install --id $package.Id --exact --source winget --accept-package-agreements --accept-source-agreements --disable-interactivity
        $exitCode = $global:LASTEXITCODE
        if ($exitCode -ne 0) {
            throw "winget install failed for $($package.Name) [$($package.Id)] (exit $exitCode)"
        }
    }
}
finally {
    $PSNativeCommandUseErrorActionPreference = $oldNativeErrorPreference
}
