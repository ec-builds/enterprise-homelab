# Linux `rsync` Reference

## Overview

How to copy large files to another machine over SSH with `rsync`, including over a slow or unreliable VPN link. `rsync` skips files that are already there, resumes interrupted copies, and can copy only the files you name from a larger folder.

Examples copy from a Mac with a NAS share mounted at `/Volumes/<share>/files/` to `docker-lab-01`, whose data drive is mounted at `/mnt/data/files/`, as `lab-admin`.

## Basic Copy

```bash
caffeinate -i rsync -rtvh --partial --progress \
  "/Volumes/<share>/files/" \
  lab-admin@docker-lab-01:/mnt/data/files/
```

| Option | What it does |
|---|---|
| `caffeinate -i` | macOS only. Keeps the Mac awake until the command finishes. It doesn't stop sleep when a laptop lid is closed |
| `-r` | Copies folders and their contents |
| `-t` | Keeps modified times. `rsync` compares size and time to decide what's already copied, so without `-t` every re-run copies everything again |
| `-v` | Lists each file as it's copied |
| `-h` | Shows sizes and speeds as `2.6MB/s` and `65.7G` |
| `--partial` | Keeps a half-copied file if the copy is interrupted, so the next run continues it instead of starting over |
| `--progress` | Shows progress, speed and time left for each file |
| `-n` | Dry run. Shows what would be copied and copies nothing |

### `-rt` Instead of `-a`

`-a` (archive) also copies permissions, owners, groups and symlinks. exFAT and FAT drives can't store Linux owners or permissions, so `-a` prints an error for every file. `-rt` copies the files, folders and times, which is all a data drive needs. Use `-a` between Linux file systems such as ext4.

### Trailing Slashes

| Source | Result |
|---|---|
| `files/` | Copies what's inside `files` into the destination |
| `files` | Copies the `files` folder itself, creating `files/files` if the destination is already called `files` |

End the destination path with `/` as well.

## Copy Only Some Files

Include the files you want, then exclude everything else:

```bash
caffeinate -i rsync -rtvh --partial --progress -n \
  --exclude="._*" --exclude=".DS_Store" \
  --include="annual-report.*" \
  --include="Project Plan 2.*" \
  --include="Invoice*2026*" \
  --include="Team's Notes.*" \
  --exclude="*" \
  "/Volumes/<share>/files/" \
  lab-admin@docker-lab-01:/mnt/data/files/
```

- **Order matters.** `rsync` checks each file against the rules from top to bottom and uses the first match. Exclude junk files first, then include the files you want, then `--exclude="*"` last. If `--exclude="*"` came first, nothing would be copied.
- **`name.*`** matches any extension, such as `.pdf`, `.docx` or `.xlsx`. `report.*` doesn't also match `report 2.pdf`.
- **`*` in the middle**, as in `Invoice*2026*`, matches anything between the words, including dashes, underscores and spaces.
- **Patterns are case-sensitive.** Match the file name exactly as it's written.
- **Use double quotes** around every pattern. Names with apostrophes, like `Team's Notes`, break single quotes.
- **`._*` and `.DS_Store`** are macOS metadata files. Excluding them keeps them off the destination.

This only works for files directly in the source folder. Files inside subfolders, such as `project/plan.pdf`, need `--include="*/"` as well.

### Use a List File Instead

For a long list, put file names in a text file, one per line, relative to the source folder:

```text
annual-report.pdf
Project Plan 2.docx
```

```bash
caffeinate -i rsync -rtvh --partial --progress --files-from=picks.txt \
  "/Volumes/<share>/files/" \
  lab-admin@docker-lab-01:/mnt/data/files/
```

This needs exact file names, extensions included, and ignores include and exclude patterns.

## Before a Large Copy

Run these on the destination:

```bash
df -h /mnt/data
touch /mnt/data/files/test && rm /mnt/data/files/test
```

- **Check the destination path is the right drive.** A path in the home folder, such as `~/uploads/`, writes to the system disk and can fill it, which affects every service on that machine.
- **Check free space** against the dry run's `total size`.
- **Check write access** as the user `rsync` logs in as. On exFAT or FAT drives, ownership comes from the mount options, so the drive's `/etc/fstab` line needs `uid=` and `gid=` for that user, for example `rw,nofail,uid=1000,gid=1000,fmask=0022,dmask=0022`.

## Read the Results

The dry run and the end of each real run print a summary:

```text
sent 14.9G bytes  received 266K bytes  2.58M bytes/sec
total size is 68.0G  speedup is 4.57
```

- **`total size`** is the size of every matched file, including ones skipped because they were already there. It isn't the amount sent.
- **`sent`** is the amount actually transferred in this run.
- **`speedup`** is total size divided by the amount sent. A high number means most files were already up to date.
- **In a dry run**, only `sent` and `total size` mean anything. The speed is meaningless, since nothing was copied.

To confirm a copy is complete, run it again with `-n`. If no file names are listed, there's nothing left to copy.

## Survive Interruptions

A router reboot, a VPN drop or a sleeping laptop stops `rsync`. Running the same command again resumes it: finished files are skipped and `--partial` continues the interrupted one.

To resume automatically, set up an SSH key so no password is asked, then wrap the command in a retry loop:

```bash
ssh-copy-id lab-admin@docker-lab-01
```

```bash
until caffeinate -i rsync -rtvh --partial --progress \
  -e "ssh -o ServerAliveInterval=30 -o ServerAliveCountMax=6" \
  "/Volumes/<share>/files/" \
  lab-admin@docker-lab-01:/mnt/data/files/; do
  echo "rsync stopped, retrying in 60 seconds..."; sleep 60
done
```

`ServerAliveInterval` and `ServerAliveCountMax` make SSH give up on a dead connection after about three minutes instead of hanging, and the loop then retries until `rsync` succeeds. Press Ctrl+C twice to stop it completely.

### Limit the Bandwidth

To keep the remote site's internet usable during a long copy, cap the speed, for example to 5 MB/s:

```bash
--bwlimit=5m
```

## Errors

| Message | Cause | Fix |
|---|---|---|
| `No space left on device (28)` | The destination is full, or you're writing to the wrong disk | Check the path and `df -h`. Move files to the right drive if needed |
| `Permission denied` | The SSH user can't write to the destination | Fix ownership or the mount's `uid`/`gid` options |
| `failed to set permissions` or `chown` errors | Using `-a` on exFAT or FAT | Use `-rt` instead |
| `Connection reset by peer`, `Broken pipe`, code 255 | The connection dropped | Run the same command again, or use the retry loop |
| `error in file IO (code 11)` | A write failed on the destination, usually from lack of space | Check `df -h` |
| Exit code 23 or 24 | Some files couldn't be read, or changed during the copy | Read the lines above the error, then re-run |
| A file is missing from the dry run | The pattern doesn't match the file name exactly | Check the spelling and case with `ls` |

## macOS Notes

- **Use a current `rsync`.** Newer macOS versions replace `rsync` with `openrsync`, which lacks some options. Check with `rsync --version`. If it doesn't say `rsync version 3`, run `brew install rsync` and open a new terminal.
- **zsh doesn't treat `#` as a comment** in pasted commands unless `setopt interactivecomments` is set, so keep comments out of commands you paste.
- **Mount the NAS share in Finder** (⌘K) first. It appears under `/Volumes/`.

## Related Documentation

- [Linux Filesystem Reference](./linux-filesystem-reference.md)
- [Windows `robocopy` Reference](../windows/windows-robocopy-reference.md)
- [SSH Client Configuration](../ssh/ssh-client-config.md)
