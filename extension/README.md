# Workspace Switcher Overlay

Switch between existing VS Code windows from the **Workspace Switcher** view in Explorer or **Workspace Switcher: Switch Open Workspace** in the Command Palette. Workspace rows list their project root folders. Clicking a workspace or folder entry focuses that workspace window.

## Watch the 44-second demo

[![Switching between TrailMap and WeatherAPI in VS Code](https://raw.githubusercontent.com/AmanuelOkk/vscode-project-switcher/main/demos/workspace-switcher-preview.gif)](https://github.com/AmanuelOkk/vscode-project-switcher/blob/main/demos/workspace-switcher-demo.mp4)

[Watch the full video with music](https://github.com/AmanuelOkk/vscode-project-switcher/blob/main/demos/workspace-switcher-demo.mp4) · [Watch on LinkedIn](https://www.linkedin.com/posts/aman-okuba-b3532119b_vscode-macos-developertools-ugcPost-7538717909284630528-2dH7/)

See how to switch projects, drag the overlay, give an untitled workspace a display name, and use the overlay on a second monitor.

## Set up on macOS

1. Install the VS Code extension. If you downloaded a VSIX, use **Extensions: Install from VSIX…**.
2. Choose **Set Up Desktop Overlay** in the getting-started walkthrough, or follow the first-run prompt. If the companion is missing, choose **Install Companion**. The extension installs the bundled app in your user Applications folder and launches it. If you already have the app, setup opens that copy. You can also run **Workspace Switcher: Set Up Desktop Overlay** later.
3. Select **Enable Accessibility** in the overlay and grant access in macOS System Settings.
4. Expand **Workspace Switcher** in Explorer or use the Command Palette picker.

The companion needs macOS 14 or later. Install the VSIX that matches your Mac’s architecture. The companion uses an ad-hoc signature, and a replacement build may require a new Accessibility grant. A standalone companion ZIP is also available from [GitHub Releases](https://github.com/AmanuelOkk/vscode-project-switcher/releases).

The extension and companion communicate over a per-user Unix socket. The companion sends window names and workspace folder labels to the extension locally. There is no telemetry or network service.
