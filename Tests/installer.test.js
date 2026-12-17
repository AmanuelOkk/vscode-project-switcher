'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs/promises');
const { join } = require('node:path');
const { tmpdir } = require('node:os');
const { execFileSync } = require('node:child_process');
const { installCompanion, canInstallCompanion } = require('../extension/installer');

test('update a temporary copy of the bundled Mac companion', async t => {
  if (!await canInstallCompanion()) return t.skip('Requires the platform-specific companion ZIP');
  const dir = await fs.mkdtemp(join(tmpdir(), 'switcher-test-'));
  t.after(() => fs.rm(dir, { recursive: true, force: true }));
  const app = await installCompanion(dir);
  const plist = join(app, 'Contents', 'Info.plist');
  const set = (key, value) => execFileSync('/usr/bin/plutil', ['-replace', key, '-string', value, plist]);
  const original = await fs.readFile(plist);
  assert.equal(await installCompanion(dir, true), false);
  set('CFBundleVersion', '99999');
  assert.equal(await installCompanion(dir, true), false);
  set('CFBundleVersion', '0');
  const updates = await Promise.all([installCompanion(dir, true), installCompanion(dir, true)]);
  assert.deepEqual(updates.sort(), [false, true]);
  assert.deepEqual(await fs.readFile(plist), original);
  set('CFBundleShortVersionString', '0.0.1');
  set('CFBundleIdentifier', 'different.app');
  await assert.rejects(installCompanion(dir, true), /identity/);
  set('CFBundleIdentifier', 'local.vscode-project-switcher');
  assert.equal(await installCompanion(dir, true), true);
  assert.deepEqual(await fs.readFile(plist), original);
  assert.deepEqual(await fs.readdir(dir), ['VS Code Project Switcher.app']);
});
