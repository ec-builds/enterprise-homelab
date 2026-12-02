# Jellyfin in Docker with Intel Quick Sync

## Overview

How to run Jellyfin with Docker Compose on a Debian VM, with the media on a NAS and an Intel GPU passed through from Proxmox for hardware transcoding. The VM keeps nothing but Jellyfin's settings and cache; the media stays on the NAS, mounted read-only.

```text
nas-lab (SMB) ──► /mnt/media (read-only) ──┐
                                           ├──► Jellyfin container ──► clients
Intel GPU (passed through) ──► /dev/dri ───┘
```

Examples use these placeholders:

| Item | Value |
|---|---|
| Media VM | `media-lab-01`, `10.0.0.80` |
| Project directory | `/opt/docker/jellyfin` |
| Media mount | `/mnt/media` on the VM, `/media` in the container |
| GPU | Intel UHD Graphics 730, passed through from `prox-lab-03` |
| GPU render device | `/dev/dri/renderD128` |
| Web interface | `http://10.0.0.80:8096` |

The Compose file and GPU startup service are in [configs/docker/jellyfin/](../../../configs/docker/jellyfin/). Why the lab uses a passed-through GPU, and the original test results on the earlier HD Graphics 530, are in [Jellyfin Hardware Acceleration and GPU Passthrough](../../../projects/media-services-platform/jellyfin-gpu-passthrough.md). Which formats a GPU can decode depends on its generation, so check with `vainfo` (below) rather than copying another GPU's settings.

## Before You Start

| Requirement | Guide |
|---|---|
| The Intel GPU is passed through to the VM | [Proxmox PCI Device Passthrough](../proxmox/proxmox-PCI-device-passthrough.md) |
| The NAS share is mounted read-only at `/mnt/media` | [Debian SMB Secure Mount](../debian/debian-smb-secure-mount.md) |
| Docker and Docker Compose are installed | [Docker Installation](../docker/docker-installation.md) |

Check the GPU and the media from the VM:

```bash
ls -l /dev/dri
ls /mnt/media
```

`/dev/dri` should list `renderD128`, and `/mnt/media` your library folders.

## Find the Render Group ID

The container gets the GPU by joining the VM's `render` group, and that group's number differs between systems:

```bash
getent group render
```

The output looks like `render:x:992:`. The number, here `992`, goes in the Compose file.

## Create the Project Directory and Network

```bash
sudo mkdir -p /opt/docker/jellyfin/{config,cache}
sudo chown -R $USER:$USER /opt/docker/jellyfin
cd /opt/docker/jellyfin
docker network ls | grep -w media || docker network create media
```

The `media` network is shared by the media services on this VM.

## Create the Compose File

```bash
vi docker-compose.yaml
```

```yaml
services:
  jellyfin:
    image: jellyfin/jellyfin:12.0
    container_name: jellyfin
    restart: unless-stopped

    networks:
      - media

    ports:
      - "8096:8096/tcp"
      - "7359:7359/udp"

    volumes:
      - ./config:/config
      - ./cache:/cache
      - /mnt/media:/media:ro

    devices:
      - /dev/dri/renderD128:/dev/dri/renderD128

    group_add:
      - "992"

networks:
  media:
    external: true
```

| Line | Why |
|---|---|
| `8096/tcp` | The web interface and the port apps connect to |
| `7359/udp` | Lets Jellyfin apps on the LAN find the server on their own |
| `./config`, `./cache` | Settings, users and library database; the cache can be rebuilt |
| `/mnt/media:/media:ro` | The media, read-only, so Jellyfin can never change or delete it |
| `devices` | Gives the container the GPU's render device |
| `group_add: "992"` | The render group's number from the step above, so the container may use the device |

## Make Jellyfin Wait for the GPU at Boot

After a reboot, Docker can start before the GPU driver has created `/dev/dri/renderD128`. Docker then can't create the container, and Jellyfin stays stopped. A small service waits for the device, then starts Jellyfin.

```bash
sudo vi /etc/systemd/system/jellyfin-gpu-start.service
```

