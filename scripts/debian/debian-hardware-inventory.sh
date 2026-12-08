#!/usr/bin/env bash

# ============================================================
# Hardware Inventory for Debian / Proxmox Hosts
# ============================================================
#
# Reports the system, CPU, memory slots, disks and local filesystems
# of a physical host, as plain text or as Markdown for a Proxmox
# node's Notes. Dell-friendly (adds a support link from the service
# tag), but works on any vendor.
#
# STATUS: tested on a Dell OptiPlex Proxmox VE host and a Debian 13 VM.
#
# OUTPUT IS SENSITIVE: reports contain real hostnames, IP addresses,
# serial numbers and service tags. Keep them in Proxmox Notes or a
# private folder; never commit a report to the public repository.
#
# Setup (run once on the host):
#   Copy the script to the host, for example from the public repo:
#     curl -fsSLO https://raw.githubusercontent.com/ec-builds/enterprise-homelab/main/scripts/debian/debian-hardware-inventory.sh
#   or from your workstation:
#     scp debian-hardware-inventory.sh <user>@<host>:~/scripts/
#
#   Make it executable:
#     chmod +x debian-hardware-inventory.sh
#
# NOTE: the script needs dmidecode to read hardware details. If it isn't
# installed, the script asks before installing it with apt. Answer no
# (or don't run the script) if you don't want it installed; the script
# then exits without changing anything. To install it yourself first:
#     sudo apt install dmidecode
#
# Usage:
#   sudo ./debian-hardware-inventory.sh               # plain-text report
#   sudo ./debian-hardware-inventory.sh --md          # Markdown (paste into Proxmox node Notes)
#   sudo ./debian-hardware-inventory.sh --md -o FILE  # also save the report to FILE
#
# Run it on the physical host. Inside a VM or container the hardware
# details are virtual, and the report says so.
#
# Requires: dmidecode, lsblk, lscpu, free, df
# ============================================================

set -euo pipefail

FORMAT="text"
OUT=""

usage() { echo "Usage: sudo $0 [--md] [-o FILE]"; }

while [[ $# -gt 0 ]]; do
  case "$1" in
    --md) FORMAT="md" ;;
    -o|--output) OUT="${2:?missing file for -o}"; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage >&2; exit 1 ;;
  esac
  shift
done

if [[ $EUID -ne 0 ]]; then
  echo "Run as root (sudo): dmidecode needs root to read hardware details." >&2
  echo "If dmidecode isn't installed, the script will ask before installing it." >&2
  exit 1
fi

# dmidecode isn't always installed. Ask before installing it; never install silently.
if ! command -v dmidecode >/dev/null; then
  echo "NOTE: dmidecode is not installed. This script needs it to read hardware details." >&2
  if [[ -t 0 ]]; then
    read -r -p "Install dmidecode now with apt? [y/N] " answer
  else
    answer="n"   # no terminal to ask, so don't install
  fi
  if [[ $answer =~ ^[Yy]$ ]]; then
    apt-get install -y dmidecode
  else
    echo "Not installed. Install it with 'sudo apt install dmidecode', or don't run this script." >&2
    exit 1
  fi
fi

for bin in lsblk lscpu free df; do
  command -v "$bin" >/dev/null || { echo "Missing '$bin' (apt install util-linux procps coreutils)" >&2; exit 1; }
done

dmi() { dmidecode -s "$1" 2>/dev/null | head -n1 | xargs || true; }
trim() { sed -E 's/^[[:space:]]+|[[:space:]]+$//g'; }

HOST=$(hostname)
MFR=$(dmi system-manufacturer)
MODEL=$(dmi system-product-name)
SERIAL=$(dmi system-serial-number)
BIOS_VER=$(dmi bios-version)
BIOS_DATE=$(dmi bios-release-date)
OS=$(. /etc/os-release && echo "${PRETTY_NAME:-unknown}")
KERNEL=$(uname -r)
VIRT=$(systemd-detect-virt 2>/dev/null) || true
VIRT=${VIRT:-none}
# Host addresses only: skip container and VM bridges (Docker, libvirt, CNI), which
# would otherwise flood the list on a Docker host. Proxmox's vmbr bridges are kept,
# since the host's own address lives on one.
host_ips() {
  if command -v ip >/dev/null; then
    ip -o addr show scope global 2>/dev/null \
      | awk '$2 !~ /^(docker|br-|veth|virbr|cni|flannel)/ { sub(/\/.*/, "", $4); print $4 }' \
      | xargs || true
  else
    hostname -I 2>/dev/null | xargs || true
  fi
}
IPS=$(host_ips)
DATE=$(date +%F)

