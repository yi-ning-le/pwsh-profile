# Feature Reference

This document describes the behavior of the PowerShell profile in detail. The main [README](../README.md) is the quick-start guide; this file is the functional reference.

## Design Goals

The profile is designed around four priorities:

1. Keep startup and prompt rendering responsive.
2. Reproduce useful Zsh and powerlevel10k interaction patterns in native PowerShell.
3. Keep dependencies explicit instead of silently replacing missing tools with weaker fallbacks.
4. Keep behavior testable in isolated PowerShell processes.

The `profile/` tree is the source of truth. The installed profile is a synchronized copy created by `scripts/install.ps1`.

## Session Loading Model

`profile/Microsoft.PowerShell_profile.ps1` is the entrypoint. It classifies the current PowerShell process before loading profile parts.

The following parts load in every supported session:

- `15-job-object.ps1`: `jrun`, native command resolution, and discovery of the helper built by the installer.
- `20-node.ps1`: the `npm` and `npx` wrappers that run npm's CLI through `mise` and the job runner.
- `25-icons.ps1`: the on-demand Terminal-Icons helper.
- `50-aliases.ps1`: navigation shortcuts, Git aliases, and direct modern CLI wrappers.
- `60-utils.ps1`: Unix-style helper functions.

`10-prompt.ps1` supplies the classic prompt and background helpers. Set `PWSH_PROFILE_AUTOMATION=1` before launching an agent shell to skip this part and all interactive parts, even on a PTY. The automation startup benchmark measures this mode.

The following parts load only in an interactive, unredirected `ConsoleHost` session:

- `30-psreadline.ps1`: PSReadLine options, key bindings, and accepted-command tracking.
- `35-terminal.ps1`: SSH terminal recovery and manual reset.
- `40-completion.ps1`: path completion, interrupt handling, Carapace integration, and Git-aware path completion.

Interactive detection includes an unredirected `pwsh -NoExit -Command ...` session. Redirection or an explicit `-NonInteractive` suppresses these parts. A script argument named `-NoExit` has no effect on the host mode.

Each profile part is dot-sourced independently. A missing or failed part produces a warning without preventing later parts from loading.

## Prompt

### Layout

The prompt uses a two-line, powerlevel10k classic-inspired layout:

```text
<path> <git>                                      <toolchains> <duration>
❯
```

The first line keeps the current path and Git context on the left. Project toolchain versions and command duration are aligned on the right when the terminal is wide enough. Narrow terminals drop the right side before sacrificing the path or Git state.

The second-line arrow is green after a successful command and red after a failed or cancelled command. Prompt rendering preserves the caller's `LASTEXITCODE`.

### Symbol Sets

The default `classic` symbol set uses Nerd Font glyphs and Powerline separators. It preserves the intended p10k-style appearance.

For a plain-text session:

```powershell
Set-LeanPromptSymbolSet ascii
```

ASCII mode replaces private-use glyphs, including language icons, with readable text. `Test-LeanPromptGlyphs` prints every configured symbol, Unicode codepoint, and terminal cell width for troubleshooting.

### Path Display

Paths are normalized to forward slashes for display. The home directory is represented by `~`.

Project-root discovery recognizes these markers:

- `.git`
- `package.json`
- `go.mod`
- `Cargo.toml`
- `pyproject.toml`
- `.python-version`
- `.node-version`
- `.nvmrc`
- `*.sln`

The search is deliberately bounded and cached briefly. When a project root is found, the prompt preserves meaningful project context while shortening intermediate directories to fit the terminal.

### Git Branch Identity

Branch identity is refreshed synchronously when the current filesystem path changes. This makes the branch name available on the first prompt after `cd`, `Set-Location`, `Push-Location`, `Pop-Location`, or a custom function that changes location.

The profile also requests an immediate branch refresh after commands that can change branch identity, including:

- `git switch`
- `git checkout`
- `git branch -m`, `-M`, or `--move`
- the `g`, `gco`, `gcb`, and `gb` aliases where applicable

