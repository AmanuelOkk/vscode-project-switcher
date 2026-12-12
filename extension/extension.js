'use strict';

const vscode = require('vscode');
const { access } = require('node:fs/promises');
const { execFile } = require('node:child_process');
const { homedir } = require('node:os');
const { join } = require('node:path');
const { promisify } = require('node:util');
const { request, isDisconnected } = require('./client');

const run = promisify(execFile);
const appName = 'VS Code Project Switcher.app';

async function showOverlay() {
  try {
    await request('show');
    return;
  } catch (error) {
    if (!isDisconnected(error)) throw error;
  }
  for (const app of [join(homedir(), 'Applications', appName), join('/Applications', appName)]) {
    try {
      await access(app);
    } catch (error) {
      if (error.code === 'ENOENT') continue;
      throw error;
    }
    await run('/usr/bin/open', [app]);
    // The native app takes a moment to open its local socket.
    for (let attempt = 0; attempt < 20; attempt += 1) {
      try {
        await request('show');
        return;
      } catch (error) {
        if (!isDisconnected(error)) throw error;
        await new Promise(resolve => setTimeout(resolve, 150));
      }
    }
    throw new Error('The desktop app opened without its local connection. Install the companion from this beta release.');
  }
  throw new Error('Install VS Code Project Switcher.app from this beta release in Applications or ~/Applications.');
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
  let timer;

  const supported = process.platform === 'darwin';
  function register(name, handler) {
    context.subscriptions.push(vscode.commands.registerCommand(name, async (...args) => {
      if (!supported) {
        vscode.window.showInformationMessage('Project Switcher Overlay requires desktop VS Code on macOS.');
        return;
      }
      try {
        await handler(...args);
      } catch (error) {
        const message = isDisconnected(error)
          ? 'Start the companion with Project Switcher: Show Desktop Overlay.'
          : error.message;
        vscode.window.showWarningMessage(message);
      }
    }));
  }

  const command = id => ({
    command: 'projectSwitcher.focus',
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
        tree.message = windows.length ? undefined : 'No open VS Code workspaces.';
      } catch (error) {
        windows = [];
        tree.message = isDisconnected(error)
          ? 'Start the companion with Project Switcher: Show Desktop Overlay.'
          : error.message;
      }
      changed.fire();
    })().finally(() => { pendingRefresh = undefined; });
    return pendingRefresh;
  }

  tree = vscode.window.createTreeView('projectSwitcher.openWorkspaces', {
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

  register('projectSwitcher.showOverlay', async () => { await showOverlay(); await refresh(); });
  register('projectSwitcher.refresh', refresh);
  register('projectSwitcher.focus', async id => { await request('focus', id); await refresh(); });
  register('projectSwitcher.pick', async () => {
    const { windows: openWindows } = await listWithCompanion();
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
}

async function listWithCompanion() {
  // Querying first keeps the overlay hidden if the user tucked it away.
  try {
    return await request('list');
  } catch (error) {
    if (!isDisconnected(error)) throw error;
    await showOverlay();
    return request('list');
  }
}

module.exports = { activate };
