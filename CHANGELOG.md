# Changelog

Release tags are `vX.Y.Z` = the `version` in `package.json`. A project pins one in its manifest
(`…com.unpseudo.autoplay.git#vX.Y.Z`); updating the package there = bumping that tag.

## [0.3.2] - 2026-12-27

### Changed
- The queue never plays two recorded runs together (`-autoplay-record`, `-autoplay-video`): each went half as fast. A run
  without a recording may pass the recorded ones that wait while a film plays.

## [0.3.1] - 2026-12-27

### Fixed
- Two single-player runs started in the same second both took the default port and the second failed to host
  (`StartHost failed on UDP 7851`): `launch-background.ps1` now gives each run a port away from the runs beside it.

## [0.3.0] - 2026-12-27

### Changed
- Two runs may share the machine: a launcher whose turn is second plays beside the first when it comes from another
  build and the free memory covers both runs plus 3 GB for the editors; otherwise it waits as before, in order. One run
  at a time made four sessions wait 88 min for 47 min of play. `AUTOPLAY_MAX_PARALLEL=N` still means exactly N (1 = alone).
- `launch-net.ps1` picks its port once its turn has come, away from the runs beside it.

### Added
- `%LOCALAPPDATA%/com.unpseudo.autoplay/queue.jsonl`: one line per start (wait and its reasons, free memory, runs beside).
- `Tools~/test-launcher-queue.ps1`: the queue's decisions, checked without starting a game.

## [0.2.2] - 2026-12-04

### Added
- `AutoplayVirtualInput.LeftDown()` / `LeftUp()`: hold the virtual left button across frames (a hold-to-confirm, a
  drag), released by `ReleaseAll()` like held keys.

## [0.2.1] - 2026-10-19

### Fixed
- Recorded frames (`-autoplay-record`) are no longer washed out in a linear-colour project: `AutoplayRecorder`
  downscaled the screenshot through an sRGB RenderTexture, which encoded its already sRGB bytes a second time
  (a black of 10 came out at 56). The blit now goes through a linear target and copies the bytes unchanged.

## [0.2.0] - 2026-10-11

First release from its own repository (history kept from the game project it grew in).

### Added
- `{tools}` placeholder in a scenario's analyzer command: the package's `Tools~` folder, wherever the package lives
  (embedded in `Packages/` or read-only in `Library/PackageCache/`).
- `Skill~/autoplay/SKILL.md`: a game-agnostic Claude Code usage skill to copy into a project.
- MIT license, changelog, install / update / local-override instructions in the README.

### Changed
- The tools never write Python bytecode next to themselves (`Library/PackageCache` is read-only).
- Shell and Python tools are checked out with LF line endings on every platform.

## [0.1.0] - 2026-10-04

Embedded package of Corruption du Portail: runner, journal, captures + state export, animation recorder, watchdog,
command line, dev-build bootstrap, window guard, virtual mouse / keyboard, and the `Tools~` launchers, scenario runner,
campaign, desync detector, contact sheets and videos.
