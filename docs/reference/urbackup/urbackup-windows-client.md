# UrBackup Windows Client

## Overview

How to install the UrBackup client on a Windows PC, run its first backups, and restore files or a whole PC. The server side is in [UrBackup Server Installation](./urbackup-server-install.md).

Examples use the server `urbackup-lab-01` at `10.0.0.31`.

## Install the Client

On each PC:

1. Download the Windows client from the [UrBackup download page](https://www.urbackup.org/download.html).
2. Run the installer as an administrator. It adds the Windows Firewall rules the client needs.
3. When asked, choose to back up the default folders, or pick specific ones. You can change this later from the server.

The PC finds the server on its own when both are on the same network. Within a few minutes it appears in the server's web interface under **Status**.

If it doesn't appear, check that the PC and server are on the same subnet and that nothing is blocking UDP 35622.

## Adjust Settings per PC

In the server web interface, go to **Settings**, select the PC, and override the defaults where needed:

| Setting | Example |
|---|---|
| Default directories to back up | `C:\Users` plus any data folders |
| Excluded files | `*.tmp`, `*\AppData\Local\Temp\*` |
| Volumes to image | `C` |

Give each PC a recognizable name. The client uses the Windows computer name, so rename it in Windows if needed before the first backup.

## Run the First Backups

From **Status** in the web interface, select the PC and start:

1. **Full file backup**
2. **Full image backup**

The first full image is slow, usually hours. Leave the PC on and plugged in, and turn off sleep until it finishes. Later backups only copy changes.

Check **Activities** for progress and **Logs** for errors.

## Make a Restore USB

Image restores need UrBackup's restore boot media, made once and kept with the PCs:

1. Download the **UrBackup Restore** ISO from the [download page](https://www.urbackup.org/download.html).
2. Write it to a USB stick, or add it to a multiboot USB with [Ventoy](../ventoy/ventoy-multiboot-usb.md).
3. Label it.

## Restore Files

From the server web interface:

1. Go to **Backups**, select the PC, then a file backup.
2. Browse to the files and download them, as a single file or a ZIP.

From the PC, right-click the UrBackup tray icon and choose **Restore** to browse that PC's own backups and restore in place.

## Restore a Whole PC

Use this when the drive has failed or Windows won't start:

1. Boot the PC from the restore USB.
2. Connect it to the same network as the server. It finds the server automatically, or you can enter `10.0.0.31`.
3. Log in with a UrBackup web account.
4. Choose the PC, the image, and the target disk.
5. Restore, then reboot without the USB.

Restoring erases the target disk. Check you've selected the right one.

## Test the Backups

A backup isn't proven until it's been restored. After the first backups finish:

- [ ] Restore one file from the web interface and open it
- [ ] Restore one folder in place from the PC's tray icon
- [ ] Boot a spare PC or a test VM from the restore USB and restore an image to it
- [ ] Record the date and the time each restore took

Repeat the file restore every few months, and the image restore at least once a year.

## Troubleshooting

| Problem | Check |
|---|---|
| PC doesn't appear on the server | Same subnet, Windows Firewall rules present, UDP 35622 open |
| Image backup fails | The volume letter in **Volumes to image**, free space on the server, and the PC staying awake |
| Backups stop | The UrBackup service on the PC is running, and the tray icon shows the server connected |

## Related Documentation

- [UrBackup Server Installation](./urbackup-server-install.md)
- [Ventoy Multiboot USB](../ventoy/ventoy-multiboot-usb.md)