Git plumbing is used instead of reading `.git/HEAD` or `.git/refs` directly. This keeps branch detection compatible with both the traditional files ref backend and reftable.

The branch probe preserves these states:

- Attached HEAD: displays the branch name.
- Detached HEAD: displays the short commit hash.
- Unborn branch: displays the initial branch name before the first commit.
- Non-repository directory: displays no Git segment.

Normal attached branches and non-repository directories require one Git process. Detached and unborn states use a second plumbing query only when needed.

### Asynchronous Git Status

The branch name is synchronous, but the expensive working-tree status remains asynchronous. Prompt rendering never runs a synchronous `git status`.

The async updater collects:

- staged files
- modified files
- untracked files
- deleted files
- renamed files
- ahead and behind counts
- stash count
- conflicts
- rebase, merge, cherry-pick, and revert state

The display tokens are:

| Token | Meaning |
|---|---|
| `+N` | Staged files |
| `!N` | Modified files |
| `?N` | Untracked files |
| `xN` | Deleted files |
| `»N` | Renamed files |
| `⇡N` | Commits ahead |
| `⇣N` | Commits behind |
| `≡N` | Stash entries |
| `✖N` | Conflicts |

Operation names such as `rebasing`, `merging`, `cherry-picking`, and `reverting` appear as text.

Status is cached per exact working directory in a session-specific directory under `$env:LOCALAPPDATA\PowerShell\ProfileCache\AsyncGitStatus\<session-id>`. Every normal prompt cycle treats a repository entry as refreshable and queues at most one request for that prompt generation. Non-repository entries use a short negative TTL, and a lock file suppresses duplicate fallback updater processes.

When an entry is missing or stale, a hidden `pwsh` process runs the source-controlled updater script. Cache files are published atomically. Filesystem watchers observe the active Git and toolchain cache files; updates arriving within 25 milliseconds share one PSReadLine prompt redraw. Pending redraws are consumed by a normal prompt render and suppressed while a command is running, preventing delayed cache events from competing with terminal output.

Normal prompt cycles include prompts produced after commands, empty Enter, and canceled input, so Git changes made by another shell are discovered on the next prompt cycle. Completely idle tabs are not polled. A cache-driven redraw consumes an explicit marker without advancing the Git generation, preventing a completed async update from immediately scheduling another scan.

The persistent interactive worker gives a full scan three seconds. If it times out, the worker retries without untracked-file discovery, allows the reduced scan up to three times longer, and remembers the slow working directory for five minutes. Reduced results keep `Untracked` at `-1`, so the prompt omits `?N` instead of claiming there are no untracked files. A newer request still cancels either scan promptly.

The first prompt in a directory can therefore show the correct branch immediately and add dirty-state details in a later redraw.

### Toolchain Segments

The right prompt can show project-local versions for:

| Toolchain | Marker | Display source |
|---|---|---|
| Node.js | `.node-version` or `.nvmrc` | `node -v` |
| Python | `.python-version` | Marker contents |
| Go | `go.mod` | `go` directive |
| Rust | `rust-toolchain.toml` or `rust-toolchain` | Toolchain marker |
| .NET | `global.json` | `sdk.version` |

Toolchain detection runs in a background process and uses a longer cache TTL than Git status. Non-project results are also negatively cached to avoid repeated marker scans.

### Command Duration

PSReadLine records the accepted-line timestamp. The next prompt calculates elapsed time and displays it only when useful:

| Duration | Display |
|---|---|
| Less than 2 seconds | Hidden |
| 2 to 9.9 seconds | Gray, one decimal place |
| 10 to 59.9 seconds | Yellow, one decimal place |
| 60 seconds or more | Red, formatted as minutes and seconds |

## PSReadLine Editing

Interactive sessions use Emacs edit mode with the bell disabled. History duplicates are suppressed, and prefix-history navigation moves the cursor to the end of the recalled line.

