#!/usr/bin/env bash
cd "$(dirname "$0")" || exit 1
log_dir="$HOME/.creative-mcps/logs"
mkdir -p "$log_dir" || exit 1
log_file="$log_dir/install-$(date +%Y%m%d-%H%M%S).log"

# Show a Mac checklist window. Prints the ticked items as "a,b,c" or nothing if cancelled.
pick() {
  local prompt="$1" items="$2" defaults="$3" answer
  answer="$(osascript -e "choose from list {$items} with title \"Creative MCP Installer\" with prompt \"$prompt\" default items {$defaults} with multiple selections allowed")"
  [ "$answer" = false ] && return 0
  printf '%s' "$answer" | tr -d ' '
}

# Double-clicked with no options: ask with clickable windows instead of the Terminal prompt.
if [ $# -eq 0 ]; then
  mcps="$(pick 'Tick the creative apps to connect (Cmd-click for several):' \
    '"after-effects", "premiere-pro", "blender", "godot", "unreal-engine"' \
    '"after-effects", "premiere-pro"')"
  [ -n "$mcps" ] || { echo 'Cancelled. Nothing was installed.'; exit 0; }
  apps="$(pick 'Tick the AI apps that should get these MCPs (Cmd-click for several):' \
    '"codex", "claude-code", "claude-desktop", "gemini"' \
    '"codex", "claude-code", "claude-desktop", "gemini"')"
  [ -n "$apps" ] || { echo 'Cancelled. Nothing was installed.'; exit 0; }
  set -- "--selection=$mcps" "--apps=$apps"
fi

bash ./install-mcps.sh "$@" 2>&1 | tee "$log_file"
result=${PIPESTATUS[0]}
printf '\nInstallation log: %s\n' "$log_file"
if [ -t 0 ]; then read -r -p 'Press Enter to close this installer.' answer; fi
exit "$result"