```ini
[Unit]
Description=Start Jellyfin after Intel GPU is available
Requires=docker.service
After=docker.service

[Service]
Type=oneshot
WorkingDirectory=/opt/docker/jellyfin
ExecStartPre=/bin/sh -c 'until [ -e /dev/dri/renderD128 ]; do sleep 1; done'
ExecStart=/usr/bin/docker compose up -d
TimeoutStartSec=60

[Install]
WantedBy=multi-user.target
```

```bash
sudo systemctl daemon-reload
sudo systemctl enable jellyfin-gpu-start.service
```

It checks once a second for up to 60 seconds, so a GPU that never appears doesn't hold up the boot.

## Start Jellyfin

```bash
docker compose config
docker compose up -d
docker compose logs --tail 50 jellyfin
docker exec jellyfin ls -l /dev/dri
```

The last command should list `renderD128` inside the container.

## Set Up Jellyfin

1. Open `http://10.0.0.80:8096` and follow the setup wizard.
2. Create the administrator account and store the password in the password manager. Create a separate, non-admin account for everyday watching.
3. Add the libraries using the container's paths, for example `/media/movies` and `/media/music`. `/mnt/media` doesn't exist inside the container.
4. Finish the wizard, then let the first library scan complete.

## Turn On Hardware Transcoding

### 1. Check What the GPU Can Decode

Jellyfin only works well if hardware decoding is turned on for the formats the GPU really supports. A format that's ticked but not supported makes transcodes of that format fail instead of falling back to the CPU. The Jellyfin image includes `vainfo`, which lists what the GPU supports:

```bash
docker exec jellyfin /usr/lib/jellyfin-ffmpeg/vainfo --display drm --device /dev/dri/renderD128
```

Each line is a profile and an entrypoint. `VLD` means the GPU can decode that profile, and `EncSlice` or `EncSliceLP` means it can encode it:

| Profile in `vainfo` | Checkbox in Jellyfin |
|---|---|
| `VAProfileH264...` | H264 |
| `VAProfileHEVCMain` | HEVC |
| `VAProfileHEVCMain10` | HEVC 10bit |
| `VAProfileMPEG2...` | MPEG2 |
| `VAProfileVC1...` | VC1 |
| `VAProfileVP8Version0_3` | VP8 |
| `VAProfileVP9Profile0` | VP9 |
| `VAProfileVP9Profile2` | VP9 10bit |
| `VAProfileAV1Profile0` | AV1 |

Tick a decode box only if its profile has a `VLD` line.

### 2. Set Up Transcoding

1. Go to **Dashboard → Playback → Transcoding**.
2. Set **Hardware acceleration** to **Intel Quicksync (QSV)**.
3. Set **QSV Device** to `/dev/dri/renderD128`.
4. Under **Enable hardware decoding for**, tick the formats with a `VLD` line from step 1, and leave the rest unticked. Leave **HEVC RExt 8/10bit** and **HEVC RExt 12bit** unticked unless `vainfo` lists them.
5. Leave **Prefer OS native DXVA or VA-API hardware decoders** ticked.
6. Under **Hardware encoding options**, tick **Enable hardware encoding**. Leave **Enable Intel Low-Power H.264 hardware encoder** and **Enable Intel Low-Power HEVC hardware encoder** unticked: they need the i915 HuC firmware set up on the VM.
7. Under **Encoding format options**, leave **Allow encoding in HEVC format** and **Allow encoding in AV1 format** unticked unless the GPU encodes them. H.264 is always used.
8. Leave **Enable VPP Tone mapping** and **Enable Tone mapping** unticked unless the GPU supports HDR tone mapping.
9. Choose **Save** at the bottom of the page.

### 3. Set Up Trickplay

Trickplay images are the previews shown while seeking. Generating them uses the same CPU as playback, so move it to the GPU and keep it in the background:

1. Go to **Dashboard → Playback → Trickplay**.
2. Tick **Enable hardware decoding** and **Enable hardware accelerated MJPEG encoding**.
3. Set **Scan Behavior** to **Non Blocking - queues generation, then returns**, so new media shows up in the library before its previews are made.
4. Set **Process Priority** to **Below Normal**, so preview generation gives way to playback.
5. Leave the rest at the defaults (**Image Interval** `10000`, **Width Resolutions** `320`, **FFmpeg Threads** `1`) and choose **Save**.

## Test

| Check | Expected |
|---|---|
| Play a title in a browser | It plays |
| Limit the quality to `2 Mbps` in the player and turn on subtitles | Jellyfin has to transcode, and **Dashboard** shows the session as transcoding |
| The FFmpeg log check below, during that playback | Lines with `vaapi`, `qsv` and `h264_qsv` |
| `sudo reboot`, then `docker ps` after it's back | `jellyfin` is running without starting it by hand |
| `systemctl status jellyfin-gpu-start.service` after the reboot | `Active: inactive (dead)` with a successful exit, which is normal for a one-shot service |

Check which hardware FFmpeg used for the newest transcode:

```bash
docker exec jellyfin sh -c 'latest=$(ls -t /config/log/FFmpeg.Transcode-*.log | head -1); echo "Log: $latest"; grep -E "init_hw_device|hwaccel|h264_qsv|scale_vaapi|hwmap|overlay_qsv" "$latest"'
```

Seeing the GPU in `/dev/dri` only shows it's available. `h264_qsv` in the transcode log shows it's actually being used.

## Update Jellyfin

1. Read the release notes; major versions can change the database.
2. Back up `/opt/docker/jellyfin/config` (next section).
3. Change the image tag in `docker-compose.yaml`, then:

```bash
docker compose pull
docker compose up -d
docker compose logs --tail 50 jellyfin
```

4. Play a title and repeat the transcode check, then update the tag in the repository's Compose file.

## Back Up

`/opt/docker/jellyfin/config` holds the users, libraries, watch history and settings; a backup of the VM includes it. The cache folder can be left out. The media itself lives on the NAS and is backed up there.

## Security

- Reach Jellyfin only from the LAN or over the VPN, unless remote viewing is deliberately set up.
- Keep the admin account for administration, and use standard accounts for watching.
- The media is mounted read-only, both in the SMB mount and in the Compose file, so a compromised Jellyfin can't change it.
- The SMB credentials live in the VM's credentials file, not in the Compose file or the repository.

## Troubleshooting

| Problem | Likely cause |
|---|---|
| After a reboot, Jellyfin is stopped, with `no such file or directory` for `/dev/dri/renderD128` | Docker started before the GPU driver. Check that `jellyfin-gpu-start.service` is enabled |
| `/dev/dri` is empty on the VM | The GPU isn't passed through, or the `i915` driver didn't load. Check `lspci -k` and the passthrough guide |
| Playback fails when transcoding but direct play works | Wrong render group number in `group_add`, or a decode box ticked for a format the GPU doesn't support. Compare the ticked boxes with `vainfo` |
| The transcode log shows no `qsv` or `vaapi` lines | Hardware acceleration isn't saved in **Transcoding**, or the title is direct-playing. Force a transcode with a lower quality and subtitles |
| Libraries are empty | Paths entered as `/mnt/media/...` instead of `/media/...`, or the SMB mount isn't up (`ls /mnt/media`) |
| Apps don't find the server on their own | UDP 7359 is blocked, or the device is on another network. Enter `http://10.0.0.80:8096` by hand |

## Related Documentation

- [Proxmox PCI Device Passthrough](../proxmox/proxmox-PCI-device-passthrough.md)
- [Debian SMB Secure Mount](../debian/debian-smb-secure-mount.md)
- [Jellyfin Hardware Acceleration and GPU Passthrough](../../../projects/media-services-platform/jellyfin-gpu-passthrough.md)
- [Jellyfin Client Testing](../../../projects/media-services-platform/jellyfin-client-testing.md)
- [Jellyfin: Container installation](https://jellyfin.org/docs/general/installation/container/)
- [Jellyfin: Intel hardware acceleration](https://jellyfin.org/docs/general/post-install/transcoding/hardware-acceleration/intel/)
