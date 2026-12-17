# Workspace Switcher Overlay

Switch between open VS Code projects from a floating panel on each display. The panel remembers its position and can shrink to a draggable icon.

## Watch the 62-second demo

[![Switching between TrailMap and WeatherAPI in VS Code](https://raw.githubusercontent.com/AmanuelOkk/vscode-project-switcher/main/demos/workspace-switcher-preview-0.3.gif)](https://github.com/AmanuelOkk/vscode-project-switcher/blob/main/demos/workspace-switcher-demo.mp4)

[Watch the full video with music](https://github.com/AmanuelOkk/vscode-project-switcher/blob/main/demos/workspace-switcher-demo.mp4)

Follow TrailMap and WeatherAPI across two displays. At 0:21, rename an untitled workspace. At 0:44, minimize, drag and restore the icon. At 0:52, open the accuracy panel. The counts shown are from one local session history.

## Install or update on macOS

This release supports **Apple silicon Macs running macOS 14 or later** with VS Code 1.95 or later.

1. Install or update [Workspace Switcher Overlay](https://marketplace.visualstudio.com/items?itemName=AmanOkuba.workspace-switcher-overlay) in VS Code.
2. **Already installed the companion?** Reload VS Code after updating the extension. It automatically upgrades older copies in `~/Applications` or `/Applications` and restarts the app if it was running. If the system folder requires administrator access, quit the app and move it to `~/Applications`, then reload VS Code.
3. **First installation?** Press **⇧⌘P**, run **Workspace Switcher: Set Up Desktop Overlay**, and choose **Install Companion**. The extension installs the bundled app in `~/Applications` and opens it.
4. Click **Enable Accessibility** and allow **VS Code Project Switcher** under **System Settings → Privacy & Security → Accessibility**. If an old entry is already enabled but the list stays empty, remove it and add the new app from `~/Applications`.

## Switch workspaces

Open two projects in separate VS Code windows. Click a project in **VS Code Projects** to bring it forward. The blue dot follows the active window. You can also use **Workspace Switcher** in Explorer or run **Workspace Switcher: Switch Open Workspace** from the Command Palette.

The companion checks the selected window before switching and verifies focus afterward. If it blocks a stale or ambiguous selection, wait for the list to refresh and select the project again. For identical window titles, use VS Code’s Window menu to choose the intended window.

## Move, minimize and reopen

| Control | Action |
| --- | --- |
| Title or edge | Drag the panel. Each display remembers its own position. |
| Chevron | Collapse or expand the list on this display. |
| Yellow **−** | Minimize to a floating icon. Drag anywhere on it to move it. Click once to restore the panel. |
| Red **×** | Hide this panel while keeping the companion and VS Code running. |
| Menu bar → **Show Overlays** | Restore hidden or minimized panels on all displays. If the menu bar icon is missing, run **Workspace Switcher: Show Desktop Overlay** in VS Code. |
| Gear | Show or hide root folders and minimized windows, review accuracy, or reset overlay positions. |

Right-click **Untitled (Workspace)** to **Rename in Overlay…**, **Reset Display Name**, or **Save Workspace As…**. An overlay name leaves VS Code’s title unchanged. If the file cannot be identified, the name lasts only for the current window and session.

## Review accuracy and privacy

Click the gear beside **VS Code Projects**. **Switch accuracy** divides confirmed switches by confirmed switches plus mismatches. Blocked, superseded and unverified requests are excluded. Expand **Recent mismatches** to compare the last three requested and observed destinations. Changing focus during verification can affect the result.

**Record workspace switches** is on by default. Records stay on this Mac and can include project names, filenames derived from window titles, window IDs, times, switch methods and results. Turn recording off to stop new entries. Existing logs remain until rotated or deleted. Choose **Open Switch Audit Folder** from the menu bar to inspect or delete them. The companion keeps a current file and one backup, each about 5 MB at most.

The extension and companion communicate through a local per-user socket. The extension receives workspace names and root folder labels. Switch records are never uploaded.

### Optional crash reports

In the companion’s menu bar, enable **Offer Crash Reports on Launch** to review the latest new crash the next time the app starts. This is off by default. Turn it off in the same menu. **Review Latest Crash Report…** runs a one-time check even when automatic checks are off.

The app reads its own macOS crash reports in `~/Library/Logs/DiagnosticReports`. The preview includes the app version and build, macOS version, exception type, signal and up to eight app frame offsets. It excludes workspace names, file paths and switch history. Dismiss the preview to skip sharing. **Copy & Open GitHub** copies the summary and opens a blank issue form. Paste the summary and submit the issue only if you want to share it publicly. The companion never uploads a report automatically.
