# Riko NixOS host

This repository is the configuration for the installed physical host
`riko`. The working Git checkout on the host is `/etc/nixos/riko`; edit,
commit, pull, and rebuild there rather than maintaining a second copy.
The only flake target is `#riko`.

## Configuration layout and behavior

| Location                                                                         | Purpose                                                                                                     |
| -------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------- |
| [`flake.nix`](flake.nix), [`flake.lock`](flake.lock)                             | NixOS 26.11 input and the exact pinned Nixpkgs revision.                                                    |
| [`hosts/base.nix`](hosts/base.nix)                                               | Users, SSH, sudo, networking, bootloader, Git, and shell settings.                                          |
| [`hosts/riko/configuration.nix`](hosts/riko/configuration.nix)                   | Physical-host settings, Pangaea enablement, and the selected application services.                          |
| [`hosts/riko/hardware-configuration.nix`](hosts/riko/hardware-configuration.nix) | Hardware detection and the OS disk's root/EFI filesystem identifiers. Regenerate after replacing that disk. |
| [`hosts/dev-ssh-keys.nix`](hosts/dev-ssh-keys.nix)                               | Authorized administrator public SSH keys. Never private keys.                                               |
| [`modules/pangaea.nix`](modules/pangaea.nix)                                     | Assembly, mounting, and local event logging for the existing RAID.                                          |
| [`modules/services.nix`](modules/services.nix)                                   | Podman/Quadlet installation, service dependency checks, Certbot timer, and optional exporter drop-ins.      |
| [`unit_files/quadlet/`](unit_files/quadlet/)                                     | Container images, mounts, environment files, ports, and systemd behavior.                                   |
| [`config/`](config/)                                                             | Application configuration; several files are mounted directly from this checkout.                           |

Keep credentials, private keys, and password hashes outside the checkout.
Tracked flake files are copied to the readable Nix store. An explicit
`path:` flake can include untracked files too; neither `.gitignore` nor
file permissions make a secret safe inside a flake source.

## Rebuilds and updates

Run Git operations as the checkout owner. The recovery procedure below
creates a root-owned checkout, so use `sudo -i` for maintenance there;
the rebuild examples below otherwise work from `dev` using sudo.

Before rebuilding, review `git status` and `git diff`. Add new Nix files
and other new flake inputs with `git add` so the Git-backed flake can
see them. Modified tracked files are included without committing, but
commit and push tested changes so they survive loss of the OS disk.

```sh
sudo nixos-rebuild build --flake /etc/nixos/riko#riko
sudo nixos-rebuild test --flake /etc/nixos/riko#riko
sudo nixos-rebuild switch --flake /etc/nixos/riko#riko
```

| Command             | Behavior                                                                               |
| ------------------- | -------------------------------------------------------------------------------------- |
| `build`             | Builds only; does not activate or change the boot default.                             |
| `test`              | Activates now without changing the boot default. It is not a timed automatic rollback. |
| `switch`            | Activates now and makes the generation the boot default.                               |
| `boot`              | Sets the next boot's generation without activating it now.                             |
| `switch --rollback` | Activates the previous boot generation and makes it the boot default again.            |

Most settings and affected systemd services update during activation.
Kernel, initrd, and some early-boot changes require a reboot to take
full effect. Keep console access when changing networking, access,
boot, or storage. If the machine cannot boot or accept a login, select
an older working NixOS generation from the boot menu.

For NixOS/package updates, run `nix flake update` in the checkout, review
the lockfile diff, build, test, and switch during a maintenance window.
Image digests in the Quadlets are pinned separately; updating Nixpkgs
does not update them. Keep `system.stateVersion` at its original
installation value unless deliberately performing the migrations it
controls; it is not the package-update selector.

## Pangaea storage

Pangaea is an existing five-member Linux MD RAID 5 array with an ext4
filesystem. The OS is on a separate disk.

