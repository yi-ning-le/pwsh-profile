# ============================================================
#  coreutils names (Linux muscle memory: PowerShell lacks these names or gives them different behavior)
# ============================================================

# which: print the actual command path (like Linux which, not PS where = Where-Object)
function which {
    param([Parameter(Mandatory, ValueFromRemainingArguments)][string[]]$Name)
    foreach ($n in $Name) {
        $c = Get-Command -Name ([WildcardPattern]::Escape($n)) -ErrorAction SilentlyContinue
        if (-not $c) {
            $PSCmdlet.WriteError([System.Management.Automation.ErrorRecord]::new(
                [System.Management.Automation.CommandNotFoundException]::new("which: ${n}: not found"),
                'CommandNotFound', 'ObjectNotFound', $n))
            continue
        }
        switch ($c.CommandType) {
            'Application'    { $c.Source }
            'ExternalScript' { $c.Source }
            'Alias'          { "$($c.Name): Alias -> $($c.Definition)" }
            default          { "$($c.Name): $($c.CommandType)" }
        }
    }
}

# whereis: list all command locations (aliases/functions/every PATH exe), like a show-all-matches whereis
function whereis {
    param([Parameter(Mandatory, ValueFromRemainingArguments)][string[]]$Name)
    foreach ($n in $Name) {
        $cmds = Get-Command $n -All -ErrorAction SilentlyContinue
        if (-not $cmds) { Write-Host "whereis: ${n}: not found" -ForegroundColor Yellow; continue }
        $loc = foreach ($c in $cmds) {
            switch ($c.CommandType) {
                'Application' { $c.Source }
                'Alias'       { "alias->$($c.Definition)" }
                'Function'    { 'function' }
                default       { [string]$c.CommandType }
            }
        }
        "${n}: " + ($loc -join '  ')
    }
}

# touch: create files when missing, otherwise update timestamps
function touch {
    param([Parameter(Mandatory, ValueFromRemainingArguments)][string[]]$Path)
    foreach ($p in $Path) {
        if (Test-Path -LiteralPath $p) { (Get-Item -LiteralPath $p).LastWriteTime = Get-Date }
        else { New-Item -ItemType File -Path $p | Out-Null }
    }
}

# mkcd: create a directory and enter it
function mkcd {
    param([Parameter(Mandatory)][string]$Path)
    New-Item -ItemType Directory -Force -Path $Path | Out-Null
    Set-Location -LiteralPath $Path
}

# head / tail: usage head [-n N] [file]; pipeline ... | head; tail also supports -f follow
function head {
    [CmdletBinding(PositionalBinding = $false, DefaultParameterSetName = 'Pipeline')]
    param(
        [ValidateRange(0, [int]::MaxValue)][int]$n = 10,
        [Parameter(ParameterSetName = 'Files', Position = 0, ValueFromRemainingArguments)][string[]]$Path,
        [Parameter(ParameterSetName = 'Pipeline', ValueFromPipeline)][AllowNull()][object]$InputObject
    )
    begin {
        $selector = $null
        if ($Path) {
            foreach ($p in $Path) { Get-Content -LiteralPath $p -TotalCount $n }
        }
        elseif ($MyInvocation.ExpectingInput) {
            # Let Select-Object stop the upstream producer as soon as N items arrive.
            $selector = { Select-Object -First $n }.GetSteppablePipeline()
            $selector.Begin($PSCmdlet)
        }
    }
    process { if ($selector) { $selector.Process($InputObject) } }
    end { if ($selector) { $selector.End() } }
    clean { if ($selector) { $selector.Clean() } }
}
function tail {
    [CmdletBinding(PositionalBinding = $false, DefaultParameterSetName = 'Pipeline')]
    param(
        [ValidateRange(0, [int]::MaxValue)][int]$n = 10,
        [Parameter(ParameterSetName = 'Files')][switch]$f,
        [Parameter(ParameterSetName = 'Files', Position = 0, ValueFromRemainingArguments)][string[]]$Path,
        [Parameter(ParameterSetName = 'Pipeline', ValueFromPipeline)][AllowNull()][object]$InputObject
    )
    begin {
        $selector = $null
        if ($f -and $Path.Count -ne 1) { throw 'tail -f requires exactly one file' }
        if ($Path) {
            foreach ($p in $Path) { Get-Content -LiteralPath $p -Tail $n -Wait:$f }
        }
        elseif ($MyInvocation.ExpectingInput) {
            $selector = { Select-Object -Last $n }.GetSteppablePipeline()
            $selector.Begin($PSCmdlet)
        }
    }
    process { if ($selector) { $selector.Process($InputObject) } }
    end { if ($selector) { $selector.End() } }
    clean { if ($selector) { $selector.Clean() } }
}

# export NAME=value: set environment variables (like bash export)
function export {
    param([Parameter(Mandatory, ValueFromRemainingArguments)][string[]]$Assignment)
    foreach ($a in $Assignment) {
        if ($a -cnotmatch '\A[A-Za-z_][A-Za-z0-9_]*(?:=|\z)') { throw 'export expects NAME or NAME=value' }
    }
    foreach ($a in $Assignment) {
        # PowerShell environment variables are already exported to child processes.
        if (-not $a.Contains('=')) { continue }
        $k, $v = $a -split '=', 2
        Set-Item -LiteralPath "env:$k" -Value $v
    }
}

# env: list all environment variables (NAME=value)
function env {
    if ($args.Count) { throw 'env only lists variables and accepts no arguments' }
    Get-ChildItem Env: | ForEach-Object { "$($_.Name)=$($_.Value)" }
}

# open / xdg-open: open files or directories with the default app (open . = current directory)
function open { param([Parameter(ValueFromRemainingArguments)][string[]]$Path) if ($Path) { Invoke-Item -Path $Path } else { Invoke-Item . } }
Set-Alias xdg-open open

# df: disk usage overview
function df { Get-Volume | Where-Object DriveLetter | Sort-Object DriveLetter }

# refreshenv / Update-Path: reread PATH from the registry into the current session (no terminal restart after installing software)
function Update-Path {
    $env:PATH = ([Environment]::GetEnvironmentVariable('Path', 'Machine'),
                 [Environment]::GetEnvironmentVariable('Path', 'User')) -join ';'
}
Set-Alias refreshenv Update-Path
