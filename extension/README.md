# Project Switcher Overlay

Switch between existing VS Code windows from the **Open Workspaces** view in Explorer or **Project Switcher: Switch Open Workspace** in the Command Palette. Workspace rows list their project root folders. Clicking a workspace or folder entry focuses that workspace window.

## macOS beta setup

1. Download the companion ZIP from [GitHub Releases](https://github.com/AmanuelOkk/vscode-project-switcher/releases), unzip it, and move **VS Code Project Switcher.app** to Applications or your user Applications folder.
2. In VS Code, run **Extensions: Install from VSIX…** and select this extension’s VSIX.
3. Run **Project Switcher: Show Desktop Overlay**. Select **Enable Accessibility** in the overlay and approve the companion app in System Settings.
4. Expand **Open Workspaces** in Explorer or use the Command Palette picker.

The companion needs macOS 14 or later. This beta companion is built for Apple silicon and uses a local ad-hoc signature. A replacement build may require a new Accessibility grant. If macOS blocks a downloaded beta, use the system’s **Privacy & Security** controls after verifying you trust the source.

The extension and companion communicate over a per-user Unix socket. The companion sends window names and workspace folder labels to the extension locally. There is no telemetry or network service.
