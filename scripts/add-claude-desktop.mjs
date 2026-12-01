// Adds one local (stdio) MCP server to Claude desktop's config file.
// Usage: node add-claude-desktop.mjs <config-file> <name> <replace:0|1> <command> [args...]
import fs from 'node:fs';
import path from 'node:path';

const [configFile, name, replace, command, ...args] = process.argv.slice(2);
if (!configFile || !name || !command) {
  console.error('Usage: node add-claude-desktop.mjs <config-file> <name> <replace:0|1> <command> [args...]');
  process.exit(2);
}

const config = fs.existsSync(configFile) ? JSON.parse(fs.readFileSync(configFile, 'utf8')) : {};
config.mcpServers ??= {};

if (config.mcpServers[name] && replace !== '1') {
  console.log(`  ${name} is already in Claude desktop; its entry was left unchanged.`);
  process.exit(0);
}

config.mcpServers[name] = { command, args };
fs.mkdirSync(path.dirname(configFile), { recursive: true });
fs.writeFileSync(configFile, JSON.stringify(config, null, 2) + '\n');
console.log(`  Added ${name} to Claude desktop.`);
