# Windows `robocopy` Reference

## Overview

How to copy large files and folders on Windows with `robocopy`, including to a NAS share over a slow or unreliable link. Like `rsync`, it skips files that are already up to date, can resume interrupted copies and can copy only matching files. It's built into Windows, so there's nothing to install.

Examples copy from `D:\files` on a Windows PC to the share `\\nas-lab\backup-share\files`. Run them in PowerShell or Command Prompt.

## Basic Copy

```powershell
robocopy "D:\files" "\\nas-lab\backup-share\files" /E /Z /R:3 /W:10 /ETA
```

The order is always **source**, then **destination**, then optional **file names**, then options.

| Option | What it does |
|---|---|
| `/E` | Copies subfolders, including empty ones. `/S` copies subfolders but skips empty ones |
| `/Z` | Restartable mode. An interrupted file continues from where it stopped instead of starting over |
| `/R:3` | Retries a failed file 3 times. The default is 1,000,000, which can make a stuck copy look frozen for days |
| `/W:10` | Waits 10 seconds between retries. The default is 30 |
| `/ETA` | Shows the estimated finish time for each file |
| `/L` | Dry run. Lists what would be copied and copies nothing |

Re-running the same command copies only files that are new or changed, comparing size and modified time. Files already at the destination are skipped.

### Paths

- **Don't end a quoted path with a backslash.** In `"D:\files\"`, the `\"` is read as a literal quote and breaks the command. Write `"D:\files"`.
- **`robocopy` copies the contents of the source folder** into the destination folder, and creates the destination if it doesn't exist. There's no trailing-slash rule as with `rsync`.
- **UNC paths** such as `\\nas-lab\backup-share` work directly. Connect to the share once in File Explorer, or with `net use`, so Windows has the credentials.

## Copy Only Some Files

List file names or wildcards after the destination:

```powershell
robocopy "D:\files" "\\nas-lab\backup-share\files" "annual-report.*" "Invoice*2026*" /Z /R:3 /W:10 /L
```

- **`name.*`** matches any extension. `report.*` doesn't also match `report 2.pdf`.
- **`*` in the middle** matches anything between the words.
- **Matching isn't case-sensitive**, unlike `rsync`.
- **Quote names with spaces.** Apostrophes, as in `"Team's Notes.*"`, are fine inside double quotes.
- Without `/E` or `/S`, only the source folder itself is searched, not its subfolders.

### Exclude Files and Folders

```powershell
/XF "~$*" "Thumbs.db" "desktop.ini" "*.tmp"
/XD "node_modules" "$RECYCLE.BIN" "System Volume Information"
```

`/XF` excludes files and `/XD` excludes folders, by name or wildcard. Add them anywhere after the destination. The `~$*` pattern skips the temporary files Office creates while a document is open.

## Mirror a Folder

```powershell
robocopy "D:\files" "\\nas-lab\backup-share\files" /MIR /Z /R:3 /W:10 /L
```

`/MIR` makes the destination an exact copy of the source, which includes **deleting** files at the destination that no longer exist in the source. Point it at the wrong destination and it deletes that folder's contents. Always run it with `/L` first and read the list of `*EXTRA File` lines, which are the files it would delete.

For a copy that never deletes anything, use `/E` instead.

## Large Copies

```powershell
robocopy "D:\files" "\\nas-lab\backup-share\files" /E /Z /MT:8 /R:3 /W:10 /NP /LOG+:"C:\Logs\robocopy.log" /TEE
```

| Option | What it does |
|---|---|
| `/MT:8` | Copies 8 files at once. Speeds up many small files. It usually doesn't help a few large files over a slow link |
| `/J` | Unbuffered I/O. Faster for very large files on fast local disks and networks |
| `/NP` | Hides the per-file percentage, which becomes unreadable with `/MT` or in a log file |
| `/LOG+:file` | Appends the output to a log file. `/LOG:` overwrites it |
| `/TEE` | Shows the output on screen as well as in the log |
| `/IPG:50` | Waits 50 ms between blocks, to limit bandwidth on a shared link. It can't be combined with `/MT` |
| `/FFT` | Allows a 2-second difference in file times. Use it when copying to a NAS or a FAT/exFAT drive if `robocopy` keeps re-copying unchanged files |
| `/XJ` | Skips junction points. Use it when copying user profile folders, which contain junctions that can make the copy loop |

## What Gets Copied

By default `robocopy` copies file data, attributes and timestamps (`/COPY:DAT`). Folder timestamps are kept with `/DCOPY:T`.

`/COPYALL` also copies NTFS permissions, owner and auditing information. It only works between NTFS volumes, usually needs an administrator prompt, and is rarely wanted for a NAS share, which manages its own permissions.

## Read the Results

At the end, `robocopy` prints a summary table:

```text
               Total    Copied   Skipped  Mismatch    FAILED    Extras
    Dirs :        12         2        10         0         0         0
   Files :       348        41       307         0         0         0
   Bytes :   68.0 g   14.9 g    53.1 g         0         0         0
```

- **Copied** is what moved in this run. **Skipped** was already up to date.
- **FAILED** should be `0`. If it isn't, the log lists each failed file with its error.
- **Extras** are files at the destination that aren't in the source. `/MIR` deletes them.

To confirm a copy is complete, run it again with `/L`. If `Copied` is `0`, nothing is left.

### Exit Codes

`robocopy` doesn't use `0` for success the way most commands do. Its exit code adds together these values:

| Code | Meaning |
|---|---|
| 0 | Nothing to copy. Everything was already up to date |
| 1 | Files were copied |
| 2 | Extra files exist at the destination |
| 4 | Some files or folders didn't match |
| 8 | Some files failed to copy |
| 16 | Fatal error, such as an invalid path or no access |

**0 to 7 means success. 8 or higher means something failed.** In a script, check it with `$LASTEXITCODE` in PowerShell or `%ERRORLEVEL%` in Command Prompt:

```powershell
robocopy "D:\files" "\\nas-lab\backup-share\files" /E /Z /R:3 /W:10
if ($LASTEXITCODE -ge 8) { Write-Host "Copy failed" }
```

## Errors

| Message | Cause | Fix |
|---|---|---|
| `ERROR 5 (0x00000005) Access is denied` | No permission on the source or destination | Check share and NTFS permissions, or run as administrator for protected folders |
| `ERROR 53` or `ERROR 67` | The network path or share name can't be found | Check the UNC path, and that the NAS is reachable |
| `ERROR 112` | The destination is out of space | Free space, or check you're writing to the right share |
| `ERROR 32` | The file is open in another program | Close it, or exclude it with `/XF` |
| Seems frozen on one file | It's retrying with the defaults of 1,000,000 retries, 30 seconds apart | Always set `/R:` and `/W:` |
| Copies unchanged files every run | The NAS or drive stores times differently | Add `/FFT` |

## `robocopy` and `rsync` Compared

| Task | `robocopy` | `rsync` |
|---|---|---|
| Dry run | `/L` | `-n` |
| Include subfolders | `/E` | `-r` |
| Resume a partial file | `/Z` | `--partial` |
| Choose files | Names after the destination | `--include` and `--exclude` |
| Exclude | `/XF` and `/XD` | `--exclude` |
| Mirror, deleting extras | `/MIR` | `--delete` |
| Limit bandwidth | `/IPG:` | `--bwlimit=` |
| Case-sensitive patterns | No | Yes |

## Related Documentation

- [Linux `rsync` Reference](../linux/linux-rsync-reference.md)