| Identity             | Configured value                       |
| -------------------- | -------------------------------------- |
| MD array UUID        | `57eab1e4:9d44b327:f2705895:20ffdf09`  |
| ext4 filesystem UUID | `e70b2b3b-54f5-48b2-8018-64744858b823` |
| Mountpoint           | `/mnt/pangaea`                         |

`riko.pangaea.enable = true;` enables mdadm support and mounts the
filesystem by UUID. The module does not create arrays or format disks.

The mount uses `nofail` and a 30-second device timeout so the OS can
boot without storage. Automatic boot-time fsck is disabled for this
mount. All current containers that access Pangaea have both
`RequiresMountsFor=/mnt/pangaea` and
`AssertPathIsMountPoint=/mnt/pangaea`; they should not start against an
empty directory on the OS disk.

```sh
cat /proc/mdstat
sudo mdadm --detail --scan
findmnt --mountpoint /mnt/pangaea
systemctl status mdmonitor.service
sudo journalctl -b -t mdadm
```

Expect all five members active (`[5/5] [UUUUU]`) in normal operation
and the expected ext4 filesystem mounted. Investigate degraded or
resynchronizing arrays before assuming they are healthy.
The mdadm notification handler logs locally with the `mdadm` tag;
it does not send email or remote notifications.

### Required directories, files, and container mounts

Paths in the first column are relative to `/mnt/pangaea/`.
`ro` means read-only inside that container; other listed bind mounts
are writable. Environment files are read by Podman, not bind-mounted.

| Host path under Pangaea          | Service / container destination                         | Contents and recovery importance                                                                                                        |
| -------------------------------- | ------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------- |
| `alertmanager/data/`             | Alertmanager: `/alertmanager`                           | Persistent notification state, including silences.                                                                                      |
| `alertmanager/secrets/`          | Alertmanager: `/secrets` (`ro`)                         | Must contain `pushover.key` and `pushover.token`, referenced by the alert configuration.                                                |
| `certbot/porkbun.ini`            | Certbot: `/conf/porkbun.ini` (`ro`)                     | DNS API credential file. Restore securely; it must be a file, not a directory.                                                          |
| `certbot/letsencrypt/`           | Certbot: `/etc/letsencrypt`                             | Complete certificate/account/renewal tree, including `live` symlinks and their `archive` targets.                                       |
| `certbot/logs/`                  | Certbot: `/var/log/letsencrypt`                         | Renewal logs; useful for diagnostics.                                                                                                   |
| `haproxy/`                       | Certbot: `/haproxy`                                     | Parent directory used for staging certificate bundles.                                                                                  |
| `haproxy/certs/`                 | HAProxy: `/certs` (`ro`); within Certbot's `/haproxy`   | Deployed PEM bundles containing certificate chain and private key. Must be on the same filesystem as `haproxy/` for atomic replacement. |
| `ddclient/.env`                  | ddclient: `EnvironmentFile`                             | Contains `DDCLIENT_PORKBUN_API_KEY` and `DDCLIENT_PORKBUN_API_SECRET_KEY`. There is no longer a Pangaea `/config` directory bind mount. |
| `grafana/`                       | Grafana: `/var/lib/grafana`                             | Database, dashboards, users, and other persistent Grafana state.                                                                        |
| `grafana-secrets/admin-password` | Grafana: `/run/secrets/grafana-admin-password` (`ro`)   | Initial administrator password file. Does not reset an existing database's password.                                                    |
| `influxdb/data/`                 | InfluxDB: `/var/lib/influxdb2`                          | Persistent database storage.                                                                                                            |
| `influxdb/config/`               | InfluxDB: `/etc/influxdb2`                              | Persistent InfluxDB configuration.                                                                                                      |
| `influxdb/admin-username`        | InfluxDB: `/run/secrets/influxdb-admin-username` (`ro`) | Initial setup username file.                                                                                                            |
| `influxdb/admin-password`        | InfluxDB: `/run/secrets/influxdb-admin-password` (`ro`) | Initial setup password file.                                                                                                            |
| `influxdb/admin-token`           | InfluxDB: `/run/secrets/influxdb-admin-token` (`ro`)    | Initial setup token file. Setup values are for a new database, not credential rotation of a restored one.                               |
| `jellyfin/config/`               | Jellyfin: `/config`                                     | Server settings, users, library metadata, and application state.                                                                        |
| `jellyfin/cache/`                | Jellyfin: `/cache`                                      | Cache; preserve if useful, but distinguish it from irreplaceable configuration/media.                                                   |
| `shared_data/Movies/`            | Jellyfin: `/data/movies`                                | Movie library.                                                                                                                          |
| `shared_data/TV_Shows/`          | Jellyfin: `/data/tvshows`                               | TV library; capitalization matters.                                                                                                     |
| `shared_data/Books/`             | Jellyfin: `/data/books`                                 | Book library. These three media binds are currently writable, not `ro`.                                                                 |
| `shared_data/`                   | Samba: `/mnt/pangaea/shared_data`                       | Shared files, including the media subdirectories. Current share arguments configure guest access and writes; restrict network exposure. |
| `nebula/.env`                    | Nebula Sync: `EnvironmentFile`                          | Contains `PRIMARY` and `REPLICAS` endpoint/authentication settings. The directory is `nebula`, not `nebula-sync`.                       |
| `vmdata/`                        | VictoriaMetrics: `/storage`                             | Metrics database, with a configured three-year retention period.                                                                        |
| `vmagent/`                       | vmagent: `/var/lib/vmagent`                             | Persistent remote-write queue. Preserve queued data across recovery.                                                                    |

