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

## Cutting a Release

```bash
# 1. Start release branch from develop
git checkout develop && git pull origin develop
git checkout -b release/1.1.0

# 2. Bump `version:` in pubspec.yaml (e.g. 1.1.0+2) and fix any release blockers
git commit -am "chore(release): prepare v1.1.0"

# 3. Open PR into master (or merge locally with --no-ff), then tag
git checkout master && git pull origin master
git merge --no-ff release/1.1.0
git tag -a v1.1.0 -m "Release v1.1.0"
git push origin master --tags

# 4. Merge back into develop so release fixes/version bump stay in sync
git checkout develop && git pull origin develop
git merge --no-ff release/1.1.0
git push origin develop

# 5. Clean up
git branch -d release/1.1.0
```

## Emergency Hotfix

```bash
git checkout master && git pull origin master
git checkout -b hotfix/<short-name>

# Apply fix, bump patch version in pubspec.yaml, verify tests
git commit -am "fix(<scope>): <description>"

# Merge into master and tag
git checkout master && git merge --no-ff hotfix/<short-name>
git tag -a v1.0.1 -m "Hotfix v1.0.1"
git push origin master --tags

# Merge back into develop
git checkout develop && git merge --no-ff hotfix/<short-name>
git push origin develop

git branch -d hotfix/<short-name>
```

## Recommended GitHub Settings

If you protect branches in **Settings → Rules → Rulesets** on GitHub:
- **`master`**: Require pull request before merging, block force pushes and deletion, and require status checks: `Analyze & Test`, `Build Linux (x64)`, `Build Windows (x64)`.
- **`develop`**: Require pull request before merging, block force pushes and deletion, and require status checks: `Analyze & Test`, `Build Linux (x64)`, `Build Windows (x64)`.
- **Optional (`BUNDLE_WINDOWS_FFMPEG`)**: In **Settings → Secrets and variables → Actions → Variables**, set `BUNDLE_WINDOWS_FFMPEG=true` if you want tagged Windows releases to automatically bundle `ffmpeg.exe` and `ffprobe.exe`.

### Future CI Tuning Ideas
If running full Linux and Windows release builds on every PR ever feels slow, consider either tweak in `.github/workflows/ci.yml`:
1. **Skip CI on docs-only changes** — add `paths-ignore: ['**.md']` under `push` and `pull_request` so edits to `README.md` / `CONTRIBUTING.md` don't trigger builds.
2. **Limit full desktop builds to `master` PRs** — keep `Analyze & Test` on every PR to `develop` and `master`, and add `if: github.base_ref == 'master' || github.ref == 'refs/heads/master'` to `build-linux` and `build-windows` (if enabled, only require `Analyze & Test` in the `develop` ruleset).
