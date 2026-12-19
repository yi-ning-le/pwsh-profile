# ============================================================
#  Aliases (common oh-my-zsh plugin style)
# ============================================================

# ---- Editor (bundled with Git for Windows) ----
Set-Alias vim 'C:\Program Files\Git\usr\bin\vim.exe'

# ---- Directory listing (handled by lsd) ----
# lsd = modern ls replacement: icons / color / tree view. If lsd is missing, calls fail directly.
foreach ($a in 'ls') { if (Test-Path "Alias:$a") { Remove-Item "Alias:$a" -Force } }
function ls {
    $options = @(
        if ($script:State.Session.IsInteractive -and $MyInvocation.PipelineLength -eq 1 -and
            $MyInvocation.Statement -notmatch '>') { '--icon'; 'always' }
        else { '--icon'; 'never'; '--color'; 'never' }
        switch ($MyInvocation.MyCommand.Name) {
            ll { '-l' }
            la { '-la' }
            lt { '--tree'; '--depth'; '2' }
        }
    )
    $paths = @($args)
    if (-not $paths.Count) { $paths = @('.') }
    $pipeline = { lsd --group-dirs first @options @paths }.GetSteppablePipeline($MyInvocation.CommandOrigin)
    try {
        $pipeline.Begin($false, $ExecutionContext)
        $pipeline.Process($null)
        $pipeline.End()
    }
    finally { $pipeline.Clean() }
}
foreach ($name in 'l','ll','la','lt') { Set-Item "Function:$name" ${function:ls} }

# ---- Directory navigation ----
if (Test-Path Alias:pwd) { Remove-Item Alias:pwd -Force }
function pwd { (Get-Location).Path.Replace('\', '/') }
function mkdir { New-Item -ItemType Directory -Path $args | Out-Null }
function .. { Set-Location .. }
function ... { Set-Location ../.. }
function .... { Set-Location ../../.. }

# ---- git (common omz git plugin aliases) ----
foreach ($name in 'gc','gcb','gp','gl') {
    if (Test-Path "Alias:$name") { Remove-Item "Alias:$name" -Force }
}
Set-Alias g git
$script:GitShortcuts = @{
    gst = 'status'; gss = 'status','-s'
    ga = 'add'; gaa = 'add','--all'
    gco = 'checkout'; gcb = 'checkout','-b'
    gb = 'branch'; gc = 'commit'; gcmsg = 'commit','-m'; gca = 'commit','-a'
    gp = 'push'; gl = 'pull'; gf = 'fetch'
    gd = 'diff'; gds = 'diff','--staged'
    glog = 'log','--oneline','--graph','--decorate'
    gloga = 'log','--oneline','--graph','--decorate','--all'
}

# A steppable pipeline connects native stdin and status directly to the calling pipeline.
# Keep simple functions so common PowerShell parameters cannot consume native flags.
foreach ($name in $script:GitShortcuts.Keys) {
    Set-Item "Function:$name" {
        begin {
            $arguments = @($script:GitShortcuts[$MyInvocation.MyCommand.Name]) + $args
            $pipeline = { git @arguments }.GetSteppablePipeline($MyInvocation.CommandOrigin)
            $pipeline.Begin($MyInvocation.ExpectingInput, $ExecutionContext)
        }
        process { $pipeline.Process($_) }
        end { $pipeline.End() }
        clean { if ($pipeline) { $pipeline.Clean() } }
    }
}

# ============================================================
#  Modern CLI replacements (resolve PATH at call time, avoid startup probing)
# ============================================================

# cat -> bat (syntax highlighting/line numbers); --paging=never prints like cat without entering a pager
foreach ($a in 'cat') { if (Test-Path "Alias:$a") { Remove-Item "Alias:$a" -Force } }
if ($null -eq $env:BAT_THEME) { $env:BAT_THEME = 'OneHalfDark' }
function cat {
    begin {
        $arguments = $args
        $pipeline = { bat --paging=never @arguments }.GetSteppablePipeline($MyInvocation.CommandOrigin)
        $pipeline.Begin($MyInvocation.ExpectingInput, $ExecutionContext)
    }
    process { $pipeline.Process($_) }
    end { $pipeline.End() }
    clean { if ($pipeline) { $pipeline.Clean() } }
}

# grep -> rg (ripgrep): faster, recursive by default, supports stdin and files/directories
Set-Alias grep rg

# find -> fd: parallel traversal, respects .gitignore, `fd <pattern> [path]` syntax. Also shadows the unrelated Windows find.exe.
Set-Alias find fd

# ---- curl/wget alias fix ----
# PowerShell aliases curl/wget to Invoke-WebRequest by default, which behaves very differently from the real tools.
# Remove aliases directly: curl resolves to real curl.exe (built into Win11); wget resolves via PATH if installed, otherwise remains undefined.
# Do not probe PATH with Get-Command; it scans the whole PATH (~25ms). Here we only check aliases, which is cheap.
foreach ($n in 'curl', 'wget') {
    if (Test-Path "Alias:$n") { Remove-Item "Alias:$n" -Force }
}
