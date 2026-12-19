# Run in a fresh pwsh -NoProfile -File session.
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '..\profile\Microsoft.PowerShell_profile.ps1')
$failures = [System.Collections.Generic.List[string]]::new()
function Test-Utility {
    param([string]$Name, [scriptblock]$Check)
    try {
        if (-not (& $Check)) { throw 'unexpected result' }
    }
    catch { $failures.Add("${Name}: $($_.Exception.Message)") }
}

$first = New-TemporaryFile
$second = New-TemporaryFile
$prior = $env:PWSH_UTILITIES_TEST
try {
    $env:PWSH_UTILITIES_TEST = 'sentinel'
    Test-Utility 'env lists variables without arguments' { (env) -ccontains 'PWSH_UTILITIES_TEST=sentinel' }
    Test-Utility 'env refuses arguments before listing variables' {
        $count = 0
        try { env FOO=test echo hello | ForEach-Object { $count++ } }
        catch { return $count -eq 0 }
        return $false
    }
    Test-Utility 'export preserves existing variable' {
        export PWSH_UTILITIES_TEST
        $env:PWSH_UTILITIES_TEST -ceq 'sentinel'
    }
    Test-Utility 'export preserves embedded equals signs' {
        export PWSH_UTILITIES_TEST=a=b
        $env:PWSH_UTILITIES_TEST -ceq 'a=b'
    }
    Test-Utility 'export rejects wildcards before changing variables' {
        try { export 'PWSH_UTILITIES_TEST=changed' 'PWSH_UTILITIES_TEST*=x' }
        catch { return $env:PWSH_UTILITIES_TEST -ceq 'a=b' }
        return $false
    }

    Set-Content -LiteralPath $first.FullName -Value (1..12)
    Set-Content -LiteralPath $second.FullName -Value (13..24)
    Test-Utility 'head default file count' { (head $first.FullName) -join ',' -eq (1..10 -join ',') }
    Test-Utility 'tail default file count' { (tail $first.FullName) -join ',' -eq (3..12 -join ',') }
    Test-Utility 'head multiple files' { (head -n 1 $first.FullName $second.FullName) -join ',' -eq '1,13' }
    Test-Utility 'tail multiple files' { (tail -n 1 $first.FullName $second.FullName) -join ',' -eq '12,24' }
    Test-Utility 'head stops upstream' {
        $seen = 0
        $items = 1..20 | ForEach-Object { $seen++; $_ } | head -n 2
        $seen -eq 2 -and $items[1] -is [int] -and $items[1] -eq 2
    }
    Test-Utility 'tail preserves objects' {
        $items = 1..20 | tail -n 2
        $items[0] -is [int] -and ($items -join ',') -eq '19,20'
    }
    Test-Utility 'which executable' { (which pwsh) -eq (Get-Command pwsh).Source }
    Test-Utility 'which function' { (which head) -match 'head.*Function' }
    Test-Utility 'which alias' { (which xdg-open) -match 'Alias.*open' }
    Test-Utility 'which missing command' {
        $ErrorActionPreference = 'Continue'
        which __pwsh_utilities_missing__ -ErrorAction SilentlyContinue 6>$null
        -not $?
    }
}
finally {
    $env:PWSH_UTILITIES_TEST = $prior
    Remove-Item -LiteralPath $first.FullName, $second.FullName
}
if ($failures.Count) { throw ($failures -join [Environment]::NewLine) }
