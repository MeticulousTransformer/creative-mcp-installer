// Adds one MCP server to a JSON config file with an "mcpServers" section.
// Used for Claude desktop and Gemini CLI, which share this format.
// Usage: node add-to-json-config.mjs <config-file> <app-label> <name> <replace:0|1> --url <url>
//        node add-to-json-config.mjs <config-file> <app-label> <name> <replace:0|1> <command> [args...]
import fs from 'node:fs';
import path from 'node:path';

const [configFile, label, name, replace, ...server] = process.argv.slice(2);
if (!configFile || !label || !name || !server.length) {
  console.error('Usage: node add-to-json-config.mjs <config-file> <app-label> <name> <replace:0|1> <command> [args...]');
  process.exit(2);
}

const config = fs.existsSync(configFile) ? JSON.parse(fs.readFileSync(configFile, 'utf8')) : {};
config.mcpServers ??= {};

if (config.mcpServers[name] && replace !== '1') {
  console.log(`  ${name} is already in ${label}; its entry was left unchanged.`);
  process.exit(0);
}

const [command, ...args] = server;
config.mcpServers[name] = command === '--url' ? { httpUrl: args[0] } : { command, args };

fs.mkdirSync(path.dirname(configFile), { recursive: true });
fs.writeFileSync(configFile, JSON.stringify(config, null, 2) + '\n');
console.log(`  Added ${name} to ${label}.`);
