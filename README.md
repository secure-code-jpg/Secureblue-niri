# Install Niri Hardened

Unofficial image. Not secureblue. It keeps secureblue's hardening and boots Niri instead of GNOME or KDE. Intel graphics only.

The thing you install is one signed boot file:

`ghcr.io/secure-code-jpg/niri-main-hardened:uki`

`:latest-uki` is the same image. Do not install `:latest`. That tag is unfinished and will not boot.

## You need

- A PC that boots with UEFI. BIOS-only machines will not work.
- Intel graphics. NVIDIA is blocked.
- A disk of at least 32 GB that you can erase.
- At least 4 GB of RAM.
- A USB stick.
- Internet during the install.

## 1. Make a live USB

1. Download the Fedora CoreOS bare-metal ISO, stable stream: [fedoraproject.org/coreos/download](https://fedoraproject.org/coreos/download/?stream=stable#baremetal).
2. Write that ISO to the USB stick.
3. In firmware setup, put Secure Boot in setup mode (delete the Platform Key). If you cannot find that, turn Secure Boot off for now.
4. Boot the USB.

## 2. Get on the network

A network cable is enough. For Wi-Fi:

```bash
nmcli device wifi connect "WIFI-NAME" password "WIFI-PASSWORD"
```

The live keyboard is US. For another layout, for example UK:

```bash
sudo loadkeys gb
```

## 3. Download the installer

```bash
git clone --depth 1 https://github.com/secure-code-jpg/Secureblue-niri
cd Secureblue-niri
```

The folder must contain `cosign.pub`. The installer stops if that file is missing. It is the public key that proves the download is this image, and it is added when the first signed build is published. If it is not there, the image is not ready to install yet.

## 4. Run the installer

```bash
sudo bash uki/install.sh
```

| It asks | You type |
| --- | --- |
| GHCR owner | `secure-code-jpg` |
| Disk | The disk to erase, such as `/dev/nvme0n1` or `/dev/sda`. Read the list it prints. The wrong disk is wiped. |
| Wipe the disk? | `y` |
| Disk encryption? | `Y` unless you do not want it. Remember this passphrase. It is not your login password. |
| Username | A normal name. Not `root`. |

Before asking for a disk, the installer downloads a temporary compressed copy of the image and verifies it with the configured signature policy. A missing or rejected image stops the installer before disk erasure. This needs temporary space for the compressed image in `/var/tmp` on the live system. If there is insufficient space, mount separate scratch storage (not the disk you intend to erase) and run, for example, `sudo PREFLIGHT_TMPDIR=/path/to/scratch bash uki/install.sh`. The temporary copy is removed before disk selection.

After confirmation it downloads the same verified digest into the target's storage and installs it; a later network or disk failure can still interrupt installation. It stops if the EFI partition has no `.efi` file. When it says it is finished, press Enter to reboot and unplug the USB stick.

## 5. Log in

- Username: the name you chose
- Password: `niri`

A terminal opens and asks you to change that password. It comes back every login until `passwd` succeeds.

You are then in Niri.

- Super+T opens a terminal
- Super+D opens the app launcher
- Super+Alt+L locks the screen

The screen locks after 2 minutes. The monitors turn off after 3.

## 6. Secure Boot, after the first login

The boot file is signed with this image's own key. Not Microsoft's. Not secureblue's.

Leave the firmware in setup mode until you have logged in once. The certificate to enroll is:

`/usr/share/niri-hardened/uki/keys/db.der`

Enroll that certificate in the firmware db, and set a Platform Key you control, before you turn Secure Boot enforcement on.

## What is turned off

This is still not secureblue. The extra lock-down on top of their securecore image:

| What | Setting |
| --- | --- |
| Secrets | oo7 (Rust), not gnome-keyring |
| Session | niri, greetd, and alacritty are Rust. Waybar, fuzzel, mako, and swaylock stay, because Fedora does not ship a Rust build of them. Nothing is installed from crates.io. |
| Graphics | Intel only. NVIDIA, Nouveau, and Xwayland are absent. |
| SMT | Off. `nosmt=force` is inside the signed UKI, not a switch you can leave off. |
| 32-bit | Off. Steam and other 32-bit programs will not run. |
| USB | Devices plugged in at first boot are allowed. A new device is blocked until you allow it: `run0 usbguard list-devices` then `run0 usbguard allow-device ID`. If the policy step fails, USBGuard does not start, so the keyboard is not locked out. |
| Bluetooth, printing, mDNS, location | Masked, and Bluetooth is also blacklisted. |
| SSH | Masked. To turn it on: `run0 systemctl unmask --now sshd`. |
| Core dumps | Not stored. |

## Do not

- Switch or rebase to `:latest`.
- Expect NVIDIA or X11 apps. Xwayland is off.
- Treat this as an official secureblue image.

## Publishing the image

Only if you are building it, not installing it.

Add these GitHub Actions secrets once. Do not make a new Secure Boot key on every build.

| Secret | Use |
| --- | --- |
| `SIGNING_SECRET` | cosign private key |
| `COSIGN_PASSWORD` | password for that key, if it is encrypted |
| `UKI_DB_KEY` | Secure Boot db private key |
| `UKI_DB_CRT` | Secure Boot db certificate |
| `UKI_PCR_KEY` | PCR policy private key |

First local keypair, not for CI:

```bash
UKI_KEYS_GENERATE=1 bash uki/create-uki-keys.sh
```

Commit `cosign.pub` at the repo root. Do not commit the private keys.
