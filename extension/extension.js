'use strict';

const vscode = require('vscode');
const { execFile } = require('node:child_process');
const { promisify } = require('node:util');
const { request, isDisconnected } = require('./client');
const { updateCompanion, findCompanion, canInstallCompanion, installCompanion } = require('./installer');

const run = promisify(execFile);
const setupPromptKey = 'desktopSetupOfferedV2';
const companionReadyKey = 'workspaceSwitcher.companionReady';

async function showOverlay() {
  try {
    await request('show');
    return true;
  } catch (error) {
    if (!isDisconnected(error)) throw error;
  }
  const app = await findCompanion();
  if (!app) return false;
  await run('/usr/bin/open', [app]);
  // The native app takes a moment to open its local socket.
  for (let attempt = 0; attempt < 20; attempt += 1) {
    try {
      await request('show');
      return true;
    } catch (error) {
      if (!isDisconnected(error)) throw error;
      await new Promise(resolve => setTimeout(resolve, 150));
    }
  }
  throw new Error('The desktop app opened without its local connection. Check that the current companion is installed.');
}

function describeWindow(window) {
  return [window.isActive ? 'Active' : null, window.isMinimized ? 'Minimized' : null]
    .filter(Boolean).join(' · ');
}

function activate(context) {
  const changed = new vscode.EventEmitter();
  let windows = [];
  let tree;
  let pendingRefresh;
  let pendingSetup;
  let timer;

  const supported = process.platform === 'darwin';
  async function checkForUpdate() {
    const key = 'companionCheckedVersion';
    const version = context.extension.packageJSON.version;
    if (!supported || context.globalState.get(key) === version) return;
    if (await updateCompanion()) {
      void vscode.window.showInformationMessage('Project Switcher companion updated. Check Accessibility access if your workspace list stays empty.');
    }
    await context.globalState.update(key, version);
  }
  const updateFinished = checkForUpdate().catch(error => {
    void vscode.window.showWarningMessage(`Could not update Project Switcher. ${error.message} Reload VS Code to retry.`);
  });

  function register(name, handler) {
    context.subscriptions.push(vscode.commands.registerCommand(name, async (...args) => {
      if (!supported) {
        vscode.window.showInformationMessage('Workspace Switcher Overlay requires desktop VS Code on macOS.');
        return;
      }
      try {
        await updateFinished;
        await handler(...args);
      } catch (error) {
        const message = isDisconnected(error)
          ? 'Start the companion with Workspace Switcher: Show Desktop Overlay.'
          : error.message;
        vscode.window.showWarningMessage(message);
      }
    }));
  }

  const command = id => ({
    command: 'workspaceSwitcher.focus',
    title: 'Focus Workspace Window',
    arguments: [id]
  });

  function refresh() {
    if (pendingRefresh) return pendingRefresh;
    pendingRefresh = (async () => {
      if (!supported) {
        tree.message = 'Available in desktop VS Code on macOS.';
        return;
      }
      try {
        windows = (await request('list')).windows;
        await vscode.commands.executeCommand('setContext', companionReadyKey, true);
        tree.message = windows.length ? undefined : 'No open VS Code workspaces.';
      } catch (error) {
        windows = [];
        await vscode.commands.executeCommand('setContext', companionReadyKey, false);
        tree.message = isDisconnected(error)
          ? 'Run Workspace Switcher: Set Up Desktop Overlay.'
          : error.message;
      }
      changed.fire();
    })().finally(() => { pendingRefresh = undefined; });
    return pendingRefresh;
  }

  tree = vscode.window.createTreeView('workspaceSwitcher.openWorkspaces', {
    treeDataProvider: {
      onDidChangeTreeData: changed.event,
      getChildren(window) {
        return window ? window.rootFolders.map((folder, index) => ({ window, folder, index })) : windows;
      },
      getTreeItem(entry) {
        if (entry.window) {
          const item = new vscode.TreeItem(entry.folder, vscode.TreeItemCollapsibleState.None);
          item.id = `${entry.window.id}/${entry.index}`;
          item.iconPath = new vscode.ThemeIcon('folder');
          item.command = command(entry.window.id);
          return item;
        }
        const item = new vscode.TreeItem(entry.project, entry.rootFolders.length
          ? vscode.TreeItemCollapsibleState.Expanded
          : vscode.TreeItemCollapsibleState.None);
        item.id = entry.id;
        item.description = describeWindow(entry);
        item.iconPath = new vscode.ThemeIcon('window');
        item.command = command(entry.id);
        return item;
      }
    }
  });

  function setup() {
    if (pendingSetup) return pendingSetup;
    pendingSetup = (async () => {
      if (await showOverlay()) return true;
      if (!await canInstallCompanion()) {
        throw new Error('Get the VSIX for your Mac’s architecture. The companion requires macOS 14 or later.');
      }
      await context.globalState.update(setupPromptKey, true);
      const choice = await vscode.window.showInformationMessage(
        'Install the bundled Project Switcher companion in your user Applications folder?',
        'Install Companion', 'Not Now'
      );
      if (choice !== 'Install Companion') return false;
      await vscode.window.withProgress({
        location: vscode.ProgressLocation.Notification,
        title: 'Setting up Project Switcher'
      }, async () => {
        await installCompanion();
        await showOverlay();
      });
      void vscode.window.showInformationMessage(
        'In the overlay, click Enable Accessibility and grant access in macOS System Settings.'
      );
      return true;
    })().finally(() => { pendingSetup = undefined; });
    return pendingSetup;
  }

  const setupAndRefresh = async () => { if (await setup()) await refresh(); };
  register('workspaceSwitcher.setup', setupAndRefresh);
  register('workspaceSwitcher.showOverlay', setupAndRefresh);
  register('workspaceSwitcher.refresh', refresh);
  register('workspaceSwitcher.focus', async id => { await request('focus', id); await refresh(); });
  register('workspaceSwitcher.pick', async () => {
    let listing;
    try {
      listing = await request('list');
    } catch (error) {
      if (!isDisconnected(error)) throw error;
      if (!await setup()) return;
      listing = await request('list');
    }
    const { windows: openWindows } = listing;
    if (!openWindows.length) {
      vscode.window.showInformationMessage('No open VS Code workspaces.');
      return;
    }
    const choice = await vscode.window.showQuickPick(openWindows.map(window => ({
      label: window.project,
      description: describeWindow(window),
      detail: window.rootFolders.join(' · '),
      id: window.id
    })), {
      placeHolder: 'Switch to an open VS Code window',
      matchOnDescription: true,
      matchOnDetail: true
    });
    if (choice) await request('focus', choice.id);
  });

  function updatePolling() {
    clearInterval(timer);
    if (tree.visible) {
      void refresh();
      timer = setInterval(() => { void refresh(); }, 3000);
    }
  }
  context.subscriptions.push(changed, tree, tree.onDidChangeVisibility(updatePolling),
    { dispose: () => clearInterval(timer) });
  updatePolling();
  if (supported && !context.globalState.get(setupPromptKey)) {
    void (async () => {
      await updateFinished;
      let running = false;
      try {
        await request('list');
        running = true;
      } catch (error) {
        // A running companion may need Accessibility approval before it can list windows.
        running = !isDisconnected(error);
      }
      if (running || await findCompanion()) {
        await context.globalState.update(setupPromptKey, true);
        const choice = await vscode.window.showInformationMessage(
          'Workspace Switcher found the macOS companion.', 'Set Up Desktop Overlay'
        );
        if (choice === 'Set Up Desktop Overlay') await setupAndRefresh();
      } else if (await canInstallCompanion()) {
        await setupAndRefresh();
      }
    })().catch(error => vscode.window.showWarningMessage(error.message));
  }
}

module.exports = { activate };
