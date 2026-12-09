#!/usr/bin/env bash

# ============================================================
# Debian Full Health Check
# ============================================================
#
# A full health check of a Debian host or VM: looks for anything
# failing, degrading or needing attention, with thresholds that warn
# early. Covers system state (pending reboot, failed units, journal
# errors, out-of-memory kills), resources (load, memory, swap), storage
# (every local filesystem, read-only mounts, SMART health and wear,
# LVM-thin pools), network (gateway, each DNS server, internal names,
# HTTPS), time sync, pending security updates, failed SSH logins,
# expected services and Docker containers. Prints one line per check,
# then a "needs attention" list with the command to look closer.
# For a fast post-build check, use debian-quick-health-check.sh.
#
# STATUS: tested on a Debian 13 VM and a Proxmox VE host (2026-12). The
# SATA attribute checks and the standby handling are checked with sample
# data only; confirm them on the next run on a host with SATA drives.
#
# Requires: root (sudo). Optional, used when present: smartmontools
# (SMART checks), bind9-dnsutils (per-server DNS checks), curl or wget
# (HTTPS check), lvm2 (thin pools), docker. Checks whose tools are
# missing are reported as SKIP.
#
# OUTPUT: contains the hostname, mount points and service and container
# names; no IP addresses. Keep it on the host or in a private folder;
# never commit it to the public repository.
#
# NOTE: read-only. It doesn't refresh package lists (it reads the ones
# already on the machine), and it changes nothing. SMART checks skip hard
# drives in standby rather than waking them. It pings the default
# gateway, queries each configured DNS server and makes one HTTPS
# request. Thresholds and optional checks are set below and can be
# overridden in /etc/default/debian-full-health-check, for example:
#     INTERNAL_NAME="dc-lab-01.lab.example.com"
#     EXPECTED_SERVICES="docker nut-server"
#     DISK_WARN=85
#
# Setup (run once on the Debian host):
#   Copy the script to the host, for example from the public repo:
#     curl -fsSLO https://raw.githubusercontent.com/ec-builds/enterprise-homelab/main/scripts/debian/debian-full-health-check.sh
#   or from your workstation:
#     scp debian-full-health-check.sh <user>@<host>:~/scripts/
#
#   Make it executable:
#     chmod +x debian-full-health-check.sh
#
# Usage:
#   sudo ./debian-full-health-check.sh            # every check, then problems
#   sudo ./debian-full-health-check.sh --quiet    # problems and result only
#   sudo ./debian-full-health-check.sh --no-color # plain text in a terminal
#   ./debian-full-health-check.sh --help          # options and exit codes
#
#   Exit codes: 0 all OK, 1 warnings, 2 failures, 3 usage error or not root.
#   Scheduled runs (cron, a systemd timer) can alert on a non-zero exit.
#   Colour is used only in a terminal, and is off when NO_COLOR is set.
# ============================================================

set -u

# ------------------------------------------------------------
# Settings (override in /etc/default/debian-full-health-check)
# ------------------------------------------------------------

DISK_WARN=80           # % used, any local filesystem
DISK_FAIL=90
INODE_WARN=80          # % inodes used
INODE_FAIL=90
THIN_WARN=80           # % used, LVM-thin pool data or metadata
THIN_FAIL=90
LOAD_WARN=1.0          # 15-minute load per CPU core
LOAD_FAIL=2.0
MEM_WARN=15            # % memory available, warn below
MEM_FAIL=5
SWAP_WARN=50           # % swap in use
UPTIME_WARN_DAYS=90    # warn when up this long with a reboot pending
JOURNAL_ERR_WARN=50    # journal errors in the last 24 hours
SSH_FAIL_WARN=20       # failed SSH logins in the last 24 hours
TIME_OFFSET_WARN=1.0   # seconds of clock offset
APT_LISTS_MAX_DAYS=7   # package lists older than this are stale
SECTORS_WARN=1         # reallocated or pending sectors on a SATA disk
NVME_WEAR_WARN=80      # NVMe "Percentage Used"
HTTPS_URL="https://deb.debian.org"
INTERNAL_NAME=""       # a name only internal DNS can answer, such as a DC
EXPECTED_SERVICES=""   # space-separated systemd units that must be active

