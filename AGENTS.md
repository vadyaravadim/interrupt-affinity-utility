# Interrupt Affinity Utility

Maintainer notes for coding agents and the maintainer. Contributors start with [CONTRIBUTING.md](https://github.com/vadyaravadim/.github/blob/main/CONTRIBUTING.md); `rigpolice`, named below, is the maintainer's private website repository.

A single self-contained PowerShell script (`interrupt-affinity-utility.ps1`) that pins PCI device
interrupts to chosen CPU cores through the documented `DevicePolicy` / `AssignmentSetOverride` values,
driven by two `Out-GridView` pickers. Part of a family of six single-script Windows tuning tools that share
this layout: one `.ps1`, `Run.bat`, `PSScriptAnalyzerSettings.psd1`, and two thin workflows, `ci.yml` and
`release.yml`, that call the family's shared pipeline in `vadyaravadim/latency-toolbox-ci`.

**`Out-GridView` is a hard dependency and the check for it stays up front; Windows Server Core is not
supported (owner decision, 2026-11-11).** On Server Core the cmdlet resolves but cannot open its window
(`Microsoft.PowerShell.GraphicalHost`), so a `Get-Command` check alone passed there and the run died in the
`trap` after the scan. The check therefore also reads
`HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Server\ServerLevels`: the key exists on every Windows
Server and holds `Server-Gui-Shell` = 1 only with the desktop - hyphenated, as Microsoft's "Determining
Whether Server Core Is Running" spells it; the `ServerGuiShell` of an older Microsoft table matches nothing.
Failing before the scan beats a raw error after a scan the user already waited on. `-Status` prints to the
console, so it skips that check and the elevation.

**Only present devices are listed** (`Get-PnpDevice -PresentOnly`). `Enum\PCI` keeps the keys of removed
hardware, and pinning those reports success while changing nothing.

## Invariants the undo files depend on

- **A run that changes nothing writes NO undo file.** Devices already in the target state (same policy and
  cores, or no override under `-Reset`) are dropped from the selection first; a snapshot of an
  already-pinned device would make the newest per-run file "revert" to the pin.

- **Two undo files, and they are not redundant.** `affinity_undo_<stamp>.reg` reverts one run;
  `affinity_undo_original.reg` is cumulative and records a device's state the FIRST time this tool touches
  it, so it stays the only file that restores the pre-tool state after several runs. Do not "simplify" it
  into a per-run rewrite.
- **Values round-trip in their original registry type** (`ConvertTo-HexPairs` -> `hex(2)` / `hex(7)`).
  Another tool may have left a String / ExpandString / MultiString where a DWORD is expected, and the
  revert has to restore what was actually there.
- **A foreign value degrades the row, never the scan.** A non-numeric or oversized `DevicePolicy` renders
  as `Unknown (...)`; an `AssignmentSetOverride` in an unreadable type renders as `Unreadable (...)`.
  Reporting an unreadable override as "no override" would be the dangerous failure - it reads as a device
  the tool may freely take over.
- **`Get-ForwardedSwitchList` is the ONE place mode switches are listed.** Both relaunch paths - the
  `irm | iex` bootstrap rerun and the UAC elevation - build their argument list from it, so neither can
  silently drop `-ShowAll`, `-Reset` or `-Status`. Splat it as `@(...)`: on PS 5.1 a single forwarded switch unrolls
  to a scalar string and breaks `powershell.exe -File` switch binding.
- **A piped run saves the script into the user profile, not `%TEMP%`.** The undo files are written next to
  the script, so they have to sit somewhere that survives automatic temp cleanup.
- `Get-CpuTopology` re-probes the buffer size on `ERROR_INSUFFICIENT_BUFFER` - CPU hot-add on a VM changes
  it between the two calls.

## The CI gates

The gates and the release job live in `.github/workflows/pipeline.yml` of `vadyaravadim/latency-toolbox-ci`,
not here: `ci.yml` runs it on every pull request and push to `main`, `release.yml` on a `v*` tag. Change a gate there.

**`main` moves only through a pull request, squashed or rebased, whose `ci` passed.** Its ruleset requires
`ci / psanalyzer`, `ci / ascii`, `ci / pester (5.1)` and `ci / pester (runner)` from GitHub Actions, the code
owner's approval, resolved conversations and a linear history. Any direct push is rejected, the maintainer's
included. The maintainer cannot approve their own pull request and bypasses the ruleset in it: push the branch,
open a pull request, wait for `ci`, then `gh pr merge --squash --admin`. That bypass skips red checks too, so look at
them first. The branch must be up to date with `main` (strict checks) and stays on GitHub after the merge. A commit
made on `main` locally goes to a branch first (`git push origin main:<branch>`), then through a pull request. A
pin bump that renames one of these checks needs the new name in the ruleset before the pull request merges. The
preview leg is not required: it only warns.

- **The ASCII gate - every tracked `.ps1` must be pure ASCII with no BOM.** Both halves are load-bearing: a
  BOM makes `irm | iex` choke on a leading U+FEFF, and non-ASCII in a BOM-less file turns into mojibake when
  Windows PowerShell 5.1 runs it with `-File`. Write `\uXXXX` regex escapes rather than literals; em-dashes
  and typographic quotes are the usual way this reds. Only `.ps1` files are checked - Markdown is free.
- **The lint gate - PSScriptAnalyzer over the whole repo, Error + Warning, any finding fails.** Suppressions
  live in `PSScriptAnalyzerSettings.psd1` with the reason written next to each rule; add a justified
  exclusion there instead of an inline suppression attribute. The file is the family's: lint fails unless it
  is byte-identical to the one in `vadyaravadim/latency-toolbox-ci` at the pinned commit, so change it there
  and copy it into all six repos. Lint also fails unless `ci.yml` and `release.yml` pin `latency-toolbox-ci`
  to the full SHA of the commit the run uses. It also checks syntax and .NET types against Windows
  PowerShell 5.1 (`PSUseCompatibleSyntax`/`PSUseCompatibleTypes`). The type check knows APIs only up to .NET
  Core 3.1, so a newer one such as `[Convert]::ToHexString` passes lint and only a test running under 5.1
  would catch it. `PSUseCompatibleCommands` stays off: it flagged every Pester 5 parameter against the
  Pester 3.4 built into 5.1.
- **The Pester gate runs every tracked `*.Tests.ps1` under Windows PowerShell 5.1 and the runner's `pwsh`,
  and both legs block the release.** `tests/interrupt-affinity-utility.Tests.ps1` loads single functions from
  the script's syntax tree and runs the `irm | iex` rerun against a stub script. Its whole-script tests run a
  copy in `TestDrive` with every device, registry and grid command mocked, only when elevated, after proving
  the mocks reach a script started with `&`; `Get-UndoLine` writes only under Pester's `TestRegistry:`; keep
  new tests that way, contributors run them on their own PCs. Test code stays 5.1-safe: `Run.bat` and the
  elevated relaunch always run 5.1.
- **The `live` leg only warns, and `.github/live.ps1` is what it runs here.** On every pull request
  and push to `main` the pipeline runs that file on the real `windows-2022`, `windows-2025` and `windows-11-arm`
  images, under Windows PowerShell 5.1 and the runner's `pwsh`, with the script run by the same PowerShell. The file
  runs the script with `-Status` and `-Status -ShowAll` and compares both tables with what `Get-PnpDevice` and the
  registry say on that machine: the `-ShowAll` table has one row per PCI device with an `Interrupt Management` key,
  the `-Status` rows and its hidden count add up to the same devices, and a row whose name belongs to one device has
  `Policy` cell that agrees with `DevicePolicy`, and a `Cores` cell that agrees with `AssignmentSetOverride` when
  the table shows that column. Both runs must exit 0 without an `ERROR:` line and leave the values under an
  `Affinity Policy` key, the undo files and the folder the pipeline hands over unchanged. It never proves the `Out-GridView` pickers, a registry write or an undo file's content, and
  it does not require a device to be present: the same image listed its network adapter in one run on 2026-12-30 (run
  `52785134892`) and found no matching device in another (`52787103671`). It is `continue-on-error`, in no ruleset
  and not in the release's `needs:`.

## Release - the tag is the version

Pushing a `vX.Y.Z` tag to a commit of `main` releases that version (`git tag vX.Y.Z <sha>`, then
`git push origin vX.Y.Z`): the pipeline gates that commit, stamps the version into `.VERSION`, hashes the script,
attests build provenance, publishes to the PowerShell Gallery and, last, creates the GitHub Release. The release
stops before anything is written when a gate fails, the commit is not on `main`, the tag is not `vX.Y.Z`, or the
version is lower than the highest `v*` tag. Nothing ships from a push to `main`.

- **The release notes are generated by GitHub from the merged pull requests, and the release fails when the
  generated body holds no `/pull/<n>` link.** Changes therefore land through pull requests, and the pull
  request title is the release-notes line: write it for someone who runs the tool, not for someone reading the
  diff - what changed on their machine and why it matters. A fix says what was broken and what it cost them.
  The pull request's label picks the category (`enhancement`, `bug`, `documentation`, `dependencies`; none means Other).
- **The `irm | iex` URL is `releases/latest/download/interrupt-affinity-utility.ps1` - in the README AND in the
  script's bootstrap download, never `raw.githubusercontent.com/.../main`.** That is what keeps the
  sentence above true for the one-liner, and makes the saved copy byte-identical to the attested asset.
- **`ci.yml` and `release.yml` pin `pipeline.yml` of `vadyaravadim/latency-toolbox-ci` to the same full
  commit SHA, with its version tag as a comment.** There the release job `needs:` the lint, ASCII and Pester
  jobs of the same run, on the same commit: the push-triggered `ci` runs on `main` do not block a release,
  and a PSGallery version cannot be re-published. A pipeline change reaches this repo only when the pin
  moves: Dependabot proposes the bump monthly, a hand bump changes both lines together (lint fails while
  they differ), and reverting the whole bump - including a `PSScriptAnalyzerSettings.psd1` copy it brought -
  undoes it.
- **The provenance is signed by `pipeline.yml` of `vadyaravadim/latency-toolbox-ci`, not by this repo.**
  `gh attestation verify` needs
  `--signer-workflow vadyaravadim/latency-toolbox-ci/.github/workflows/pipeline.yml` (SECURITY.md); 1.0.1 to
  1.1.0 were signed by this repo's own `release.yml`, 1.0.0 carries no provenance. Never rename or
  delete `latency-toolbox-ci`: GitHub does not redirect a renamed reusable workflow, so every caller breaks.
- **`NUGET_API_KEY` is a secret of the `release` environment, which only `v*` tags can use; the repository has no
  secret of that name.** `release.yml` passes it by name and the shared pipeline's release job runs in that
  environment, so no workflow on a branch can read the key. Rotate it with `gh secret set NUGET_API_KEY
  --env release`.
- **Only the maintainer can create a `v*` tag, nobody can move or delete one (tag rulesets), and releases are
  immutable (repo setting).** A broken release is fixed by releasing a new patch version, never by re-tagging.
- **Tag only a commit of `main` whose `ci` is green, and check the number twice.** A tag whose release fails on the
  code burns that version, and a tag with a too high number blocks every lower version after it.
- **Finish a failed release with "Re-run failed jobs" on that run, not a new run.** The re-run builds the
  same commit with the same pinned pipeline: the Gallery step (`.github/Publish-GalleryScript.ps1` of
  `vadyaravadim/latency-toolbox-ci`) skips a version already there with identical bytes and fails on
  different bytes. A run cancelled during the GitHub Release step can leave a draft - delete it before
  re-running. Release the next version instead only when that run is older than 30 days and can no longer
  be re-run. A failure inside the pipeline itself needs a fixed `latency-toolbox-ci` version, a bump here and
  the tag of the next version: the tagged commit keeps the old pin.

Do NOT bump `.VERSION` in the `.ps1` by hand - it is a placeholder the workflow overwrites, and a
hand-edited value that disagrees with the tag would only mislead whoever reads the committed file.
**The placeholder is `0.0.0` and must stay exactly that**: the banner reads its own `.VERSION` line and
prints `dev build` for `0.0.0`, the stamped tag otherwise. It used to be `1.0.0`, which is also a real tag,
so a clone of `main` was indistinguishable from the v1.0.0 release.

## README claims

**The README claims only what a published measurement shows** (the companion article, `bench/results`).
An effect nobody measured, on frame times, DPC latency, stutter or input lag, is attributed to the guides
that recommend the tweak or marked as not measured, never stated as fact, and the star ask names no
effect. Frame time and ISR/DPC time are not input lag. The method lives in rigpolice's
`bench-methodology.md`, section "Conclusions".

## The RigPolice pages that mirror this script

- **The hub card.** `src/lib/latency-toolbox.ts` in the rigpolice repo holds this script's card on
  https://rigpolice.com/system/latency-toolbox/: what it does, what was measured with it, and whether it
  writes an undo file. A release that changes any of those updates the card in the same pass; nothing
  there reads this repo, so the card drifts silently otherwise.
