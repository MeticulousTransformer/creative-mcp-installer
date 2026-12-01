#!/usr/bin/env bash
cd "$(dirname "$0")" || exit 1
log_dir="$HOME/.creative-mcps/logs"
mkdir -p "$log_dir" || exit 1
log_file="$log_dir/install-$(date +%Y%m%d-%H%M%S).log"

# Double-clicked with no options: one window with checkboxes instead of Terminal questions.
if [ $# -eq 0 ]; then
  found="$(bash ./install-mcps.sh --detect-apps 2>/dev/null || true)"
  if ! answer="$(osascript -l JavaScript ./scripts/picker-mac.js "$found")"; then
    echo 'The checkbox window could not open. Run in Terminal instead, for example:'
    echo '  bash install-mcps.sh --selection=after-effects,premiere-pro --apps=claude-code,claude-desktop'
    exit 1
  fi
  read -r action mcps apps <<<"$answer"
  case "$action" in
    install) set -- "--selection=$mcps" "--apps=$apps" ;;
    preview) set -- "--selection=$mcps" "--apps=$apps" --dry-run ;;
    *) echo 'Cancelled. Nothing was installed.'; exit 0 ;;
  esac
fi

bash ./install-mcps.sh "$@" 2>&1 | tee "$log_file"
result=${PIPESTATUS[0]}
printf '\nInstallation log: %s\n' "$log_file"
if [ -t 0 ]; then read -r -p 'Press Enter to close this installer.' answer; fi
exit "$result"
