'use strict';

const { execFile } = require('node:child_process');
const { access, lstat, mkdir, mkdtemp, rename, rm } = require('node:fs/promises');
const { homedir, release } = require('node:os');
const { join } = require('node:path');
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

async function installCompanion(applicationsDirectory = userApplications) {
  if (!await canInstallCompanion()) {
    throw new Error('This VSIX does not include a companion for your Mac. Project Switcher requires macOS 14 or later.');
  }
  await mkdir(applicationsDirectory, { recursive: true });
  const destination = join(applicationsDirectory, appName);
  if (await exists(destination)) {
    if (await exists(join(destination, 'Contents', 'MacOS', 'ProjectSwitcher'))) return destination;
    throw new Error('There is already an item named VS Code Project Switcher.app in your Applications folder.');
  }

  const staging = await mkdtemp(join(applicationsDirectory, '.project-switcher-'));
  try {
    await run('/usr/bin/ditto', ['-x', '-k', bundledArchive, staging]);
    const app = join(staging, appName);
    if (!(await lstat(app)).isDirectory()) throw new Error('The bundled companion is not an application directory.');
    await run('/usr/bin/codesign', ['--verify', '--strict', app]);
    const { stdout } = await run('/usr/bin/plutil', [
      '-extract', 'CFBundleIdentifier', 'raw', join(app, 'Contents', 'Info.plist')
    ]);
    if (stdout.trim() !== 'local.vscode-project-switcher') {
      throw new Error('The bundled companion has an unexpected identity.');
    }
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

module.exports = { findCompanion, canInstallCompanion, installCompanion };