### Application configuration

These are the current non-Pangaea bind sources:

| Host file                                   | Service / container destination                                                                                      |
| ------------------------------------------- | -------------------------------------------------------------------------------------------------------------------- |
| `/etc/nixos/riko/config/alertmanager.yaml`  | Alertmanager: `/etc/alertmanager/alertmanager.yml` (`ro`)                                                            |
| `/etc/nixos/riko/config/ddclient.conf`      | ddclient: `/config/ddclient.conf` (`ro`)                                                                             |
| `/etc/nixos/riko/config/haproxy.cfg`        | HAProxy: `/usr/local/etc/haproxy/haproxy.cfg` (`ro`)                                                                 |
| `/etc/nixos/riko/config/scrape-config.yaml` | vmagent: `/scrape-config.yaml` (`ro`)                                                                                |
| `/etc/nixos/riko/config/alert-rules.yaml`   | vmalert: `/alert-rules.yaml` (`ro`)                                                                                  |
| `/etc/riko/certbot-deploy.sh`               | Certbot: `/certbot-deploy.sh` (`ro`), installed by Nix from [`scripts/certbot-deploy.sh`](scripts/certbot-deploy.sh) |

The checkout path is therefore part of the runtime contract. Moving it
requires updating the Quadlets. The module also installs selected app
configs under `/etc/riko/`, but the five application configuration binds
above currently use the checkout, not those installed copies.

*IMPORTANT*: Changes to directly mounted files are not transactional with a NixOS
generation. A Git pull or edit can affect running applications before a
rebuild, and file replacement can leave an existing bind on the old
inode. Validate configuration, rebuild when appropriate, then explicitly
restart affected services so they remount the intended files.

### Certificates

`certbot.timer` runs hourly with `Persistent=true`, so it may catch up
after downtime. It runs `certbot renew`, not initial issuance. Restore
the full existing lineage tree and review saved renewal options,
especially the credential path `/conf/porkbun.ini`.

On successful renewal the deploy hook stages a PEM in `/haproxy` and
atomically replaces `/haproxy/certs/<lineage-name>.pem`. It signals via
`/run/certbot/restart-haproxy`; systemd then requests a restart of a
running HAProxy. This can briefly interrupt traffic. `/run/certbot` is
an ephemeral, mode-0700 runtime directory, not a backup volume. No
container API socket is mounted.

