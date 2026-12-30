#!/usr/bin/env bash
set -euo pipefail
if (( EUID != 0 )); then
    command -v sudo >/dev/null || { echo 'sudo unavailable. Run as root.' >&2; exit 1; }
    exec sudo -- /bin/bash -- "${BASH_SOURCE[0]}" "$@"
fi
BASE=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
[[ $# == 0 ]] || exit 2
source "$BASE/admin-common.sh"
admin_init
source "$BASE/common.sh"
config=$BASE/config.conf
[[ -f $config && ! -L $config && $(stat -c '%u:%h' "$config") == 0:1 ]] || { echo 'Unsafe configuration.' >&2; exit 1; }
load_config "$config"
old_network=$NETWORK_INTERVAL; old_updates=$UPDATE_CHECK_INTERVAL; old_show=$SHOW_UPDATES; old_reboot=$SHOW_REBOOT_REQUIRED
work=$(mktemp "$BASE/.config-edit.XXXXXX"); trap 'rm -f -- "$work"' EXIT
cp -- "$config" "$work"
editor=${VISUAL:-${EDITOR:-}}
if [[ -z $editor ]]; then for e in nano vi; do if command -v "$e" >/dev/null; then editor=$e; break; fi; done; fi
[[ -n $editor ]] || { echo 'No editor available.' >&2; exit 1; }
# Editor is a command name/path, not shell code.
"$editor" "$work"
validate_config "$work" || exit 1
if cmp -s "$work" "$config"; then
    # Also handle config.conf edited directly before opening this editor.
    if grep -Fxq "OnUnitInactiveSec=${NETWORK_INTERVAL}s" "$TIMER" 2>/dev/null && { { (( SHOW_UPDATES )) && grep -Fxq "OnUnitInactiveSec=${UPDATE_CHECK_INTERVAL}s" "$UP_TIMER" 2>/dev/null && systemctl is-enabled --quiet linux-motd-updates.timer; } || { (( ! SHOW_UPDATES )) && ! systemctl is-enabled --quiet linux-motd-updates.timer; }; }; then
        echo 'No configuration changes.'; exit 0
    fi
    apply_configuration; echo 'Configuration applied.'; exit 0
fi
source "$BASE/common.sh"
load_config "$work"
chmod 0644 "$work"; mv -fT -- "$work" "$config"
if [[ $old_network != "$NETWORK_INTERVAL" || $old_updates != "$UPDATE_CHECK_INTERVAL" || $old_show != "$SHOW_UPDATES" || $old_reboot != "$SHOW_REBOOT_REQUIRED" ]]; then
    apply_configuration
else
    systemctl restart linux-motd-snapshot.service
fi
echo 'Configuration applied.'
