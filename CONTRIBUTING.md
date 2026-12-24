# Contributing to Hettat

Hettat uses **Full Git Flow** with `master` as the default (production/release) branch and **Conventional Commits**.

## Branch Structure

| Branch | Purpose | Branches From | Merges Into |
| --- | --- | --- | --- |
| `master` | Always releasable; matches tagged releases (`vX.Y.Z`) | — | — |
| `develop` | Ongoing integration branch for upcoming releases | `master` | `release/*` |
| `feature/<short-name>` | New features, UI work, enhancements, refactors | `develop` | `develop` |
| `release/<version>` | Release prep (version bump in `pubspec.yaml`, final fixes, changelog) | `develop` | `master` (tagged `v<version>`) **and** `develop` |
| `hotfix/<short-name>` | Urgent production fixes for a released version | `master` | `master` (tagged) **and** `develop` |

> Tip: Keep branch names lowercase with hyphens (e.g. `feature/github-actions-release`, `hotfix/windows-path-escaping`). Never commit directly to `master` except when merging a `release/*` or `hotfix/*` branch.

## Daily Workflow

### 1. Start a feature
```bash
git checkout develop
git pull origin develop
git checkout -b feature/<short-name>
```

### 2. Commit using Conventional Commits
Format: `<type>(<optional-scope>): <short summary>`

Common types: `feat`, `fix`, `refactor`, `test`, `docs`, `chore`, `ci`

Examples:
- `feat(ui): add keyboard shortcut to toggle console`
- `fix(windows): handle spaces in bundled ffmpeg path`
- `ci: add Linux and Windows release workflow`

### 3. Verify locally before opening a PR
```bash
flutter analyze
flutter test
# On Linux, when verifying release builds:
flutter build linux --release --no-tree-shake-icons
```

### 4. Finish a feature
Push the branch, open a Pull Request targeting **`develop`**, and delete the feature branch after merging:
```bash
git push -u origin feature/<short-name>
```

## Cutting a Release (Protected-Branch Workflow)

Because both `master` and `develop` are protected (no direct pushes), releases use PRs end-to-end:

```bash
# 1. Start a release branch from develop
git checkout develop && git pull origin develop
git checkout -b release/1.1.0

# 2. Bump `version:` in pubspec.yaml (e.g. 1.1.0+2) and fix any release blockers
git commit -am "chore(release): prepare v1.1.0"
git push -u origin release/1.1.0
```

3. Open a PR **`release/1.1.0` → `master`**. Wait for CI (`Analyze & Test`, `Build Linux (x64)`, `Build Windows (x64)`, `Build macOS (Universal)`), merge with **Create a merge commit**, and delete `release/1.1.0` on GitHub.
4. Tag and push the release on `master` (this automatically triggers `.github/workflows/release.yml` to build and publish all release archives):
   ```bash
   git checkout master && git pull origin master
   git tag -a v1.1.0 -m "Release v1.1.0"
   git push origin v1.1.0
   ```
5. **Back-merge into `develop`**: Open a PR **`master` → `develop`** (`chore(release): back-merge v1.1.0 into develop`) so `develop` receives any release commits/version bump.
   - CI automatically reports `skipped` on `master` → `develop` back-merge PRs because `master` already passed CI.
   - **Do not** delete `master` after merging.
6. Clean up locally:
   ```bash
   git checkout develop && git pull origin develop
   git fetch origin --prune
   git branch -d release/1.1.0   # or -D after verifying it's in master
   ```

## Emergency Hotfix

```bash
# 1. Branch from master
git checkout master && git pull origin master
git checkout -b hotfix/<short-name>

# 2. Apply fix, bump patch version in pubspec.yaml, verify tests
git commit -am "fix(<scope>): <description>"
git push -u origin hotfix/<short-name>
```

3. Open a PR **`hotfix/<short-name>` → `master`**, merge with **Create a merge commit**, and delete the hotfix branch on GitHub.
4. Tag and push on `master` (triggers the Release workflow):
   ```bash
   git checkout master && git pull origin master
   git tag -a v1.0.1 -m "Hotfix v1.0.1"
   git push origin v1.0.1
   ```
5. Back-merge **`master` → `develop`** via PR (CI skips automatically) and do **not** delete `master`.
6. Clean up locally with `git fetch origin --prune && git branch -d hotfix/<short-name>`.

## Recommended GitHub Settings

If you protect branches in **Settings → Rules → Rulesets** on GitHub:
- **`master`**: Require pull request before merging, block force pushes and deletion, and require status checks: `Analyze & Test`, `Build Linux (x64)`, `Build Windows (x64)`, `Build macOS (Universal)`.
- **`develop`**: Require pull request before merging, block force pushes and deletion, and require status checks: `Analyze & Test`, `Build Linux (x64)`, `Build Windows (x64)`, `Build macOS (Universal)`.
- **Release artifacts**: Pushing a `v*` tag automatically publishes:
  - `Hettat-Setup-<tag>.exe` (Windows installer with bundled `ffmpeg.exe` & `ffprobe.exe`)
  - `hettat-windows-x64-with-ffmpeg-<tag>.zip` (portable Windows with bundled FFmpeg)
  - `hettat-windows-x64-<tag>.zip` (lightweight portable Windows)
  - `hettat-linux-x64-<tag>.tar.gz` (Linux x64)
  - `hettat-macos-universal-<tag>.dmg` (macOS Universal disk image — experimental)
  - `hettat-macos-universal-<tag>.zip` (macOS Universal portable archive — experimental)
  - *Note on macOS Universal builds:* macOS archives are kept Universal (`arm64` + `x86_64`) while the bundle size stays small (~22 MB). Once archive size grows substantially (e.g. if heavy native assets are ever bundled), split macOS packaging into separate `arm64` and `x64` artifacts.

### Future CI Tuning Ideas
CI already skips docs-only changes (`paths-ignore: ['**.md']`). If running full Linux, Windows, and macOS release builds on every code PR ever feels slow, consider:
- **Limit full desktop builds to `master` PRs** — keep `Analyze & Test` on every PR to `develop` and `master`, and add `if: github.base_ref == 'master' || github.ref == 'refs/heads/master'` to `build-linux`, `build-windows`, and `build-macos` (if enabled, only require `Analyze & Test` in the `develop` ruleset).
