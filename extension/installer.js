'use strict';

const { execFile } = require('node:child_process');
const { access, lstat, mkdir, mkdtemp, rename, rm } = require('node:fs/promises');
const { homedir, release, tmpdir } = require('node:os');
const { join, dirname } = require('node:path');
const { promisify } = require('node:util');

const run = promisify(execFile);
const appName = 'VS Code Project Switcher.app';
const userApplications = join(homedir(), 'Applications');
const architectures = { arm64: 'arm64', x64: 'x64' };
const bundledArchive = join(__dirname, 'resources', `ProjectSwitcher-darwin-${architectures[process.arch]}.zip`);

async function exists(path) {
  try {
    await access(path);
    return true;
  } catch (error) {
    if (error.code === 'ENOENT' || error.code === 'ENOTDIR') return false;
    throw error;
  }
}

async function findCompanion() {
  for (const folder of [userApplications, '/Applications']) {
    const app = join(folder, appName);
    if (await exists(join(app, 'Contents', 'MacOS', 'ProjectSwitcher'))) return app;
  }
}

async function canInstallCompanion() {
  return process.platform === 'darwin' && Number.parseInt(release(), 10) >= 23
    && Boolean(architectures[process.arch]) && await exists(bundledArchive);
}

async function version(app) {
  if (!(await lstat(app)).isDirectory() ||
      !(await lstat(join(app, 'Contents', 'MacOS', 'ProjectSwitcher'))).isFile()) {
    throw new Error(`Unexpected application at ${app}.`);
  }
  const { stdout } = await run('/usr/bin/plutil', [
    '-convert', 'json', '-o', '-', join(app, 'Contents', 'Info.plist')
  ]);
  const info = JSON.parse(stdout);
  if (info.CFBundleIdentifier !== 'local.vscode-project-switcher' ||
      info.CFBundleExecutable !== 'ProjectSwitcher') {
    throw new Error(`Unexpected application identity at ${app}.`);
  }
  return [info.CFBundleShortVersionString, info.CFBundleVersion].flatMap(value => {
    if (typeof value !== 'string' || !/^\d+(\.\d+){0,2}$/.test(value)) {
      throw new Error(`Invalid companion version at ${app}.`);
    }
    return value.split('.').map(Number).concat(0, 0).slice(0, 3);
  });
}

function newer(candidate, current) {
  const i = candidate.findIndex((part, index) => part !== current[index]);
  return i >= 0 && candidate[i] > current[i];
}

async function quitIfRunning(path) {
  // Match the full path so a separate development or system copy stays running.
  const { stdout } = await run('/usr/bin/osascript', ['-l', 'JavaScript', '-e', `
    ObjC.import('AppKit')
    function run(args) {
      const apps = $.NSRunningApplication.runningApplicationsWithBundleIdentifier('local.vscode-project-switcher')
      for (let i = 0; i < apps.count; i++) {
        const app = apps.objectAtIndex(i)
        if (ObjC.unwrap(app.bundleURL.path) !== args[0]) continue
        const pid = app.processIdentifier
        app.terminate
        return String(pid)
      }
    }
  `, path]);
  const pid = Number(stdout.trim());
  if (!Number.isSafeInteger(pid) || pid <= 0) return false;
  // AppKit can report stale termination state while osascript is waiting.
  for (let attempt = 0; attempt < 50; attempt++) {
    try {
      process.kill(pid, 0);
    } catch (error) {
      if (error.code === 'ESRCH') return true;
      throw error;
    }
    await new Promise(resolve => setTimeout(resolve, 100));
  }
  throw new Error('Quit Project Switcher and reload VS Code to retry.');
}

async function replaceOlder(app, destination) {
  const candidate = await version(app);
  if (!newer(candidate, await version(destination))) return false;
  // Serialize replacements across extension hosts. Never clean up a failed restore.
  const backup = join(dirname(destination), '.project-switcher-backup');
  const previous = join(backup, appName);
  for (let attempt = 0; ; attempt++) {
    try {
      await mkdir(backup);
      break;
    } catch (error) {
      if (error.code !== 'EEXIST') throw error;
      if (attempt >= 80) throw new Error(`Another update may be underway. Check ${backup} if the problem persists.`);
      await new Promise(resolve => setTimeout(resolve, 100));
    }
  }
  let restart = false;
  let preserve = false;
  try {
    if (!newer(candidate, await version(destination))) return false;
    restart = await quitIfRunning(destination);
    await rename(destination, previous);
    try {
      await rename(app, destination);
    } catch (error) {
      try {
        await rename(previous, destination);
      } catch {
        preserve = true;
        throw new Error(`Restore the previous companion from ${previous}.`);
      }
      throw error;
    }
    return true;
  } finally {
    if (!preserve) {
      await rm(backup, { recursive: true, force: true });
      if (restart) await run('/usr/bin/open', [destination]);
    }
  }
}

async function installCompanion(applicationsDirectory = userApplications, update = false) {
  if (!await canInstallCompanion()) {
    throw new Error('This VSIX does not include a companion for your Mac. Project Switcher requires macOS 14 or later.');
  }
  await mkdir(applicationsDirectory, { recursive: true });
  const destination = join(applicationsDirectory, appName);
  if (!update && await exists(destination)) {
    if (await exists(join(destination, 'Contents', 'MacOS', 'ProjectSwitcher'))) return destination;
    throw new Error('There is already an item named VS Code Project Switcher.app in your Applications folder.');
  }

  const staging = await mkdtemp(join(update && applicationsDirectory === '/Applications' ? tmpdir() : applicationsDirectory, '.project-switcher-'));
  try {
    await run('/usr/bin/ditto', ['-x', '-k', bundledArchive, staging]);
    const app = join(staging, appName);
    if (!(await lstat(app)).isDirectory()) throw new Error('The bundled companion is not an application directory.');
    await run('/usr/bin/codesign', ['--verify', '--strict', app]);
    if (update) return await replaceOlder(app, destination);
    await version(app);
    try {
      await rename(app, destination);
    } catch (error) {
      // A second VS Code window may have installed the companion while this one was unpacking it.
      if (!['EEXIST', 'ENOTEMPTY'].includes(error.code)
        || !await exists(join(destination, 'Contents', 'MacOS', 'ProjectSwitcher'))) throw error;
    }
    return destination;
  } finally {
    await rm(staging, { recursive: true, force: true });
  }
}

async function updateCompanion() {
  if (!await canInstallCompanion()) return false;
  const installed = await findCompanion();
  if (!installed) return false;
  return installCompanion(dirname(installed), true);
}

module.exports = { updateCompanion, findCompanion, canInstallCompanion, installCompanion };