CONFIG_FILE="/etc/default/debian-full-health-check"
# shellcheck source=/dev/null
[[ -r $CONFIG_FILE ]] && . "$CONFIG_FILE"

# ------------------------------------------------------------
# Options
# ------------------------------------------------------------

QUIET=0
COLOR=1

usage() {
  cat <<EOF
Usage: sudo $0 [--quiet] [--no-color]

  --quiet      Print only the result and the problems.
  --no-color   Plain text, even in a terminal.
  --help       Show this help.

Exit codes: 0 all OK, 1 warnings, 2 failures, 3 usage error or not root.
Settings: $CONFIG_FILE
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    -q|--quiet) QUIET=1 ;;
    --no-color) COLOR=0 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage >&2; exit 3 ;;
  esac
  shift
done

if [[ $EUID -ne 0 ]]; then
  echo "Run as root (sudo): the journal, SMART and service checks need it." >&2
  exit 3
fi

# ------------------------------------------------------------
# Helpers
# ------------------------------------------------------------

OK_COUNT=0
WARN_COUNT=0
FAIL_COUNT=0
PROBLEMS=()
SKIPPED=()
SEP=$'\t'   # separates status, problem and hint (hints may contain "|")

has() { command -v "$1" >/dev/null 2>&1; }

# Floating-point comparison: fgt A B is true when A > B.
fgt() { awk -v a="$1" -v b="$2" 'BEGIN { exit !(a > b) }'; }

# Colour only when writing to a terminal, and never when NO_COLOR is set.
if (( COLOR )) && [[ -t 1 && -z ${NO_COLOR:-} ]]; then
  C_OK=$'\e[32m'; C_WARN=$'\e[33m'; C_FAIL=$'\e[31m'; C_DIM=$'\e[2m'; C_BOLD=$'\e[1m'; C_OFF=$'\e[0m'
else
  C_OK=""; C_WARN=""; C_FAIL=""; C_DIM=""; C_BOLD=""; C_OFF=""
fi

color_for() {
  case $1 in
    OK) printf '%s' "$C_OK" ;; WARN) printf '%s' "$C_WARN" ;; FAIL) printf '%s' "$C_FAIL" ;;
    *) printf '%s' "$C_DIM" ;;
  esac
}

# Section headings print with the section's first shown line, so a section
# whose checks were all skipped doesn't leave an empty heading behind.
PENDING_SECTION=""
section() { PENDING_SECTION=$1; }

# result STATUS NAME VALUE [HINT]
# STATUS is OK, WARN, FAIL, SKIP or INFO. WARN and FAIL are collected,
# with the hint, for the "needs attention" list at the end; SKIP lines
# are gathered into one "Skipped" line instead of printed in place.
result() {
  local status=$1 name=$2 value=$3 hint=${4:-} c
  if [[ $status == SKIP ]]; then
    SKIPPED+=("$name ($value)")
    return
  fi
  if (( ! QUIET )); then
    if [[ -n $PENDING_SECTION ]]; then
      printf '\n%s%s%s\n' "$C_BOLD" "$PENDING_SECTION" "$C_OFF"
      PENDING_SECTION=""
    fi
    c=$(color_for "$status")
    if [[ $status == INFO ]]; then
      printf '  %s%-4s  %-26s %s%s\n' "$c" "$status" "$name" "$value" "$C_OFF"
    else
      printf '  %s%-4s%s  %-26s %s\n' "$c" "$status" "$C_OFF" "$name" "$value"
    fi
  fi
  case $status in
    OK) (( OK_COUNT++ )) ;;
    WARN) (( WARN_COUNT++ )); PROBLEMS+=("WARN${SEP}$name: $value${SEP}$hint") ;;
    FAIL) (( FAIL_COUNT++ )); PROBLEMS+=("FAIL${SEP}$name: $value${SEP}$hint") ;;
  esac
}

