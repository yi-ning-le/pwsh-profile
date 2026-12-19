# Agent Notes

This repo contains a personal PowerShell profile. Treat the `profile/` tree as the source of truth; `profile/Microsoft.PowerShell_profile.ps1` is the entrypoint and `profile/profile.d` contains the installable parts.

## Design philosophy

Preserve Unix muscle memory for people and make command execution predictable for agents. Treat both as first-class users of the same Windows-native PowerShell 7 profile.

- Use Linux Zsh, Oh My Zsh, and Powerlevel10k Classic as references for navigation, completion, history, prompt responsiveness, and interruption. Check what happens after a keystroke as well as what appears on screen.
- Keep presentation separate from execution. Check session flags, pipeline use, and redirection before adding decoration, prompting, paging, or changing terminal state. Agents can use a PTY too.
- Preserve argument boundaries, pipeline input, output types, diagnostic streams, and exit status across wrappers. Distinguish an empty result from an execution error. Document intentional differences from the underlying tool.
- Keep unattended calls quiet and bounded. Scope temporary environment changes to the call and account for child processes on cancellation.
- Preserve PowerShell object pipelines and native Windows behavior. Familiar command names do not imply Bash syntax, POSIX compliance, or GNU option compatibility. Document the actual command and its semantics.
- Review changes against both interactive and automated workflows. Add regression coverage for affected behavior, including redirected or piped calls and failure paths where relevant.

## Rules

- Preserve the current p10k classic-inspired prompt appearance unless explicitly asked to change it.
- Preserve the direct dependency policy: `ls`/`cat`/`grep`/`find` call `lsd`/`bat`/`rg`/`fd` directly and should not gain fallback behavior.
- Do not reintroduce `zoxide`, `fzf`, or `PSFzf` unless explicitly requested.
- Keep interactive-only features gated to interactive ConsoleHost sessions, including `-NoExit -Command` sessions.
- Keep async prompt updater scripts in `profile/profile.d/prompt-updaters` readable and source-controlled; do not move them back into generated cache scripts or large here-strings in `10-prompt.ps1`.
- Preserve reftable compatibility by using Git plumbing for branch/ref identity instead of parsing `.git/HEAD` or files under `.git/refs`.
- When adding profile part scripts, keep them under `profile/profile.d` so `scripts/install.ps1` syncs them recursively.
- Preserve `jrun` interrupt semantics: the first Ctrl+C remains cooperative, a second Ctrl+C or the three-second deadline terminates the Job Object, and interrupted runs return 130. Keep `npm` and `npx` routed through `mise x -- node` with the resolved installation's `npm-cli.js`/`npx-cli.js`; do not fall back to the `npm.cmd`/`npx.cmd` batch wrappers or `node --run`, and keep `npm run`, `npm run-script`, and `npx` under `jrun`. Keep the npm script-shell environment (`npm_config_script_shell`, `MSYS_NO_PATHCONV`) scoped to the call rather than set for the session.
- Keep winget dependencies unpinned so installs resolve the highest package versions available from the winget source.
- Run Cargo for `jrun` from `profile/profile.d/job-runner` or set `CARGO_TARGET_DIR` outside `profile/`. Never leave `target/` inside the installable profile tree because the installer mirrors it recursively.
- Measure startup impact before and after performance-related changes.

## Delivery

- After completing changes and passing the required validation, run `.\scripts\install.ps1` to install the validated profile to this machine before handing the work back to the user. This local installation is pre-authorized; do not ask for confirmation or leave installation as a manual step for the user.
- Keep the installer's default backup behavior, verify the installed files match the validated source, and report installation success or any blocking error accurately.
- Hand the installed result to the user for final interactive acceptance. Explain that existing terminals need `reload` (or `. $PROFILE`) and new PowerShell sessions load the installed profile automatically. Do not claim visual or interactive acceptance based only on automated tests.

## Validation

Run:

```powershell
.\scripts\test-profile.ps1
```

Use a larger sample when reviewing startup cost:

```powershell
.\scripts\test-profile.ps1 -Runs 20
```

From a real, unredirected Windows Terminal, measure interactive startup with:

```powershell
.\scripts\test-profile.ps1 -InteractiveRuns 20
```

The test script recursively parses the entry profile and every `.ps1` file under `profile/profile.d`, runs the Rust `jrun` unit and real Windows process-tree integration tests, then runs policy checks, isolated smoke tests, and a batch startup benchmark. The optional interactive benchmark is intentionally unavailable in redirected automation.

For terminal recovery changes, also run `.\scripts\test-terminal.ps1` in a disposable unredirected Windows console or a Windows ConPTY session (a PTY-enabled tool call is sufficient). It changes the test screen and checks actual cursor positions and scrolling margins; mocked cleanup calls alone do not validate terminal behavior.