History and plugin predictions use the inline view rather than a multi-line list.

### Key Bindings

| Key | Behavior |
|---|---|
| `UpArrow` | Search backward through history using the current prefix |
| `DownArrow` | Search forward through history using the current prefix |
| `Tab` | Open menu completion immediately |
| `Shift+Tab` | Open menu completion or move backward in the active menu |
| `Ctrl+RightArrow` | Accept the next prediction word |
| `Ctrl+W` | Delete backward using `BackwardKillWord` and PSReadLine word delimiters |
| `Ctrl+C` | Cancel the active operation or line while preserving the correct prompt state |

`Ctrl+W` is explicitly rebound after Emacs mode initialization instead of inheriting the default `UnixWordRubout` binding.

### Ctrl+C Behavior

Ctrl+C has separate behavior depending on context:

- During completion, it aborts cooperative work, restores the command buffer to its pre-Tab state, and redraws a failed prompt.
- Inside PSReadLine menu completion, it exits without losing the saved command line.
- Outside completion, it cancels the current line and redraws the prompt arrow in red.
- Ctrl+C already consumed by an interrupted completion transaction is not processed a second time.

The implementation keeps Ctrl+C in PSReadLine's input stream during menu completion. It does not switch Windows console processed-input mode in a way that would steal the key from PSReadLine.

## Completion System

### Completion Routing

The profile wraps `TabExpansion2` and chooses the completion backend from the parsed PowerShell command, parameter metadata, provider, and typed token.

PowerShell parameters confirmed to accept filesystem paths use the fast filesystem backend. This includes common `Path`, `LiteralPath`, `Source`, `SourcePath`, `Destination`, and `DestinationPath` parameters. `Set-Location` and `Push-Location` parameters are restricted to directory candidates.

For native commands, the fast backend is used only when the token is clearly a local path:

- `./` or `../`
- `~/`
- a drive-qualified path
- a local rooted path

Bare native arguments remain with Carapace or the command's default completer so flags, subcommands, refs, package names, and other domain-specific candidates are preserved.

UNC paths, non-filesystem providers, wildcards, quoted expressions, variables, and other complex PowerShell expressions fall back to native completion rather than being guessed.

### Filesystem Matching

Filesystem matching follows these rules:

- Each typed path segment uses case-insensitive prefix matching.
- Results retain their real on-disk case.
- Display paths use `/` even on Windows.
- Directories remain `ProviderContainer` results and end in `/`.
- Files receive a trailing space when they complete the current token.
- Unique intermediate directories can advance automatically to the next segment.
- Ambiguous segments stop at the ambiguous level.
- Substring matching and automatic `-`/`_` interchange are intentionally disabled.

Dot-prefixed entries are shown only when the current segment begins with `.`. Windows Hidden or System entries are omitted for an empty segment but remain available when the user types an explicit prefix.

### Automatic Slash Removal

A slash inserted by directory completion is tracked separately from a slash typed by the user. The automatic slash is removed or replaced when appropriate before:

- another path separator
- Space
- Enter
- `;`, `&`, or `|`

Manually typed separators are never treated as completion-owned text.

### Interruptible Completion

Local enumeration checks for pending console input while it runs. Ctrl+C stops completion silently; another pending key stops the current completion attempt and remains queued for PSReadLine.

Native helpers launched by the completion system use an interruptible process wrapper. The wrapper polls for cancellation and kills the child process tree when necessary instead of waiting indefinitely.

A synchronous third-party completer cannot be forcibly unwound. If Ctrl+C arrives while one is running, the profile restores the saved command buffer after that completer returns.

### Carapace

Carapace provides rich completion for external commands. It is not initialized on the first prompt.

Initialization is attempted:

- once during the first interactive idle period, or
- on the first Tab if idle prewarming has not completed.

Generated completion output is cached under `$env:LOCALAPPDATA\PowerShell\ProfileCache`. A successful cache is reused for the session. Interrupted or failed generation does not publish a partial cache.

