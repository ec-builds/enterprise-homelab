#!/usr/bin/env bash
# Back up a Cisco IOS switch's running configuration over SSH.
#
# STATUS: UNTESTED against the live switch. Checked with ShellCheck and run
# against simulated switch output only. Remove this note after the first
# successful live run.
#
# Saves a dated copy only when the configuration has changed, keeps the newest
# copies, and optionally reports success to an Uptime Kuma push monitor.
#
# Runs as the netbackup service account. The SSH host alias, user, key and the
# legacy algorithms the switch needs are set in that account's ~/.ssh/config.
#
# Settings (override in /etc/default/switch-config-backup):
#   SWITCH_ALIAS   Host alias in ~/.ssh/config            (default: switch)
#   SWITCH_NAME    Name used in file names                (default: switch-lab-01)
#   BACKUP_DIR     Where copies are kept                  (default: /opt/network-backups)
#   KEEP           Number of dated copies to keep         (default: 30)
#   KUMA_PUSH_URL  Uptime Kuma push URL, called on success (optional)

set -euo pipefail

SWITCH_ALIAS="${SWITCH_ALIAS:-switch}"
SWITCH_NAME="${SWITCH_NAME:-switch-lab-01}"
BACKUP_DIR="${BACKUP_DIR:-/opt/network-backups}"
KEEP="${KEEP:-30}"
KUMA_PUSH_URL="${KUMA_PUSH_URL:-}"

dest="${BACKUP_DIR}/${SWITCH_NAME}"
stamp="$(date +%Y-%m-%d_%H%M%S)"
tmp="$(mktemp)"
trap 'rm -f "$tmp"' EXIT

umask 077
mkdir -p "$dest"

# Fetch the configuration. IOS runs a single command passed over SSH and doesn't page the output.
if ! ssh "$SWITCH_ALIAS" "show running-config" | tr -d '\r' > "$tmp"; then
  echo "${SWITCH_NAME}: SSH to ${SWITCH_ALIAS} failed" >&2
  exit 1
fi

# Refuse to save a truncated or empty result.
if ! grep -q '^hostname ' "$tmp" || ! grep -q '^end$' "$tmp"; then
  echo "${SWITCH_NAME}: output looks incomplete, not saved" >&2
  exit 1
fi

# Remove header lines that change without a configuration change, so identical configs compare equal.
sed -i \
  -e '/^Building configuration/d' \
  -e '/^Current configuration :/d' \
  -e '/^! NVRAM config last updated/d' \
  "$tmp"

latest="${dest}/latest.cfg"
if [[ -f "$latest" ]] && cmp -s "$tmp" "$latest"; then
  echo "${SWITCH_NAME}: no change since the last backup"
else
  cp "$tmp" "${dest}/${SWITCH_NAME}_${stamp}.cfg"
  cp "$tmp" "$latest"
  echo "${SWITCH_NAME}: saved ${SWITCH_NAME}_${stamp}.cfg"
fi

# Keep the newest dated copies; latest.cfg is never removed.
find "$dest" -maxdepth 1 -name "${SWITCH_NAME}_*.cfg" -printf '%T@ %p\n' \
  | sort -rn \
  | tail -n +"$((KEEP + 1))" \
  | cut -d' ' -f2- \
  | xargs -r rm -f --

# Tell Uptime Kuma the run succeeded. A missed push raises an alert there.
if [[ -n "$KUMA_PUSH_URL" ]]; then
  curl -fsS -m 10 "${KUMA_PUSH_URL}?status=up&msg=OK" > /dev/null || echo "${SWITCH_NAME}: Uptime Kuma push failed" >&2
fi
