# Install Niri Hardened

This unofficial image runs a Wayland-only Niri session on secureblue's securecore base for Intel graphics.

Use the signed Unified Kernel Image (UKI) release at `ghcr.io/secure-code-jpg/niri-main-hardened:uki`.

**Never install or rebase onto `:latest`.** It contains the intermediate userspace build. The workflow promotes a sealed image to `:uki` only after signing and verifying it.

## Requirements

- UEFI firmware and Intel graphics
- At least 4 GB of RAM and a disk of at least 32 GB that you can erase
- A USB stick, internet access throughout installation and enough temporary space for the compressed image plus one extracted UKI

## 1. Prepare the live USB

1. Download the [Fedora CoreOS stable bare-metal ISO](https://fedoraproject.org/coreos/download/?stream=stable#baremetal) and write it to the USB stick.
2. Back up your data and firmware keys. Make sure you can restore the original keys and unlock any other encrypted operating systems before changing Secure Boot settings.
3. Use firmware setup mode or temporarily disable Secure Boot for the first boot. The image uses its own signing certificate.
4. Boot the live USB. Disconnect any USB devices you do not want to trust at first boot.

## 2. Connect to the network

Use Ethernet or ask NetworkManager to prompt for the Wi-Fi password.

```bash
nmcli --ask device wifi connect "WIFI-NAME"
```

The live keyboard defaults to US. For a UK layout, run `sudo loadkeys gb`. Choose a LUKS passphrase you can also enter with the keyboard layout at boot.

## 3. Download the installer

```bash
git clone --depth 1 https://github.com/secure-code-jpg/Secureblue-niri
cd Secureblue-niri
```

The installer trusts the checkout's `cosign.pub`. Verify the checkout and public key through a trusted channel before running the installer as root.

## 4. Install

```bash
sudo bash uki/install.sh
```

Before disk selection, the installer verifies the image signature and digest. It reads the final image layer and asks `bootctl` to identify the UKI. This distinguishes the sealed payload from a signed userspace build. Firmware checks the Secure Boot signature once you enroll the certificate and enable enforcement.

The compressed download stays in `/var/tmp` until it is imported into Podman. If space is tight, use separate scratch storage outside `/mnt` and the disk you will erase.

```bash
sudo PREFLIGHT_TMPDIR=/path/to/scratch bash uki/install.sh
```

| Prompt | What to enter |
| --- | --- |
| GHCR owner | `secure-code-jpg` |
| Disk | The whole device, such as `/dev/nvme0n1`. Check the size, model and mount points. |
| Username | An unused account name. This account joins `wheel` for `run0`. |
| Login password | Choose and confirm a unique password. |
| Disk encryption | Press Enter for LUKS and choose a separate passphrase. Only `n` or `N` skips encryption. |
| Erase all data | Verify the device one last time. Only `y` or `Y` proceeds. |

**Erasure is irreversible.** The installer checks the staged image signature again when importing it. Keep the network connected because `bootc` still fetches the pinned registry digest. A network or storage failure after erasure can interrupt installation. Once installation finishes, press Enter to reboot and remove the USB stick.

## 5. Log in

Use the username and login password you chose. Changing the installer only affects fresh installs. If you installed an older version with the shared password, run `passwd` immediately.

| Shortcut | Action |
| --- | --- |
| Super+T | Open Alacritty |
| Super+D | Open Fuzzel |
| Super+Alt+L | Lock the screen |

The default session locks after two minutes of inactivity and before suspend. The monitors turn off after three minutes of inactivity.

## 6. Enable Secure Boot

The image's public certificate is at `/usr/share/niri-hardened/uki/keys/db.der`. Verify it against the publisher's trusted certificate before enrollment. Enroll it in the firmware db, configure a Platform Key you control and turn Secure Boot enforcement on.

## Automatic updates

On an unmetered connection, `bootc-upgrade.timer` checks about one hour after boot, eight hours after each run and at 04:00 local time, with up to ten minutes of jitter. Updates are staged in the background. Reboot when convenient to use them. A pending update or rollback is left alone.

The updater follows `ghcr.io/secure-code-jpg/niri-main-hardened:uki`. It verifies signed SLSA Level 3 provenance for the exact digest from this repository's `main` build. Then `bootc` stages that digest with the container signature policy enforced. The deployment can show an `@sha256:…` reference after updating. Use the service for manual checks so that the same verification runs every time.

```bash
systemctl list-timers bootc-upgrade.timer
run0 systemctl start bootc-upgrade.service
bootc status
```

For details, run `run0 journalctl -u bootc-upgrade.service -n 40`. If an older installation reports an unknown image reference from secureblue's verifier, use a trusted checkout of this repository to run `run0 bash files/system/usr/libexec/niri-hardened/upgrade.sh` once, then reboot into the new deployment. Keep the original image signing key and signature policy in place. Do not rerun the disk installer for an upgrade.

## Security and session defaults

| Component | Configuration |
| --- | --- |
| Secrets | oo7 provides the secret portal. |
| Session | Niri, greetd and Alacritty run alongside Waybar, Fuzzel, Mako, swayidle and swaylock. |
| Graphics | NVIDIA and Nouveau are blocked. Fedora requires `xwayland-satellite` as a Niri dependency. The default Niri config disables it. |
| CPU | The signed UKI includes `nosmt=force` and disables 32-bit emulation. |
| USB | The initial USBGuard policy allows connected devices. Use `run0 usbguard list-devices` and `run0 usbguard allow-device ID` for new devices. If policy generation fails, USBGuard stays stopped. |
| Bluetooth and FireWire | The image blocks the kernel modules. |
| SSH, printing, mDNS and location | The recipe leaves service availability to the base image and installed packages. |
| Core dumps | Disabled. |

## Publishing the image

The [bluebuild workflow](https://github.com/secure-code-jpg/Secureblue-niri/actions/workflows/build.yml) runs on changes to `main`, daily at 08:17 UTC and on manual dispatch. Pull request builds receive no signing key. The sealing job verifies the userspace digest from that run, signs the UKI and systemd-boot, then signs and verifies the image digest with Cosign. A separate job attests the sealed image. Publication runs the same provenance verifier as the PC before moving `:uki`. Never install the intermediate `:latest-uki` tag.

Configure these GitHub Actions secrets once and keep the signing keys stable across updates.

| Secret | Value |
| --- | --- |
| `SIGNING_SECRET` | Cosign private key matching `cosign.pub` |
| `COSIGN_PASSWORD` | Cosign key password if needed |
| `UKI_DB_KEY` | Secure Boot db private key |
| `UKI_DB_CRT` | Secure Boot db certificate in PEM format |
| `UKI_PCR_KEY` | PCR policy private key |

For a first local keypair only, run `UKI_KEYS_GENERATE=1 bash uki/create-uki-keys.sh`. See [key storage](uki/keys/README.md) for the directory and migration instructions. Commit only the public `cosign.pub` at the repository root.
