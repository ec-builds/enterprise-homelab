#!/usr/bin/env bash

# ============================================================
# Cisco IOS Configuration Backup
# ============================================================
#
# Backs up a Cisco IOS switch's running configuration over SSH from a
# Linux backup host, nightly through the cisco-config-backup.timer
# systemd unit. Saves a dated copy only when the configuration has
# changed, keeps the newest copies, and optionally reports success to
# an Uptime Kuma push monitor.
#
# STATUS: UNTESTED against the live switch. Checked with ShellCheck and
# run against simulated switch output only (2026-12).
#
# Requires: ssh, curl (only for the Uptime Kuma push), a netbackup
# service account whose ~/.ssh/config sets the switch's host alias,
# user, key and the legacy algorithms the switch needs.
#
# OUTPUT: the saved configurations contain the switch's real settings
# (addresses, users, password hashes). They're kept private in
# BACKUP_DIR (umask 077); never commit them to the public repository.
#
# NOTE: writes backups to BACKUP_DIR and deletes dated copies beyond
# KEEP; latest.cfg is never removed. Settings, overridable in
# /etc/default/cisco-config-backup:
#   SWITCH_ALIAS   Host alias in ~/.ssh/config            (default: switch)
#   SWITCH_NAME    Name used in file names                (default: switch-lab-01)
#   BACKUP_DIR     Where copies are kept                  (default: /opt/network-backups)
#   KEEP           Number of dated copies to keep         (default: 30)
#   KUMA_PUSH_URL  Uptime Kuma push URL, called on success (optional)
#
# Setup (run once on the backup host):
#   Copy the script and both units from the repo, for example:
#     curl -fsSLO https://raw.githubusercontent.com/ec-builds/enterprise-homelab/main/scripts/cisco/cisco-config-backup.sh
#     curl -fsSLO https://raw.githubusercontent.com/ec-builds/enterprise-homelab/main/scripts/cisco/cisco-config-backup.service
#     curl -fsSLO https://raw.githubusercontent.com/ec-builds/enterprise-homelab/main/scripts/cisco/cisco-config-backup.timer
#
#   Install them:
#     sudo install -m 755 cisco-config-backup.sh /usr/local/bin/
#     sudo install -m 644 cisco-config-backup.service cisco-config-backup.timer /etc/systemd/system/
#     sudo systemctl daemon-reload
#
# Usage:
#   sudo -u netbackup /usr/local/bin/cisco-config-backup.sh   # one manual run
#   sudo systemctl enable --now cisco-config-backup.timer     # nightly runs
#   systemctl list-timers cisco-config-backup.timer           # next scheduled run
# ============================================================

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
