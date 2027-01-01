# Spinnet

- Read [GLOSSARY.md](GLOSSARY.md) and use its terms.
- For usage, commands and repository layout, read [HANDBOOK.md](HANDBOOK.md).
- Use AppKit only. Follow [DESIGN.md](DESIGN.md) for Host UI and Settings copy.
- Document Plugin interface changes only in [PluginAPI/](PluginAPI/README.md).
  Quote budgets from its public contract. `engines.spinnet` declares Host
  SemVer compatibility.
- Read relevant `docs/adr/` entries if present. Git ignores `docs/`. When
  decisions change, add an ADR and mark the original superseded in place.

## Code comments

In edited code, keep only accurate comments explaining constraints, invariants,
required ordering or workarounds. Preserve public docs for `PluginAPI/` and
`SpinnetPluginTestKit`, license headers, open TODOs and FIXMEs, and directives
such as `// Not localized:`.

## Development verification

- Agents own code review. Review the final diff against the requested behaviour,
  source and tests. Check new forced unwraps, casts and `try!` for reachable
  failures. Recheck ownership and cancellation after callbacks or suspension.
- Add a regression test for each bug fix. Keep tests offscreen and isolated
  from real input, the clipboard and saved preferences. Never weaken checks to pass.
- Run `./script/lint.sh <files>` on changed Swift files and only relevant tests
  locally. Use [GitHub Actions](.github/workflows/checks.yml) for the full
  [standard checks](HANDBOOK.md#standard-checks). Follow authorized pushes through CI.
- Humans review behaviour. Report observable changes, how to verify them and
  what passed, failed or remains unverified locally and in CI.
- For builds, runs, tests and debugging, use the relevant `build-macos-apps:*`
  skill. Use the `xcode` MCP for Xcode validation and SwiftPM for package checks.
- For review-only subagents, match the model and reasoning effort to the task.

## Host launch

- Use [`./script/build_and_run.sh`](script/build_and_run.sh) for development and
  acceptance. Reserve `swift run SpinnetHost` for targeted debugging.
- After verifying code changes, check other sessions and worktrees for parallel
  Spinnet work. If found, leave the Host untouched. Otherwise restart the updated
  development Host in the background without prompting or taking focus.
- Quit existing Hosts before switching entrypoints. They share saved data.
  Verify the running app path and Plugin versions before reporting acceptance.
- The Host ships without Plugins. Install or update local packages with
  `--install-plugins DIR`. This changes the user's saved data.

## Issues

Track issues and specs in GitHub Issues. For lookup, triage, publishing or
optional task maps, follow `docs/agents/issue-tracker.md` when available.

### Triage labels

Keep `needs-triage`, `needs-info`, `ready-for-agent`, `ready-for-human` and
`wontfix` unchanged.