Prewarm failure is silent and retryable. If initialization is still unavailable when the user presses Tab, one warning is shown and repeated attempts are suppressed for that session.

### Git-Aware Path Completion

The profile supplements Carapace for these path-oriented Git commands:

- `git add` and `git stage`
- `git restore`
- `git rm`
- `git mv`
- `git clean`
- `git commit`

Candidates are derived from Git status, staged paths, modified paths, tracked paths, or untracked paths as appropriate for the subcommand. Git paths are collected relative to the repository root, preserve real case, and then pass through the same stepwise directory completion rules used by the filesystem backend.

Commands that primarily complete refs or branches, such as checkout-style operations, remain with Carapace.

## Node.js

Node.js is provided by `mise` shims on the user `PATH`, so `node`, `npx`, and friends resolve like any other native command in every session type, including non-interactive shells and GUI-spawned processes. Version selection happens inside the shim at invocation time; the profile performs no version management.

`npm` and `npx` are wrapped. Each call asks `mise x -- node -p process.execPath` for the Node installation that applies to the current directory (mise installs a pinned version on demand), then runs that installation's `npm-cli.js` or `npx-cli.js` through `mise x -- node`. The `npm.cmd` and `npx.cmd` batch wrappers are never used, so no `cmd.exe` batch layer sits between Ctrl+C and node and the `Terminate batch job (Y/N)?` prompt does not appear. `npm run`, `npm run-script`, and every `npx` invocation execute under the Job Object runner; other `npm` commands invoke the CLI directly.

The wrapper recognizes common options before the subcommand, including `npm --prefix app run build` and `npm -w web run-script test`. For less common options that take a value, prefer `--key=value` to keep the subcommand unambiguous. Quote a literal separator when forwarding flags, for example `npm run test '--' --watch`.

For the duration of a wrapped call, `npm_config_script_shell` points at Git Bash (`bin\bash.exe`, located from `git.exe`) and `MSYS_NO_PATHCONV=1` disables MSYS argument path conversion, so POSIX-style `package.json` scripts run unchanged and `/path` arguments reach tools intact. Both variables are restored afterwards, and an `npm_config_script_shell` value that already exists in the session is respected. `PWSH_MISE_PATH` overrides the `mise` executable, mirroring `PWSH_JRUN_PATH`.

### Native process-tree runner

`jrun <command> [arguments]` starts a native command suspended, assigns it to a kill-on-close Windows Job Object, and then resumes it in the current console. Standard handles and the current filesystem working directory are inherited.

The terminal's `CTRL_C_EVENT` is therefore delivered directly to the runner, root process, and descendants in the same console. After the first Ctrl+C, `jrun` prints a new-line, bright-yellow two-line status block on an interactive stderr, gives the Job Object up to three seconds to empty naturally, and returns exit code 130. A second Ctrl+C or the grace deadline prints a bright-red escalation block and terminates the entire Job Object with exit code 130. Redirected stderr uses the same two-line messages without ANSI escapes. If the root exits normally while descendants remain, closing the Job Object terminates those leftovers and `jrun` preserves the root exit code.

`.cmd` and `.bat` targets run through `%ComSpec% /d /s /v:off /c`, so delayed expansion cannot rewrite literal `!NAME!` arguments. PowerShell scripts run through `pwsh -NoLogo -NoProfile -File`.

The Rust 2024 helper uses direct `windows-sys` bindings and a static MSVC CRT. `scripts/install.ps1` compiles it into the staged `profile.d/job-runner` tree before replacing the active profile, so profile startup and command execution never invoke Cargo. `npm run`, `npm run-script`, and `npx` route `mise x -- node` with npm's CLI scripts through `jrun`; other `npm` commands keep their direct invocation path.

## Commands, Aliases, and Helpers

### Directory Listing

