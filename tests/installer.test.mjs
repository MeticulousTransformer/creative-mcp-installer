import { test } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { spawnSync } from 'node:child_process';

const root = path.resolve(import.meta.dirname, '..');

// Only external commands are faked: exercise the actual shell installer.
function installer(t, npmExit = 0, codexExit = 0, extraArgs = [], existing = false) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'creative installer '));
  t.after(() => fs.rmSync(dir, { recursive: true, force: true }));
  const log = path.join(dir, 'commands');
  for (const [command, body] of Object.entries({
    npm: `printf '%s\\n' "$*" >> "$TEST_COMMAND_LOG"\nexit ${npmExit}`,
    codex: `if [ "$2" = get ]; then exit ${existing ? 0 : 1}; fi\nprintf 'codex %s\\n' "$*" >> "$TEST_COMMAND_LOG"\nexit ${codexExit}`,
    claude: `if [ "$2" = get ]; then exit ${existing ? 0 : 1}; fi\nprintf 'claude %s\\n' "$*" >> "$TEST_COMMAND_LOG"`,
    gemini: 'exit 0',
  })) fs.writeFileSync(path.join(dir, command), '#!/bin/bash\n' + body + '\n', { mode: 0o755 });
  const desktop = path.join(dir, 'claude-desktop-support', 'claude_desktop_config.json');
  const gemini = path.join(dir, 'dot-gemini', 'settings.json');
  fs.mkdirSync(path.dirname(desktop));
  if (existing) fs.writeFileSync(desktop, JSON.stringify({ mcpServers: { godot: { command: 'old', args: [] } } }));
  const result = spawnSync('/bin/bash', [path.join(root, 'install-mcps.sh'), '--selection=godot', ...extraArgs], {
    encoding: 'utf8', env: { ...process.env, PATH: `${dir}:${process.env.PATH}`, TEST_COMMAND_LOG: log, CLAUDE_DESKTOP_CONFIG: desktop, GEMINI_CONFIG: gemini },
  });
  const readJson = file => fs.existsSync(file) ? JSON.parse(fs.readFileSync(file, 'utf8')) : null;
  return { ...result, log: fs.existsSync(log) ? fs.readFileSync(log, 'utf8') : '', desktopConfig: readJson(desktop), geminiConfig: readJson(gemini) };
}

test('failed npm installation stops before Codex configuration and success message', t => {
  const result = installer(t, 13);
  assert.notEqual(result.status, 0);
  assert.doesNotMatch(result.log, /codex mcp add/);
  assert.doesNotMatch(result.stdout, /Finished|Installation complete/);
});

test('existing Codex entries are preserved until replace-config is explicitly supplied', t => {
  const preserved = installer(t, 0, 0, [], true);
  assert.equal(preserved.status, 0);
  assert.doesNotMatch(preserved.log, /codex mcp add/);
  assert.match(preserved.stdout, /left unchanged/);
  const repaired = installer(t, 0, 0, ['--replace-config'], true);
  assert.equal(repaired.status, 0);
  assert.match(repaired.log, /codex mcp add godot -- \/.+/);
});

test('no-config installs packages without invoking Codex configuration', t => {
  const result = installer(t, 0, 7, ['--no-config']);
  assert.equal(result.status, 0);
  assert.doesNotMatch(result.log, /codex/);
});

test('EOF without an explicit selection does not install everything', () => {
  const result = spawnSync('/bin/bash', [path.join(root, 'install-mcps.sh')], { input: '', encoding: 'utf8' });
  assert.equal(result.status, 2);
  assert.match(result.stderr, /No selection received/);
});

test('npm packages use a user prefix and Codex receives an absolute executable', t => {
  const result = installer(t);
  assert.equal(result.status, 0, result.stderr);
  assert.match(result.log, /--prefix .*\.creative-mcps\/npm/);
  assert.match(result.log, /codex mcp add godot -- \/.+/);
});

test('failed Codex configuration cannot report success', t => {
  const result = installer(t, 0, 7);
  assert.notEqual(result.status, 0);
  assert.doesNotMatch(result.stdout, /Added godot|Finished|Installation complete/);
});

test('dry run previews macOS After Effects without writing or invoking installers', () => {
  const result = spawnSync('/bin/bash', [path.join(root, 'install-mcps.sh'), '--selection=after-effects', '--dry-run'], { encoding: 'utf8' });
  assert.equal(result.status, 0);
  if (process.platform === 'darwin') {
    assert.match(result.stdout, /Dry run:.*After Effects/);
    assert.doesNotMatch(result.stderr, /Windows only/);
  }
});

