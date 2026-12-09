# LocalSend In-App Auto-Updater (Fork Guide)

This fork extends upstream [`localsend/localsend`](https://github.com/localsend/localsend) with an in-app Windows auto-updater and GitHub Actions automation to keep fork releases synced with upstream.

## How It Works

1. **Upstream Sync (`.github/workflows/fork_sync_upstream.yml`)**
   - Runs daily (and via manual `workflow_dispatch`).
   - Checks `https://api.github.com/repos/localsend/localsend/releases/latest`.
   - When a newer upstream tag appears (for example `v1.20.0`), it merges that tag into `main` while keeping this fork's workflows intact, tags the commit, and triggers the Windows build & release workflow.
   - If a merge conflict ever occurs, it opens a GitHub Issue on the fork with the conflicting file list and resolution steps.

2. **Windows Build & Release (`.github/workflows/fork_release_windows.yml`)**
   - Runs `flutter analyze` and `flutter test`.
   - Builds LocalSend for Windows with `--dart-define=UPDATE_REPO=${{ github.repository }}` so the compiled binary automatically checks your fork's GitHub Releases.
   - Packages both:
     - `LocalSend-<version>-windows-x86-64.exe` (Inno Setup installer with `/LAUNCHAFTERUPDATE=1` silent relaunch support)
     - `LocalSend-<version>-windows-x86-64.zip` (portable archive)
     - `SHA256SUMS.txt` (verified by the in-app updater before installing)
   - Publishes them as a GitHub Release on your fork.

3. **In-App Auto-Updater (`app/lib/util/native/app_updater.dart`, `app/lib/provider/update_provider.dart`)**
   - On desktop startup (when enabled in **Settings → Updates / Pembaruan**), checks GitHub Releases API (`releases/latest`).
   - Shows an **Update Available** dialog with release notes and download progress.
   - Downloads the matching Windows `.exe` (installer mode) or `.zip` (portable mode), verifies its SHA-256 checksum, launches the silent updater, exits the running app, and relaunches the updated version automatically.
   - Portable updates preserve `settings.json`.
   - In **Advanced Settings**, you can inspect or change the GitHub source repository (`owner/repo` or GitHub URL).

## Local Build Command (Windows)

```powershell
cd app
flutter pub get
flutter build windows --dart-define=UPDATE_REPO=<your-github-username>/localsend
```
