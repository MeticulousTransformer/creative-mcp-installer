#!/usr/bin/env bash
cd "$(dirname "$0")" || exit 1

# No options and a desktop with zenity: tick boxes in a window instead of typing.
if [ $# -eq 0 ] && [ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ] && command -v zenity >/dev/null 2>&1; then
  found=",$(bash ./install-mcps.sh --detect-apps 2>/dev/null || true),"
  tick() { case "$found" in *",$1,"*) echo TRUE ;; *) echo FALSE ;; esac; }
  mcps="$(zenity --list --checklist --title='Creative MCP Installer' --width=420 --height=330 \
    --text='Tick the creative apps to set up:' --column=Pick --column=App --separator=, \
    TRUE godot TRUE blender FALSE unreal-engine)" || { echo 'Cancelled. Nothing was installed.'; exit 0; }
  apps="$(zenity --list --checklist --title='Creative MCP Installer' --width=420 --height=330 \
    --text='Tick the AI apps to connect them to:' --column=Pick --column=App --separator=, \
    "$(tick codex)" codex "$(tick claude-code)" claude-code "$(tick gemini)" gemini)" || { echo 'Cancelled. Nothing was installed.'; exit 0; }
  if [ -z "$mcps" ] || [ -z "$apps" ]; then echo 'Nothing was ticked, so nothing was installed.'; exit 0; fi
  set -- "--selection=$mcps" "--apps=$apps"
fi
exec bash ./install-mcps.sh "$@"