test('servers are also registered in Claude Code and Claude desktop', t => {
  const result = installer(t);
  assert.equal(result.status, 0, result.stderr);
  assert.match(result.log, /claude mcp add --scope user godot -- \/.+/);
  assert.match(result.desktopConfig.mcpServers.godot.command, /^\//);
  assert.match(result.desktopConfig.mcpServers.godot.args[0], /godot-mcp\/build\/index\.js$/);
});

test('existing Claude entries are preserved until replace-config is supplied', t => {
  const preserved = installer(t, 0, 0, [], true);
  assert.doesNotMatch(preserved.log, /claude mcp (add|remove)/);
  assert.equal(preserved.desktopConfig.mcpServers.godot.command, 'old');
  const repaired = installer(t, 0, 0, ['--replace-config'], true);
  assert.match(repaired.log, /claude mcp remove --scope user godot\nclaude mcp add --scope user godot/);
  assert.notEqual(repaired.desktopConfig.mcpServers.godot.command, 'old');
});

test('--apps limits which AI apps are configured', t => {
  const result = installer(t, 0, 0, ['--apps=codex']);
  assert.equal(result.status, 0, result.stderr);
  assert.match(result.log, /codex mcp add godot/);
  assert.doesNotMatch(result.log, /claude mcp/);
  assert.equal(result.desktopConfig, null);
  assert.equal(result.geminiConfig, null);
});

test('Gemini CLI gets the server in its settings file', t => {
  const result = installer(t, 0, 0, ['--apps=gemini']);
  assert.equal(result.status, 0, result.stderr);
  assert.match(result.geminiConfig.mcpServers.godot.args[0], /godot-mcp\/build\/index\.js$/);
});

test('several integrations can be picked at once, and unknown ones are refused', () => {
  const preview = spawnSync('/bin/bash', [path.join(root, 'install-mcps.sh'), '--selection=godot,unreal-engine', '--apps=gemini', '--dry-run'], { encoding: 'utf8' });
  assert.equal(preview.status, 0, preview.stderr);
  assert.match(preview.stdout, /Godot MCP[\s\S]*Unreal Engine MCP/);
  assert.match(preview.stdout, /would configure unreal-engine in Gemini CLI/);
  const bad = spawnSync('/bin/bash', [path.join(root, 'install-mcps.sh'), '--selection=godot', '--apps=notepad', '--dry-run'], { encoding: 'utf8' });
  assert.equal(bad.status, 2);
});

test('--detect-apps lists the AI apps found, for the launcher to pre-tick', t => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'creative detect '));
  t.after(() => fs.rmSync(dir, { recursive: true, force: true }));
  fs.writeFileSync(path.join(dir, 'gemini'), '#!/bin/bash\nexit 0\n', { mode: 0o755 });
  const result = spawnSync('/bin/bash', [path.join(root, 'install-mcps.sh'), '--detect-apps'], {
    encoding: 'utf8', env: { ...process.env, PATH: `${dir}:/usr/bin:/bin`, HOME: dir, CLAUDE_DESKTOP_CONFIG: path.join(dir, 'missing', 'config.json') },
  });
  assert.equal(result.status, 0, result.stderr);
  // Codex may still be found in its app bundle, which the installer also searches.
  const found = result.stdout.trim().split(',');
  assert.ok(found.includes('gemini'));
  assert.ok(!found.includes('claude-desktop'));
});

test('Mac checkbox window ticks found AI apps and the default creative apps', { skip: process.platform !== 'darwin' }, t => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'creative picker '));
  t.after(() => fs.rmSync(dir, { recursive: true, force: true }));
  const png = path.join(dir, 'picker.png');
  const result = spawnSync('osascript', ['-l', 'JavaScript', path.join(root, 'scripts', 'picker-mac.js'), 'claude-code,gemini'], {
    encoding: 'utf8', env: { ...process.env, CREATIVE_PICKER_SNAPSHOT: png },
  });
  assert.equal(result.status, 0, result.stderr);
  assert.equal(result.stdout.trim(), 'install after-effects,premiere-pro claude-code,gemini');
  assert.ok(fs.statSync(png).size > 1000);
});
