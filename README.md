# VS Code Project Switcher

A macOS overlay that shows open VS Code and VS Code Insiders windows on each connected display. Click a project to bring its window forward, including when the window is minimized. The dot marks the active window. Each chevron collapses its own list, and the menu bar icon can hide or show all overlays.

## Watch the 44-second demo

[![Switching between TrailMap and WeatherAPI in VS Code](https://raw.githubusercontent.com/AmanuelOkk/vscode-project-switcher/main/demos/workspace-switcher-preview.gif)](https://github.com/AmanuelOkk/vscode-project-switcher/blob/main/demos/workspace-switcher-demo.mp4)

[Watch the full video with music](https://github.com/AmanuelOkk/vscode-project-switcher/blob/main/demos/workspace-switcher-demo.mp4) · [Watch on LinkedIn](https://www.linkedin.com/posts/aman-okuba-b3532119b_vscode-macos-developertools-ugcPost-7538717909284630528-2dH7/)

See how to switch projects, drag the overlay, give an untitled workspace a display name, and use the overlay on a second monitor.

Drag the title area or any edge to reposition an overlay on its display. The app remembers each display’s position across rearrangements, reconnects, and restarts. Choose **Reset Overlay Positions** from the menu bar icon to return every overlay to its upper-left corner.

## Run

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

## Login startup

To start the companion at login, add **VS Code Project Switcher** in **System Settings → General → Login Items & Extensions**. Use **Show or Hide Overlays** in the menu bar to hide them for the current session.

If you previously configured the optional per-user `local.vscode-project-switcher` LaunchAgent, these commands disable it and stop its current instance:

```sh
launchctl disable "gui/$(id -u)/local.vscode-project-switcher"
launchctl bootout "gui/$(id -u)/local.vscode-project-switcher"
```

## VS Code extension beta

Run `./package-beta.sh` to produce a platform-specific VSIX with the bundled companion and a standalone companion ZIP in `.build/beta/`. Users who install the VSIX can set up the companion from inside VS Code. The [extension README](extension/README.md) includes setup and usage instructions.

The extension is packaged for the `AmanOkuba` Marketplace publisher.