These functions call `lsd` directly. Interactive listings enable icons. Batch sessions, pipelines, and explicit output redirection default to no color or icons. For script capture inside an interactive session, use `lsd --icon never --color never` or `Get-ChildItem` for objects.

| Command | Behavior |
|---|---|
| `ls`, `l` | Standard listing with directories grouped first |
| `ll` | Long listing |
| `la` | Long listing including hidden entries |
| `lt` | Tree view with depth 2 |

There is intentionally no fallback when `lsd` is missing.

### Navigation

| Command | Destination |
|---|---|
| `..` | Parent directory |
| `...` | Two levels up |
| `....` | Three levels up |
| `mkcd <path>` | Create a directory and enter it |

### Git Aliases

| Alias | Expansion |
|---|---|
| `g` | `git` |
| `gst` | `git status` |
| `gss` | `git status -s` |
| `ga` | `git add` |
| `gaa` | `git add --all` |
| `gco` | `git checkout` |
| `gcb` | `git checkout -b` |
| `gb` | `git branch` |
| `gc` | `git commit` |
| `gcmsg` | `git commit -m` |
| `gca` | `git commit -a` |
| `gp` | `git push` |
| `gl` | `git pull` |
| `gf` | `git fetch` |
| `gd` | `git diff` |
| `gds` | `git diff --staged` |
| `glog` | `git log --oneline --graph --decorate` |
| `gloga` | `git log --oneline --graph --decorate --all` |

`g` aliases Git directly. The other shortcuts forward pipeline input and arguments through functions. Quote a literal `'--'` separator so PowerShell passes it to the function. The profile restores the previous `gc`, `gcb`, `gp`, and `gl` aliases on unload.

### Modern CLI Wrappers

- `cat` calls `bat --paging=never` and defaults to OneHalfDark if `BAT_THEME` is unset.
- `grep` calls `rg` directly.
- `find` calls `fd` directly. Note that `fd` uses `fd <pattern> [path]` syntax, not GNU find expressions, and the wrapper also shadows the unrelated Windows `find.exe`.
- PowerShell's `curl` and `wget` aliases are removed so command resolution can reach real executables.

`lsd`, `bat`, `rg`, and `fd` are direct dependencies. Their wrappers intentionally fail visibly when the dependency is missing.

### Unix-Style Helpers

| Helper | Behavior |
|---|---|
| `which` | Show the resolved path or command type for each name |
| `whereis` | Show every application, alias, or function matching each name |
| `touch` | Create missing files or update timestamps |
| `head` | Read the first `N` lines from files or pipeline input |
| `tail` | Read the last `N` lines per file or the last `N` pipeline objects. `-f` follows a single file |
| `export` | Set process environment variables with `NAME=value`. A bare name preserves its value |
| `env` | Print environment variables as `NAME=value` with no arguments. Arguments cause an error before any variables are printed |
| `open` | Open paths with the Windows default application |
| `xdg-open` | Alias for `open` |
| `vim` | Alias for the `vim.exe` bundled with Git for Windows |
| `df` | Show mounted drive volumes |
| `refreshenv` | Rebuild the process PATH from machine and user registry values |
| `reload` | Refresh PATH and dot-source the installed profile again. `-KeepPath` skips the refresh |
| `icons` | Load Terminal-Icons on demand |

## Dependencies

Run `.\packages\winget.ps1 -CheckOnly` to check executable resolution without installing packages. This checks PATH availability only. It does not verify package versions or project-specific Node installations.