```sh
systemctl status certbot.timer
systemctl list-timers --all certbot.timer
sudo journalctl -b -u certbot.service --no-pager
```

Test renewal changes against the CA staging environment before
production. If renewal succeeds but deployment fails, repair and deploy
the renewed bundle separately; the next renewal may not yet be due.

## Recover after OS-disk failure

This procedure assumes the RAID members and their data are intact and
only the separate OS disk is being replaced. Array corruption or a
member failure is a different recovery task: do not recreate or format
the array to make it mount.

### 1. Isolate storage and boot recovery media

Shut down, identify disks by recorded models/serials, disconnect all
five Pangaea members, and install the replacement OS disk. Boot an
x86-64 NixOS 26.11 minimal USB in UEFI mode with Secure Boot disabled.
See the [installation guide](https://wiki.nixos.org/wiki/NixOS_Installation_Guide)
and [manual](https://nixos.org/manual/nixos/stable/#sec-installation-manual)
for media preparation. Have console access and wired networking.

All commands until the first reboot below run in the **live installer**:

```sh
sudo -i
test -d /sys/firmware/efi/efivars
ip -br address
ip route
getent hosts cache.nixos.org
lsblk -o NAME,SIZE,MODEL,SERIAL,FSTYPE,UUID,MOUNTPOINTS
ls -l /dev/disk/by-id/
```

Stop if UEFI/networking checks fail. Set `OS_DISK` to the verified
whole replacement disk's stable path, replacing the placeholder:

```sh
OS_DISK=/dev/disk/by-id/REPLACE_WITH_REPLACEMENT_OS_DISK
lsblk -o NAME,SIZE,MODEL,SERIAL,FSTYPE,MOUNTPOINTS "$OS_DISK"
```

### 2. Partition and format only the replacement OS disk

**The following steps erase that disk. Verify it is the intended,
unmounted replacement and all RAID members are disconnected.**

```sh
fdisk "$OS_DISK"
```

Create GPT (`g`), partition 1 (`n`) with default start and size `+1G`,
set its type (`t`) to EFI System (GPT type `1`), then create partition
2 (`n`) using the remaining space. Review with `p`; only write with
`w` if correct, otherwise quit with `q`.

Verify the partition links before formatting:

```sh
ls -l "${OS_DISK}-part1" "${OS_DISK}-part2"
lsblk -o NAME,SIZE,MODEL,SERIAL,FSTYPE,MOUNTPOINTS "$OS_DISK"
```

Only after verifying:

```sh
mkfs.fat -F 32 -n EFI "${OS_DISK}-part1"
mkfs.ext4 -L ROOT "${OS_DISK}-part2"
mount "${OS_DISK}-part2" /mnt
mkdir -p /mnt/boot
mount "${OS_DISK}-part1" /mnt/boot
findmnt -R /mnt
nixos-generate-config --root /mnt
```

This matches the current unencrypted ext4/no-swap layout. Only the new
root and ESP should be mounted under `/mnt` during generation.

### 3. Restore the Git checkout and replace hardware identifiers

Enter a temporary shell providing Git if the installer lacks it:

```sh
nix --extra-experimental-features 'nix-command flakes' shell nixpkgs#git
git clone https://github.com/RichieSams/riko.git /mnt/etc/nixos/riko
cd /mnt/etc/nixos/riko
git checkout REPLACE_WITH_KNOWN_GOOD_COMMIT_OR_BRANCH
cp /mnt/etc/nixos/hardware-configuration.nix hosts/riko/hardware-configuration.nix
```

Use the recorded deployed revision, not an assumed default branch.
Restore any separately backed-up intended changes. Review the new
hardware module: it must use the replacement root/ESP UUIDs, not the
old committed OS UUIDs, and must not declare Pangaea or installer media.
Keep the detected hardware/initrd settings. Do not substitute the
generated top-level `/mnt/etc/nixos/configuration.nix` for the flake.
Keep `flake.lock`; do not update dependencies during disaster recovery.

In the checkout's existing
[`hosts/riko/configuration.nix`](hosts/riko/configuration.nix), temporarily
set **all** of these, replacing the existing values:

```nix
riko.pangaea.enable = false;
riko.services = [ ];
services.prometheus.exporters.node.enable = false;
services.prometheus.exporters.smartctl.enable = false;
```

This prevents application and renewal startup while storage is
disconnected. Leave optional exporters disabled until base access is
proven. Review the authorized public keys, then stage the new hardware
module so the Git-backed flake includes it:

```sh
git add hosts/riko/hardware-configuration.nix
git status --short
git --no-pager diff HEAD
```

### 4. Restore access and install the base OS

Restore `/mnt/var/lib/riko/dev-password-hash` from a protected backup
with owner `root:root` and mode `600`, or generate a new password hash:

```sh
install -d -m 0700 /mnt/var/lib/riko
(umask 077; mkpasswd -m yescrypt > /mnt/var/lib/riko/dev-password-hash)
grep -q '^\$y\$' /mnt/var/lib/riko/dev-password-hash
stat -c '%U:%G %a %n' /mnt/var/lib/riko/dev-password-hash
```

For a newly generated file, continue only if the hash check succeeds
and ownership/mode are correct. Do not put the hash in Git.
Install using the flake:

```sh
nixos-install --no-root-passwd --flake /mnt/etc/nixos/riko#riko
```

After successful installation, restore backed-up SSH host keys under
`/mnt/etc/ssh/` if retaining the old identity, preserving restrictive
private-key permissions. Otherwise expect new host keys: verify the
new fingerprints locally before updating client known-host records.

Reboot only after installation succeeds. Remove the USB and boot the
new OS disk, leaving RAID members disconnected.

### 5. Verify base access, then restore storage

Log in at the console as `dev`. Verify sudo, DHCP/DNS, key-only SSH
from another machine, and `systemctl --failed`. The repository now
lives at `/etc/nixos/riko`; no further copying is needed.

Shut down cleanly, reconnect the five RAID members, and boot again
with applications still disabled. Restore `riko.pangaea.enable = true;`
while keeping `riko.services = [ ];`. Build and switch:

```sh
sudo nixos-rebuild build --flake /etc/nixos/riko#riko
sudo nixos-rebuild switch --flake /etc/nixos/riko#riko
cat /proc/mdstat
sudo mdadm --detail --scan
findmnt --mountpoint /mnt/pangaea
```

Verify both UUIDs, all expected members, the filesystem, and its
contents before enabling writers. Reboot with services still disabled
to verify automatic assembly/mounting.

If assembly or mounting fails, stop and inspect before attempting any
repair. With mdadm available, `/proc/mdstat`, `mdadm --detail --scan`,
and `blkid -p /dev/mdX` (using the actual assembled device) distinguish
array identity from filesystem identity. Do not use `mdadm --create`,
`--force`, `--zero-superblock`, `mkfs`, or fsck repair options as routine
recovery steps. Do not assemble an already active array again merely
because its device name differs.

### 6. Restore applications and finalize recovery

Check every [required Pangaea path](#required-directories-files-and-container-mounts),
runtime secret, owner, and permission. If the array survived, use its
existing data rather than creating empty replacements. Restore data
from independent backups only where needed.

Restore the intended `riko.services` selection in stages. `vmagent`
requires VictoriaMetrics to be selected; `vmalert` requires both
VictoriaMetrics and Alertmanager. Check database health, dashboards,
queues, shared files, media playback/GPU access, and alert delivery.
Review certificate lineages and bundles before re-enabling `certbot`:
its persistent timer can run soon after activation.

Rebuild and switch after each selection change. Verify generated
services and actual application health. Restore optional exporters,
check firewall access, then reboot and verify the whole host.
Commit and push the replacement hardware configuration and final
settings; do not accidentally commit the temporary recovery settings
as the desired production configuration. Refresh the off-host recovery
inventory and backups.