CPU_MODEL=$(lscpu | awk -F: '/^Model name/{print $2; exit}' | trim)
SOCKETS=$(lscpu | awk -F: '/^Socket\(s\)/{print $2; exit}' | trim)
CORES=$(lscpu | awk -F: '/^Core\(s\) per socket/{print $2; exit}' | trim)
THREADS=$(nproc --all)

MEM_TOTAL=$(free -h | awk '/^Mem:/{print $2}')
MEM_USED=$(free -h | awk '/^Mem:/{print $3}')
MEM_AVAIL=$(free -h | awk '/^Mem:/{print $7}')
MEM_MAX=$(dmidecode -t 16 2>/dev/null | awk -F': ' '/Maximum Capacity/{print $2; exit}')

# One line per memory slot: locator|size|type|speed|configured speed|manufacturer|part
mem_modules() {
  dmidecode -t 17 2>/dev/null | awk -F': ' '
    function flush() { if (loc != "") print loc "|" size "|" type "|" speed "|" cfg "|" mfr "|" part }
    /^Memory Device/                      { flush(); loc=size=type=speed=cfg=mfr=part="" }
    /^\tLocator:/                         { loc=$2 }
    /^\tSize:/                            { size=$2 }
    /^\tType:/                            { type=$2 }
    /^\tSpeed:/                           { speed=$2 }
    /^\tConfigured (Memory|Clock) Speed:/ { cfg=$2 }
    /^\tManufacturer:/                    { mfr=$2 }
    /^\tPart Number:/                     { part=$2; gsub(/[ \t]+$/, "", part) }
    END                                   { flush() }'
}

# Memory makers: some BIOSes report a raw JEDEC code (such as 859B0000802C)
# instead of a name. Translate the common ones and keep the code alongside.
mem_vendor() {
  local raw=$1 name=""
  case ${raw^^} in
    859B*)            name="Crucial" ;;
    802C*|2C00*)      name="Micron" ;;
    80CE*|CE00*)      name="Samsung" ;;
    80AD*|AD00*)      name="SK Hynix" ;;
    0198*|9801*)      name="Kingston" ;;
  esac
  if [[ -n $name ]]; then echo "$name ($raw)"; else echo "$raw"; fi
}

# Value of KEY from one line of `lsblk -P` output (KEY="value" pairs).
# lsblk escapes quotes inside values, so a simple match is safe; no eval needed.
lsblk_field() {
  local key=$1 line=$2 re
  re="(^|[[:space:]])${key}=\"([^\"]*)\""
  if [[ $line =~ $re ]]; then printf '%b' "${BASH_REMATCH[2]}"; fi
}

# One line per physical disk: name|size|kind|bus|model|serial
disks() {
  local line name size rota tran model serial kind
  while IFS= read -r line; do
    name=$(lsblk_field NAME "$line")
    size=$(lsblk_field SIZE "$line")
    rota=$(lsblk_field ROTA "$line")
    tran=$(lsblk_field TRAN "$line")
    model=$(lsblk_field MODEL "$line")
    serial=$(lsblk_field SERIAL "$line")
    [[ $name =~ ^(loop|zram|ram|sr) ]] && continue
    if [[ $model =~ ^(QEMU|VBOX|Virtual|VMware) || $tran == "virtio" || $name =~ ^(vd|xvd) ]]; then kind="Virtual"
    elif [[ $rota == "1" ]]; then kind="HDD"
    elif [[ $tran == "nvme" ]]; then kind="NVMe SSD"
    else kind="SSD"; fi
    echo "${name}|${size}|${kind}|${tran:--}|${model:--}|${serial:--}"
  done < <(lsblk -dnP -o NAME,SIZE,ROTA,TRAN,MODEL,SERIAL)
}

# Local filesystems only (-l skips network shares); pseudo filesystems excluded.
filesystems() {
  df -hl --output=source,size,used,avail,pcent,target \
    -x tmpfs -x devtmpfs -x overlay -x efivarfs -x squashfs 2>/dev/null | tail -n +2
}

dell_link() {
  [[ $MFR == Dell* && -n $SERIAL ]] && echo "https://www.dell.com/support/home/en-us/product-support/servicetag/${SERIAL}"
  return 0
}