# Status for a percentage that's bad when high: level VALUE WARN FAIL
level_high() {
  if (( $1 >= $3 )); then echo FAIL; elif (( $1 >= $2 )); then echo WARN; else echo OK; fi
}

VIRT=$(systemd-detect-virt 2>/dev/null) || true
VIRT=${VIRT:-none}

(( QUIET )) || printf '%sDebian Full Health Check%s · %s · %s\n' "$C_BOLD" "$C_OFF" "$(hostname)" "$(date '+%F %H:%M')"

# ------------------------------------------------------------
# System
# ------------------------------------------------------------

section "System"

UPTIME_DAYS=$(awk '{ print int($1 / 86400) }' /proc/uptime)

if [[ -f /var/run/reboot-required ]]; then
  pkgs=$(wc -l < /var/run/reboot-required.pkgs 2>/dev/null || echo "?")
  result WARN "Reboot pending" "yes (${pkgs} package(s))" "cat /var/run/reboot-required.pkgs, then plan a reboot"
  if (( UPTIME_DAYS >= UPTIME_WARN_DAYS )); then
    result WARN "Uptime" "${UPTIME_DAYS} days with a reboot pending" "schedule a maintenance reboot"
  else
    result INFO "Uptime" "${UPTIME_DAYS} days"
  fi
else
  result OK "Reboot pending" "no"
  result INFO "Uptime" "${UPTIME_DAYS} days"
fi

if has systemctl; then
  failed=$(systemctl --failed --no-legend --plain 2>/dev/null | awk '{ print $1 }' | xargs)
  if [[ -n $failed ]]; then
    result FAIL "Failed units" "$failed" "systemctl status <unit>; journalctl -u <unit> -b"
  else
    result OK "Failed units" "none"
  fi
else
  result SKIP "Failed units" "systemctl not available"
fi

if has journalctl; then
  errs=$(journalctl -p err --since "24 hours ago" -q --no-pager 2>/dev/null | wc -l)
  if (( errs >= JOURNAL_ERR_WARN )); then
    result WARN "Journal errors (24h)" "$errs" "journalctl -p err --since '24 hours ago'"
  else
    result OK "Journal errors (24h)" "$errs"
  fi

  ooms=$(journalctl -k --since "24 hours ago" -q --no-pager 2>/dev/null | grep -ciE "out of memory|oom-kill")
  if (( ooms > 0 )); then
    result FAIL "Out-of-memory kills (24h)" "$ooms" "journalctl -k --since '24 hours ago' | grep -i oom"
  else
    result OK "Out-of-memory kills (24h)" "none"
  fi
else
  result SKIP "Journal checks" "journalctl not available"
fi

# ------------------------------------------------------------
# Resources
# ------------------------------------------------------------

section "Resources"

CORES=$(nproc)
LOAD15=$(awk '{ print $3 }' /proc/loadavg)
LOAD_PER_CORE=$(awk -v l="$LOAD15" -v c="$CORES" 'BEGIN { printf "%.2f", l / c }')
if fgt "$LOAD_PER_CORE" "$LOAD_FAIL"; then st=FAIL
elif fgt "$LOAD_PER_CORE" "$LOAD_WARN"; then st=WARN
else st=OK; fi
result "$st" "Load (15m per core)" "$LOAD_PER_CORE ($LOAD15 on $CORES cores)" "top, or docker stats on a Docker host"

MEM_AVAIL_PCT=$(awk '/^MemTotal:/ { t=$2 } /^MemAvailable:/ { a=$2 } END { printf "%d", a * 100 / t }' /proc/meminfo)
if (( MEM_AVAIL_PCT < MEM_FAIL )); then st=FAIL
elif (( MEM_AVAIL_PCT < MEM_WARN )); then st=WARN
else st=OK; fi
result "$st" "Memory available" "${MEM_AVAIL_PCT}%" "free -h; ps aux --sort=-%mem | head"

