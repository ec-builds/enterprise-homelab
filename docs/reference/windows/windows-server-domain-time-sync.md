# Windows Server Domain Time Sync

**Status: 🟢 Operational**

## Overview

This reference covers how time flows through an Active Directory domain and how to configure it: the domain controller holding the PDC emulator role gets time from external NTP servers, the other domain controllers follow it, and every domain member follows the domain controllers.

Accurate time matters because Kerberos rejects authentication when two machines differ by more than 5 minutes. A domain that only agrees with itself still works internally, but anything that checks time against the outside world, such as Entra ID, Intune or certificate validation, can fail.

> [!NOTE]
> Examples use sanitized names: `lab.example.com`, `dc-lab-01` (PDC emulator) and `dc-lab-02`.

## How Domain Time Works

```text
External NTP (pool.ntp.org, time.cloudflare.com)
        │
        ▼
dc-lab-01  (PDC emulator, forest root)   ← configured manually
        │
        ▼
dc-lab-02  (other domain controllers)    ← domain hierarchy (default)
        │
        ▼
Domain members (servers, clients)        ← domain hierarchy (default)
```

| Machine | Time source | Configured by |
|---|---|---|
| PDC emulator | External NTP servers | `w32tm /config /syncfromflags:manual` |
| Other domain controllers | The PDC emulator | Default (`domhier`) |
| Domain members | Any domain controller | Default (`domhier`) |

Out of the box, the PDC emulator has nothing above it, so it falls back to its own clock (`Local CMOS Clock`) and logs Time-Service event 12. On a VM that clock drifts, and after each restart it starts from the hypervisor host's clock.

## Configure the PDC Emulator

Find which domain controller holds the role:

```powershell
(Get-ADDomain).PDCEmulator
```

On that domain controller, in an elevated PowerShell:

```powershell
w32tm /config /manualpeerlist:"time.cloudflare.com,0x8 pool.ntp.org,0x8" /syncfromflags:manual /reliable:yes /update
Restart-Service w32time
w32tm /resync /force
w32tm /query /status
```

| Option | Meaning |
|---|---|
| `/manualpeerlist` | External NTP servers, separated by spaces |
| `,0x8` | Client mode: query the server as an ordinary NTP client |
| `/syncfromflags:manual` | Use the peer list instead of the domain hierarchy |
| `/reliable:yes` | Advertise this domain controller as the domain's reliable time source |

The domain controller needs outbound UDP `123` to the NTP servers.

## Configure the Other Domain Controllers

Other domain controllers follow the domain hierarchy by default. Check each one:

```powershell
w32tm /query /source
```

It should name the PDC emulator, for example `dc-lab-01.lab.example.com`. If it shows `Local CMOS Clock` or `VM IC Time Synchronization Provider`, reset it:

```powershell
w32tm /config /syncfromflags:domhier /reliable:no /update
Restart-Service w32time
w32tm /resync /force
w32tm /query /source
```

Only the PDC emulator should be marked reliable.

## Verify

| Machine | `w32tm /query /source` | `w32tm /query /status` |
|---|---|---|
| PDC emulator | `time.cloudflare.com,0x8` or `pool.ntp.org,0x8` | `Stratum` about 3 or 4, recent `Last Successful Sync Time` |
| Other domain controllers | The PDC emulator's name | `Stratum` one higher than the PDC emulator |
| Domain members | A domain controller's name | |

Compare a machine's clock with another one:

```powershell
w32tm /stripchart /computer:dc-lab-01 /samples:5 /dataonly
```

The offsets should be well under one second.

## Moving the PDC Emulator Role

The external NTP setting belongs to the role, not to a particular server. When the role moves, for example during a domain controller rebuild:

1. On the **new** PDC emulator, run the [PDC emulator configuration](#configure-the-pdc-emulator).
2. On the **old** PDC emulator, return it to the domain hierarchy:
   ```powershell
   w32tm /config /syncfromflags:domhier /reliable:no /update
   Restart-Service w32time
   w32tm /resync /force
   ```
3. Check both with `w32tm /query /source`.

## Troubleshooting

| Symptom | Check |
|---|---|
| Time-Service event 12 on the PDC emulator | The PDC emulator has no external source. Run the [PDC emulator configuration](#configure-the-pdc-emulator) |
| `w32tm /query /source` shows `Local CMOS Clock` | Not configured. On the PDC emulator, set the peer list; on other domain controllers, reset to `domhier` |
| `w32tm /query /source` shows `VM IC Time Synchronization Provider` | The hypervisor's time integration is overriding the domain hierarchy. Reset to `domhier` and, on Hyper-V, turn off the Time Synchronization integration service for domain controllers |
| `/resync` reports `The computer did not resync because no time data was available` | Outbound UDP `123` is blocked, or the NTP names don't resolve. Test with `w32tm /stripchart /computer:pool.ntp.org /samples:3 /dataonly` |
| Sign-in fails with Kerberos or time-skew errors | A machine is more than 5 minutes off. Compare it with `w32tm /stripchart /computer:dc-lab-01 /samples:5 /dataonly`, then `w32tm /resync /force` on it |
| A domain controller other than the PDC emulator is marked reliable | `w32tm /config /reliable:no /update` and restart `w32time` on it |

## Related Documentation

- [Windows Server Domain Controller Promotion](./windows-server-domain-controller-promotion.md)
- [Additional Domain Controller Validation](./windows-additional-domain-controller-validation.md)
- [Windows Server DNS Validation](./windows-server-DNS-validation.md)
