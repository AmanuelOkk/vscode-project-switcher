# Workspace Pulse for macOS

Switch between open VS Code windows with one click. See which projects are running AI tasks, which have finished, and where an assistant needs your input.

**Apple silicon · macOS 14+ · VS Code 1.95+**

[![Workspace Pulse showing sample Codex, Claude and Gemini activity](https://raw.githubusercontent.com/AmanuelOkk/vscode-project-switcher/main/docs/workspace-pulse.gif)](https://github.com/AmanuelOkk/vscode-project-switcher/blob/main/docs/workspace-pulse.mp4)

[Watch the 25-second demo](https://github.com/AmanuelOkk/vscode-project-switcher/blob/main/docs/workspace-pulse.mp4) · The demo uses sample AI activity.

The Swift companion lists open VS Code windows and switches between them using macOS Accessibility. Install the [Workspace Pulse extension](https://marketplace.visualstudio.com/items?itemName=AmanOkuba.workspace-switcher-overlay) for workspace registration and AI activity reporting. The extension is maintained separately.

## Local data

**Record workspace switches** is on by default. Records stay on this Mac and can include project names, filenames derived from window titles, window IDs, times, switch methods and results. Turn recording off to stop new entries. Existing logs remain until rotated or deleted. Choose **Open Switch Audit Folder** from the menu bar to inspect or delete them. The companion keeps a current file and one backup, each about 5 MB at most.

The extension and companion communicate through a local per-user socket. The extension receives workspace names and root folder labels. Switch records are never uploaded.

### Optional crash reports

In the companion’s menu bar, enable **Offer Crash Reports on Launch** to review the latest new crash the next time the app starts. This is off by default. Turn it off in the same menu. **Review Latest Crash Report…** runs a one-time check even when automatic checks are off.

The app reads its own macOS crash reports in `~/Library/Logs/DiagnosticReports`. The preview includes the app version and build, macOS version, exception type, signal and up to eight app frame offsets. It excludes workspace names, file paths and switch history. Dismiss the preview to skip sharing. **Copy & Open GitHub** copies the summary and opens a blank issue form. Paste the summary and submit the issue only if you want to share it publicly. The companion never uploads a report automatically.

## Build from source

Requires macOS 14 or later and the Swift 6 toolchain. From this directory:

```sh
./build-app.sh
open ".build/VS Code Project Switcher.app"
```

On the first run, choose **Enable Accessibility** in the overlay and turn on **VS Code Project Switcher** in **System Settings → Privacy & Security → Accessibility**. Once macOS grants access, the list refreshes automatically.

The build script signs the app locally. A rebuild can invalidate the previous Accessibility grant even if System Settings still shows it enabled. Remove the old **VS Code Project Switcher** entry, choose **Enable Accessibility** in the running overlay again, and approve the current build.

The app reads open window titles locally and displays the workspace portion of the standard macOS VS Code window title. A customized VS Code window title may change the displayed name.

Under named and untitled workspaces, the overlay lists the root folders from their local VS Code workspace files. If more than one workspace has the same title, it uses VS Code’s saved window positions to match the folders to their windows. If the association is ambiguous, the row shows the workspace title alone.

## Naming untitled workspaces

Right-click an **Untitled (Workspace)** row to choose an action.

- **Rename in Overlay…** sets a local display name on all overlays. When the app can identify the workspace file, the name survives restarts. Otherwise the dialog explains that the name applies only to the current window and session.
- **Reset Display Name** removes the overlay name.
- **Save Workspace As…** brings the window forward and opens VS Code’s save dialog. Choose the filename and location there. Once saved, the overlay follows the new workspace title. If the app cannot verify the focused window or find the English menu command, use VS Code’s File menu directly.

## Audit details for developers

Open the gear to see **Switch accuracy** across retained records. Expand **Recent mismatches** for the last three requested and observed workspace pairs. For raw records, select **Open Switch Audit Folder** from the menu bar. The app writes one JSON line per completed switch request to `~/Library/Logs/VS Code Project Switcher/switches.jsonl`. The file rotates at 5 MB and keeps one previous file. These records stay on this Mac and can be deleted. The log contains UTC timestamps, request sources, window IDs, project labels derived from window titles, activation methods, elapsed milliseconds, outcomes and any action error. Labels can contain filenames when VS Code displays only a file name.

Run `python3 scripts/switch-report.py` to review mismatches and counts. A confirmed switch requires two consecutive matching samples, with the last at least 600 ms after the request. After about two seconds a different focused window counts as a mismatch and missing focus counts as unverified. A later request supersedes any pending check. Changing focus manually during verification can affect the result. The percentage includes only confirmed and mismatched requests. Ordinary window changes outside the switcher are excluded.

## Login startup

To start the companion at login, add **VS Code Project Switcher** in **System Settings → General → Login Items & Extensions**. Use **Hide Overlays** in the menu bar to hide them for the current session.

If you previously configured the optional per-user `local.vscode-project-switcher` LaunchAgent, these commands disable it and stop its current instance:

```sh
launchctl disable "gui/$(id -u)/local.vscode-project-switcher"
launchctl bootout "gui/$(id -u)/local.vscode-project-switcher"
```