read -r SWAP_TOTAL SWAP_FREE < <(awk '/^SwapTotal:/ { t=$2 } /^SwapFree:/ { f=$2 } END { print t, f }' /proc/meminfo)
if (( SWAP_TOTAL == 0 )); then
  result INFO "Swap in use" "no swap configured"
else
  swap_pct=$(( (SWAP_TOTAL - SWAP_FREE) * 100 / SWAP_TOTAL ))
  result "$(level_high "$swap_pct" "$SWAP_WARN" 101)" "Swap in use" "${swap_pct}%" "free -h; check for memory pressure"
fi

# ------------------------------------------------------------
# Storage
# ------------------------------------------------------------

section "Storage"

# Every local, real filesystem: one line each, the worse of space and inodes.
while read -r target pcent ipcent; do
  space=${pcent%\%}
  st=$(level_high "$space" "$DISK_WARN" "$DISK_FAIL")
  value="${space}% used"
  if [[ $ipcent != "-" ]]; then
    inodes=${ipcent%\%}
    ist=$(level_high "$inodes" "$INODE_WARN" "$INODE_FAIL")
    value="$value, inodes ${inodes}%"
    [[ $ist == FAIL || ( $ist == WARN && $st == OK ) ]] && st=$ist
  fi
  result "$st" "$target" "$value" "du -xh $target 2>/dev/null | sort -h | tail"
done < <(df -l --output=target,pcent,ipcent \
           -x tmpfs -x devtmpfs -x overlay -x squashfs -x efivarfs -x fuse 2>/dev/null | tail -n +2)

if has findmnt; then
  ro=$(findmnt -rn -o TARGET,OPTIONS -t ext4,ext3,xfs,btrfs 2>/dev/null \
         | awk '$2 ~ /(^|,)ro(,|$)/ { print $1 }' | xargs)
  if [[ -n $ro ]]; then
    result FAIL "Read-only filesystems" "$ro" "dmesg | tail -50; a filesystem goes read-only after disk errors"
  else
    result OK "Read-only filesystems" "none"
  fi
fi

if [[ $VIRT != "none" ]]; then
  result SKIP "SMART" "VM"
elif ! has smartctl; then
  result SKIP "SMART" "smartmontools not installed"
else
  disks=0
  while read -r dev dtype; do
    (( disks++ ))
    # -n standby: don't wake a sleeping hard drive just to read SMART data.
    out=$(smartctl -n standby -H -A -d "$dtype" "$dev" 2>/dev/null)
    if grep -qiE "in (STANDBY|SLEEP) mode" <<<"$out"; then
      result SKIP "SMART $dev" "in standby, not woken"
      continue
    fi
    if grep -qE "PASSED|: OK" <<<"$out"; then
      st=OK; value="health passed"
    else
      st=FAIL; value="health check failed or unreadable"
    fi
    # SATA attributes (columns: ID NAME FLAG VALUE WORST THRESH TYPE UPDATED WHEN_FAILED RAW)
    attr_raw() { awk -v n="$1" '$2 == n { print $10; exit }' <<<"$out"; }
    realloc=$(attr_raw Reallocated_Sector_Ct)
    pending=$(attr_raw Current_Pending_Sector)
    uncorr=$(attr_raw Uncorrectable_Error_Cnt); [[ -z $uncorr ]] && uncorr=$(attr_raw Reported_Uncorrect)
    crc=$(attr_raw CRC_Error_Count); [[ -z $crc ]] && crc=$(attr_raw UDMA_CRC_Error_Count)
    if [[ -n $realloc || -n $pending ]]; then
      value="$value, reallocated ${realloc:-0}"
      [[ -n $pending ]] && value="$value, pending $pending"
      if [[ $st == OK ]] && (( ${realloc:-0} >= SECTORS_WARN || ${pending:-0} >= SECTORS_WARN )); then st=WARN; fi
    fi
    if [[ -n $uncorr ]] && (( uncorr > 0 )); then
      value="$value, uncorrectable errors $uncorr"; [[ $st == OK ]] && st=WARN
    fi
    if [[ -n $crc ]] && (( crc > 0 )); then
      value="$value, CRC errors $crc (often the SATA cable)"; [[ $st == OK ]] && st=WARN
    fi
    # SATA SSD wear: 100 minus the normalized value of the wear attribute
    wear=$(awk '$2 == "Wear_Leveling_Count" || $2 == "Media_Wearout_Indicator" { print 100 - $4; exit }' <<<"$out")
    # NVMe wear
    [[ -z $wear ]] && wear=$(awk -F: '/Percentage Used/ { gsub(/[ %]/, "", $2); print $2 }' <<<"$out")
    crit=$(awk -F: '/Critical Warning/ { gsub(/ /, "", $2); print $2 }' <<<"$out")
    if [[ -n $wear ]]; then
      value="$value, wear ${wear}%"
      if [[ $st == OK ]] && (( wear >= NVME_WEAR_WARN )); then st=WARN; fi
    fi
    if [[ -n $crit && $crit != "0x00" ]]; then st=FAIL; value="$value, critical warning $crit"; fi
    result "$st" "SMART $dev" "$value" "smartctl -a $dev"
  # --scan-open opens each drive and reports the type that works (plain
  # --scan can list SATA drives as "scsi", which hides their attributes).
  done < <(smartctl --scan-open 2>/dev/null | awk '$1 ~ /^\/dev\// && $2 == "-d" { print $1, $3 }')
  (( disks == 0 )) && result WARN "SMART" "no disks found by smartctl --scan-open" "smartctl --scan-open; check the controller"