render_text() {
  echo "===== SYSTEM ====="
  printf '%-14s %s\n' "Hostname:" "$HOST" "Manufacturer:" "$MFR" "Model:" "$MODEL" \
    "Serial/Tag:" "$SERIAL" "BIOS:" "$BIOS_VER ($BIOS_DATE)" "OS:" "$OS" \
    "Kernel:" "$KERNEL" "IP(s):" "${IPS:--}" "Virtualized:" "$VIRT"
  [[ $VIRT != "none" ]] && echo "WARNING: running inside $VIRT - hardware/serial info is virtual. Run on the host."
  local link; link=$(dell_link); [[ -n $link ]] && printf '%-14s %s\n' "Dell support:" "$link"

  echo; echo "===== CPU ====="
  echo "$CPU_MODEL"
  echo "Sockets: $SOCKETS   Cores/socket: $CORES   Threads: $THREADS"

  echo; echo "===== MEMORY ====="
  echo "Total: $MEM_TOTAL   Used: $MEM_USED   Available: $MEM_AVAIL   Max supported: ${MEM_MAX:--}"
  mem_modules | while IFS='|' read -r loc size type speed cfg mfr part; do
    if [[ $size == "No Module Installed" || -z $size ]]; then
      printf '  %-8s empty\n' "$loc"
    else
      printf '  %-8s %s %s, rated %s, running %s, %s %s\n' "$loc" "$size" "$type" "$speed" "${cfg:--}" "$(mem_vendor "$mfr")" "$part"
    fi
  done

  echo; echo "===== DISKS ====="
  printf '%-10s %-8s %-9s %-6s %-28s %s\n' NAME SIZE TYPE BUS MODEL SERIAL
  disks | while IFS='|' read -r name size kind tran model serial; do
    printf '%-10s %-8s %-9s %-6s %-28s %s\n' "$name" "$size" "$kind" "$tran" "$model" "$serial"
  done

  echo; echo "===== FILESYSTEMS ====="
  printf '%-30s %6s %6s %6s %5s %s\n' SOURCE SIZE USED AVAIL USE% MOUNT
  # Long sources (such as LVM paths) are shortened so the columns stay aligned.
  filesystems | awk '{ s=$1; if (length(s) > 30) s=substr(s, 1, 27) "...";
                       printf "%-30s %6s %6s %6s %5s %s\n", s,$2,$3,$4,$5,$6 }'
}

render_md() {
  echo "# 🖥️ ${HOST}"
  echo
  echo "| | |"
  echo "|---|---|"
  echo "| **Model** | ${MFR} ${MODEL} |"
  echo "| **Serial / Service Tag** | \`${SERIAL}\` |"
  echo "| **BIOS** | ${BIOS_VER} (${BIOS_DATE}) |"
  echo "| **OS** | ${OS} |"
  echo "| **Kernel** | ${KERNEL} |"
  echo "| **IP(s)** | ${IPS:--} |"
  [[ $VIRT != "none" ]] && echo "| **Virtualized** | ⚠️ ${VIRT} (hardware info is virtual) |"
  echo
  echo "## CPU"
  echo "- ${CPU_MODEL}"
  echo "- ${CORES} cores/socket × ${SOCKETS} socket(s), ${THREADS} threads"
  echo
  echo "## Memory"
  echo "- **Installed:** ${MEM_TOTAL} · **Used:** ${MEM_USED} · **Max supported:** ${MEM_MAX:--}"
  echo
  echo "| Slot | Size | Type | Rated / Running | Module |"
  echo "|---|---|---|---|---|"
  mem_modules | while IFS='|' read -r loc size type speed cfg mfr part; do
    if [[ $size == "No Module Installed" || -z $size ]]; then
      echo "| ${loc} | *empty* | — | — | — |"
    else
      echo "| ${loc} | ${size} | ${type} | ${speed} / ${cfg:--} | $(mem_vendor "$mfr") ${part} |"
    fi
  done
  echo
  echo "## Storage"
  echo "| Device | Size | Type | Model | Serial |"
  echo "|---|---|---|---|---|"
  disks | while IFS='|' read -r name size kind tran model serial; do
    echo "| ${name} | ${size} | ${kind} | ${model} | \`${serial}\` |"
  done
  echo
  echo "| Filesystem | Size | Used | Avail | Use% | Mount |"
  echo "|---|---|---|---|---|---|"
  filesystems | awk '{printf "| %s | %s | %s | %s | %s | `%s` |\n", $1,$2,$3,$4,$5,$6}'
  local link; link=$(dell_link)
  if [[ -n $link ]]; then echo; echo "[Dell support – ${SERIAL}](${link})"; fi
  echo
  echo "_Inventory generated: ${DATE}_"
}

render() { if [[ $FORMAT == "md" ]]; then render_md; else render_text; fi; }

if [[ -n $OUT ]]; then
  render | tee "$OUT"
  # The script runs as root; give the saved report back to the user who ran sudo.
  if [[ -n ${SUDO_USER:-} ]]; then chown "$SUDO_USER": "$OUT"; fi
  echo "Saved to $OUT" >&2
else
  render
fi
