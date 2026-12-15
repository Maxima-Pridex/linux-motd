#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
# Exercise the exact installer control-flow blocks without touching /etc,
# /opt, systemd or the network.
work=$(mktemp -d); trap 'rm -rf -- "$work"' EXIT
parser=$(sed -n '/^local_mode=0; assume_yes=0$/,/^done$/p' install.sh)
handoff=$(sed -n '/^[[:space:]]*handoff=(--local)$/,/LINUX_MOTD_REPOSITORY=\$REPOSITORY bash "\$source_dir\/install.sh"/p' install.sh)
directory=$(sed -n '/^    if (( assume_yes )); then requested=\$DEFAULT$/,/^    fi$/p' install.sh)
confirm=$(sed -n '/^    if (( assume_yes )); then$/,/^    fi$/p' install.sh)
# The exact anchored confirmation block is unique.
menu=$(sed -n '/^if (( assume_yes )); then bitrix_disable_offer/,/^else bitrix_disable_offer; fi$/p' install.sh)
[[ -n $parser && -n $handoff && -n $directory && -n $confirm && -n $menu ]]
run_parse() { bash -eu -c "$parser"$'\nprintf "%s %s" "$local_mode" "$assume_yes"' _ "$@"; }
[[ $(run_parse) == '0 0' ]]
[[ $(run_parse --local) == '1 0' ]]
[[ $(run_parse -y) == '0 1' && $(run_parse --yes) == '0 1' ]]
[[ $(run_parse --local -y) == '1 1' && $(run_parse --yes --local) == '1 1' ]]
for bad in --unknown -n --uninstall ''; do
    rc=0; run_parse "$bad" >"$work/out" 2>&1 || rc=$?
    [[ $rc == 2 ]]; grep -Fq 'Usage: install.sh [-y|--yes]' "$work/out"
done
cat > "$work/install.sh" <<'CHILD'
printf '%s\n' "$LINUX_MOTD_REPOSITORY" "$@"
CHILD
export source_dir=$work REPOSITORY=Example/motd
[[ $(bash -eu -c "$parser"$'\n'"$handoff" _) == $'Example/motd\n--local' ]]
for flag in -y --yes; do
    [[ $(bash -eu -c "$parser"$'\n'"$handoff" _ "$flag" </dev/null) == $'Example/motd\n--local\n-y' ]]
done
export DEFAULT=/opt/linux-motd
for flag in -y --yes; do
    [[ $(bash -eu -c "$parser"$'\n'"$directory"$'\nprintf "%s" "$requested"' _ "$flag" </dev/null) == "$DEFAULT" ]]
done
[[ $(printf '\n' | bash -eu -c "$parser"$'\n'"$directory"$'\nprintf "%s" "$requested"') == "$DEFAULT" ]]
[[ $(printf '/opt/custom\n' | bash -eu -c "$parser"$'\n'"$directory"$'\nprintf "%s" "$requested"') == /opt/custom ]]
for flag in -y --yes; do
    [[ $(bash -eu -c "$parser"$'\n'"$confirm"$'\nprintf accepted' _ "$flag" </dev/null) == $'Applying the planned update (-y/--yes).\naccepted' ]]
done
[[ $(printf 'n\n' | bash -eu -c "$parser"$'\n'"$confirm"$'\nprintf accepted') == 'Cancelled.' ]]
if bash -eu -c "$parser"$'\n'"$confirm" </dev/null; then exit 1; fi
# A noninteractive run must never feed consent to the optional menu change.
mock='bitrix_disable_offer() { local a; read -r a || a=no; printf "%s" "$a"; }'
[[ $(printf 'y\n' | bash -eu -c "$parser"$'\n'"$mock"$'\n'"$menu" _ -y) == no ]]
[[ $(printf 'y\n' | bash -eu -c "$parser"$'\n'"$mock"$'\n'"$menu") == y ]]
printf 'PASS: installer -y/--yes, private handoff, invalid arguments, default directory, update approval and optional menu refusal.\n'