fi

if has lvs; then
  pools=$(lvs --noheadings --separator '|' -o vg_name,lv_name,data_percent,metadata_percent \
            --select 'segtype=thin-pool' 2>/dev/null)
  if [[ -z $pools ]]; then
    result SKIP "LVM-thin pools" "none on this host"
  else
    while IFS='|' read -r vg lv data meta; do
      vg=$(xargs <<<"$vg"); lv=$(xargs <<<"$lv")
      d=${data%.*}; m=${meta%.*}; d=${d// /}; m=${m// /}
      worst=$(( d > m ? d : m ))
      result "$(level_high "$worst" "$THIN_WARN" "$THIN_FAIL")" "Thin pool $vg/$lv" \
        "data ${data// /}%, metadata ${meta// /}%" "lvs -a $vg; remove old snapshots or extend the pool"
    done <<<"$pools"
  fi
else
  result SKIP "LVM-thin pools" "lvm2 not installed"
fi

# ------------------------------------------------------------
# Network
# ------------------------------------------------------------

section "Network"

GW=$(ip route show default 2>/dev/null | awk '{ print $3; exit }')
IFACE=$(ip route show default 2>/dev/null | awk '{ print $5; exit }')
if [[ -z $GW ]]; then
  result FAIL "Default gateway" "no default route" "ip route; check the network configuration"
elif ping -c 2 -W 2 "$GW" >/dev/null 2>&1; then
  result OK "Default gateway" "answering"
else
  result FAIL "Default gateway" "not answering" "ip route; ping the gateway; check cabling or the router"
fi

mapfile -t NAMESERVERS < <(awk '/^[[:space:]]*nameserver/ { print $2 }' /etc/resolv.conf 2>/dev/null)
if (( ${#NAMESERVERS[@]} == 0 )); then
  result FAIL "DNS servers" "none in /etc/resolv.conf" "cat /etc/resolv.conf"
elif ! has dig; then
  result SKIP "DNS servers" "dig not installed"
else
  ok=0
  for ns in "${NAMESERVERS[@]}"; do
    [[ -n $(dig +short +time=2 +tries=1 @"$ns" debian.org A 2>/dev/null) ]] && (( ok++ ))
  done
  total=${#NAMESERVERS[@]}
  if (( ok == 0 )); then st=FAIL; elif (( ok < total )); then st=WARN; else st=OK; fi
  result "$st" "DNS servers" "${ok}/${total} answering" "dig @<server> debian.org for each server in /etc/resolv.conf"
fi

if [[ -z $INTERNAL_NAME ]]; then
  result SKIP "Internal name" "not set"
elif getent hosts "$INTERNAL_NAME" >/dev/null 2>&1; then
  result OK "Internal name" "resolves"
else
  result FAIL "Internal name" "$INTERNAL_NAME does not resolve" "getent hosts $INTERNAL_NAME; check internal DNS"
fi

if has curl; then
  curl -fsS -o /dev/null -m 10 -I "$HTTPS_URL" 2>/dev/null && st=OK || st=WARN
elif has wget; then
  wget -q --spider -T 10 "$HTTPS_URL" 2>/dev/null && st=OK || st=WARN
else
  st=SKIP
fi
HTTPS_HOST=${HTTPS_URL#*://}; HTTPS_HOST=${HTTPS_HOST%%/*}
case $st in
  OK) result OK "HTTPS" "$HTTPS_HOST reachable" ;;
  WARN) result WARN "HTTPS" "$HTTPS_HOST unreachable" "curl -I $HTTPS_URL; check the proxy, firewall or DNS" ;;
  SKIP) result SKIP "HTTPS" "curl and wget not installed" ;;
esac

if [[ -n $IFACE && -d /sys/class/net/$IFACE/statistics ]]; then
  rxe=$(< "/sys/class/net/$IFACE/statistics/rx_errors")
  txe=$(< "/sys/class/net/$IFACE/statistics/tx_errors")
  if (( rxe + txe > 0 )); then
    result WARN "Interface errors" "$IFACE rx $rxe, tx $txe since boot" "ip -s link show $IFACE; check the cable and switch port"
  else
    result OK "Interface errors" "$IFACE, none since boot"
  fi
fi

# ------------------------------------------------------------
# Time
# ------------------------------------------------------------

section "Time"

if [[ $(timedatectl show -p NTPSynchronized --value 2>/dev/null) == "yes" ]]; then
  offset=""
  if has chronyc; then
    offset=$(chronyc tracking 2>/dev/null | awk '/^System time/ { print $4 }')
  else
    # systemd-timesyncd: "Offset: +1.234ms", converted to seconds
    offset=$(timedatectl timesync-status 2>/dev/null | awk '/Offset:/ {
      v=$2; sub(/^\+/, "", v)
      if (v ~ /us$/) { sub(/us$/, "", v); v=v/1000000 }
      else if (v ~ /ms$/) { sub(/ms$/, "", v); v=v/1000 }
      else { sub(/s$/, "", v) }
      if (v < 0) v=-v; printf "%.6f", v }')
  fi
  [[ -n $offset ]] && offset=$(awk -v o="$offset" 'BEGIN { printf "%.4f", (o < 0 ? -o : o) }')
  if [[ -n $offset ]] && fgt "$offset" "$TIME_OFFSET_WARN"; then
    result WARN "Clock" "synchronized, offset ${offset}s" "timedatectl timesync-status, or chronyc tracking"
  else
    result OK "Clock" "synchronized${offset:+, offset ${offset}s}"
  fi
else
  result FAIL "Clock" "not synchronized" "timedatectl status; check NTP"
fi

# ------------------------------------------------------------
# Updates (from the package lists already on the machine)
# ------------------------------------------------------------

section "Updates"

newest=$(find /var/lib/apt/lists -maxdepth 1 -type f -name '*_Packages' -printf '%T@\n' 2>/dev/null | sort -n | tail -1)
if [[ -n $newest ]]; then
  age=$(( ( $(date +%s) - ${newest%.*} ) / 86400 ))
  if (( age > APT_LISTS_MAX_DAYS )); then
    result WARN "Package lists" "${age} days old" "sudo apt update"
  else
    result OK "Package lists" "${age} days old"
  fi
else
  result WARN "Package lists" "none found" "sudo apt update"
fi

upgradable=$(apt list --upgradable 2>/dev/null | grep -c '/' || true)
security=$(apt list --upgradable 2>/dev/null | grep -c -- '-security' || true)
if has pveversion; then
  UPGRADE_HINT="apt list --upgradable; on Proxmox use sudo apt full-upgrade, following the node upgrade procedure"
else
  UPGRADE_HINT="apt list --upgradable; sudo apt upgrade"
fi
if (( security > 0 )); then
  result WARN "Security updates" "${security} pending (${upgradable} in total)" "$UPGRADE_HINT"
else
  result OK "Security updates" "none pending (${upgradable} in total)"
fi

# ------------------------------------------------------------
# Security signals
# ------------------------------------------------------------

section "Security"

if has journalctl; then
  sshfails=$(journalctl -u ssh -u sshd --since "24 hours ago" -q --no-pager 2>/dev/null \
               | grep -cE "Failed password|Invalid user|authentication failure" || true)
  if (( sshfails >= SSH_FAIL_WARN )); then
    result WARN "Failed SSH logins (24h)" "$sshfails" "journalctl -u ssh --since '24 hours ago' | grep -E 'Failed|Invalid'"
  else
    result OK "Failed SSH logins (24h)" "$sshfails"
  fi
fi

# ------------------------------------------------------------
# Services
# ------------------------------------------------------------

section "Services"

if [[ -z $EXPECTED_SERVICES ]]; then
  result SKIP "Expected services" "not set"
else
  for unit in $EXPECTED_SERVICES; do
    state=$(systemctl is-active "$unit" 2>/dev/null)
    if [[ $state == "active" ]]; then
      result OK "Service $unit" "active"
    else
      result FAIL "Service $unit" "${state:-unknown}" "systemctl status $unit; journalctl -u $unit -b"
    fi
  done
fi

if has docker && docker info >/dev/null 2>&1; then
  running=$(docker ps -q 2>/dev/null | wc -l)
  bad=$(docker ps -a --format '{{.Names}} {{.Status}}' 2>/dev/null \
          | awk '/unhealthy|Restarting/ { print $1 }' | xargs)
  if [[ -n $bad ]]; then
    result WARN "Docker containers" "unhealthy or restarting: $bad" "docker ps -a; docker logs <container>"
  else
    result OK "Docker containers" "${running} running, none unhealthy"
  fi
fi

# ------------------------------------------------------------
# Result
# ------------------------------------------------------------

if (( FAIL_COUNT > 0 )); then OVERALL="FAIL"; EXIT=2
elif (( WARN_COUNT > 0 )); then OVERALL="WARN"; EXIT=1
else OVERALL="OK"; EXIT=0; fi

if (( ! QUIET && ${#SKIPPED[@]} > 0 )); then
  # Wrap between items, never inside one.
  printf '\n%s' "$C_DIM"
  printf '%s\n' "${SKIPPED[@]}" | awk -v width=64 '
    { item = $0 (NR < total ? "," : "") }
    NR == 1 { line = "Skipped: " item; next }
    length(line) + 1 + length(item) > width { print line; line = "         " item; next }
    { line = line " " item }
    END { print line }' total="${#SKIPPED[@]}"
  printf '%s' "$C_OFF"
fi

(( QUIET )) || printf '\n'
printf '%s\n' "──────────────────────────────────────────────"
printf '%sResult: %s%s   %d OK · %d WARN · %d FAIL · %d skipped\n' \
  "$(color_for "$OVERALL")" "$OVERALL" "$C_OFF" "$OK_COUNT" "$WARN_COUNT" "$FAIL_COUNT" "${#SKIPPED[@]}"

if (( ${#PROBLEMS[@]} > 0 )); then
  printf '\nNeeds attention:\n'
  # Failures first, then warnings.
  for p in "${PROBLEMS[@]}"; do [[ $p == FAIL* ]] && printf '%s\n' "$p"; done
  for p in "${PROBLEMS[@]}"; do [[ $p == WARN* ]] && printf '%s\n' "$p"; done
fi | awk -F'\t' -v cw="$C_WARN" -v cf="$C_FAIL" -v off="$C_OFF" '
  NF < 2 { print; next }
  { c = ($1 == "FAIL") ? cf : cw
    printf "  %s%-4s%s  %s\n", c, $1, off, $2
    if ($3 != "") printf "        → %s\n", $3 }'

exit "$EXIT"