Use current stable releases; the dated version snapshot is maintained in the [README requirements](../README.md#requirements) to avoid duplicating version numbers here.

Required commands:

- PowerShell 7 (`pwsh`)
- Git
- `lsd`
- `bat`
- ripgrep (`rg`)
- `fd`
- `mise`
- Carapace
- Rust MSVC toolchain (`cargo`), required while installing the profile and running the standard validation suite

Terminal-Icons is optional and loads only when `icons` is called.

The repository intentionally does not require or initialize `zoxide`, `fzf`, or PSFzf.

`packages/winget.ps1` installs the required external tools, including Rustup, with exact winget package IDs and stops at the first failed package.

## Installation

Run:

```powershell
.\scripts\install.ps1
```

The installer:

1. Parses the entrypoint and every profile part before touching the destination.
2. Copies the entrypoint and every recursive file under `profile/profile.d` into a staging directory next to the destination.
3. Builds the static `jrun.exe` into the staged `profile.d/job-runner` directory.
4. Parses the staged PowerShell files again.
5. Moves the current entrypoint and `profile.d` to timestamped backups.
6. Moves the staged `profile.d` and entrypoint into place as a mirrored unit.
7. Rolls back the previous installation if replacement fails.

Installation keeps Cargo output under the repository's ignored `.cargo-target/jrun` directory. The validation script uses an isolated Cargo target under its temporary test root and removes it afterward, so neither workflow creates `target/` inside the installable `profile/` tree.

The active destination is `$PROFILE.CurrentUserCurrentHost` plus a sibling `profile.d` directory. Stale scripts from an older installation do not survive in the active tree.

Use `-NoBackup` to remove permanent backups after a successful installation. Temporary rollback paths are still used during the transaction.

After installation, start a new PowerShell session or run:

```powershell
reload
```

## Runtime Cache

Machine-local runtime data is stored under:

```text
%LOCALAPPDATA%\PowerShell\ProfileCache
```

The cache contains:

- async Git status JSON
- async toolchain status JSON
- lock and temporary files during atomic publication
- generated Carapace completion output

The updater implementation remains in `profile/profile.d/prompt-updaters`; generated cache files are data, not hidden source code.

## Validation

Run the standard validation suite:

```powershell
.\scripts\test-profile.ps1
```

Run only the Rust helper tests from the directory containing its Cargo configuration:

```powershell
Push-Location profile/profile.d/job-runner
cargo test --locked
Pop-Location
```

Use more startup samples when comparing performance-sensitive changes:

```powershell
.\scripts\test-profile.ps1 -Runs 20
```

Measure the complete interactive profile from a real, unredirected Windows Terminal:

```powershell
.\scripts\test-profile.ps1 -InteractiveRuns 20
```

Validation covers:

- parser cleanliness for the entrypoint and every recursive profile part
- Rust unit tests plus real `CTRL_C_EVENT` and Job Object process-tree integration tests for `jrun`
- dependency and maintenance policies
- interactive gating for command, file, redirected, and `-NoExit` sessions
- prompt layout, color, exit status, cache, and async redraw behavior
- attached, detached, unborn, non-repository, files-ref, and reftable Git states
- PSReadLine key bindings and Ctrl+C transactions
- path routing, case preservation, hidden entries, slash handling, and interruption
- Carapace lazy initialization and failure behavior
- Git-aware path completion
- npm/npx wrapper routing through mise and the job runner, call-scoped script-shell environment, and native command resolution
- installer validation, mirroring, rollback, locking, and backup behavior
- batch and optional interactive startup benchmarks

The batch benchmark launches the repository source profile with `-NoProfile`; it does not accidentally measure a stale installed copy. `MedianMs` is the primary comparison value, while `AverageMs` is reported for context.

## Maintenance Guarantees

The repository tests and agent policy protect these decisions:

- Preserve the p10k classic-inspired prompt appearance unless deliberately changed.
- Keep `ls`, `cat`, `grep`, and `find` as direct `lsd`, `bat`, `rg`, and `fd` integrations without fallback implementations.
- Keep interactive-only code out of redirected and ordinary batch sessions.
- Keep async updater scripts readable and source-controlled.
- Use Git plumbing for ref identity instead of parsing Git internal files.
- Keep recursively installed profile parts under `profile/profile.d`.
- Measure startup before and after performance-sensitive changes.
- Do not reintroduce `zoxide`, `fzf`, or PSFzf unless explicitly requested.
