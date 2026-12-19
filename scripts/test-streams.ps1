# Run in an isolated pwsh -NoProfile -File session.
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
$source = Join-Path $PSScriptRoot '..\profile\Microsoft.PowerShell_profile.ps1'
. $source
$failures = [Collections.Generic.List[string]]::new()
function Assert-StreamBehavior([bool]$Condition, [string]$Message) {
    if (-not $Condition) { $failures.Add($Message) }
}

foreach ($name in 'gc', 'gp', 'gl', 'gcb') {
    $resolved = Get-Command $name
    Assert-StreamBehavior ($resolved.ModuleName -eq 'PwshProfile') "$name resolved to $($resolved.Definition)"
}

$result = 'alpha','beta' | grep '^alpha' -
Assert-StreamBehavior ($result -ceq 'alpha' -and $LASTEXITCODE -eq 0) 'grep lost stdin'
$result = 'alpha','beta' | cat -
Assert-StreamBehavior (($result -join ',') -ceq 'alpha,beta') 'cat lost stdin'
$ran = $false
'alpha' | grep beta - && ($ran = $true) | Out-Null
Assert-StreamBehavior (-not $ran -and $LASTEXITCODE -eq 1) 'grep no match succeeded'
$missing = Join-Path $PSScriptRoot 'missing-profile-input-test'
grep beta $missing 2>$null
Assert-StreamBehavior (-not $? -and $LASTEXITCODE -eq 2) 'grep IO error reported success'
$command = ". '$($source.Replace("'", "''"))'; grep beta '$($missing.Replace("'", "''"))' 2>`$null"
pwsh -NoProfile -NonInteractive -Command $command
Assert-StreamBehavior ($LASTEXITCODE -ne 0) 'pwsh -Command reported success on grep error'
g --missing-option 2>$null
Assert-StreamBehavior (-not $? -and $LASTEXITCODE -ne 0) 'g reported success for invalid option'
find --missing-option 2>$null
Assert-StreamBehavior (-not $? -and $LASTEXITCODE -ne 0) 'find reported success for invalid option'
cat $missing 2>$null
Assert-StreamBehavior (-not $? -and $LASTEXITCODE -ne 0) 'cat reported success for missing input'
ls $missing 2>$null
Assert-StreamBehavior (-not $? -and $LASTEXITCODE -ne 0) 'ls reported success for missing input'
gst --missing-option 2>$null
Assert-StreamBehavior (-not $? -and $LASTEXITCODE -ne 0) 'gst reported success for invalid option'
function global:git {
    begin { $args | ConvertTo-Json -Compress -AsArray }
    process { if ($null -ne $_) { $_ } }
}
try {
    # PowerShell consumes unquoted -- when calling a function.
    Assert-StreamBehavior ((gcmsg 'two words' '--' 'foo bar') -ceq '["commit","-m","two words","--","foo bar"]') 'gcmsg changed arguments'
    Assert-StreamBehavior ((g -c a=b status) -ceq '["-c","a=b","status"]') 'g changed arguments'
    Assert-StreamBehavior ((gst) -ceq '["status"]') 'gst changed arguments'
    $result = 'one','two' | ga --pathspec-from-file=-
    Assert-StreamBehavior (($result -join ',') -ceq '["add","--pathspec-from-file=-"],one,two') 'ga lost stdin'
}
finally { Remove-Item Function:global:git }

Push-Location $PSScriptRoot
try {
    foreach ($name in 'ls','l','ll','la','lt') {
        $output = & $name 'test-streams.ps1' | Out-String
        Assert-StreamBehavior ($LASTEXITCODE -eq 0 -and $output -match 'test-streams.ps1' -and $output -notmatch '[\uE000-\uF8FF\x1B]') "$name failed or decorated pipeline output"
    }
}
finally { Pop-Location }
if ($failures.Count) { throw ($failures -join ', ') }
