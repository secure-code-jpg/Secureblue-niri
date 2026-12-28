# niri-main-hardened

Unofficial BlueBuild image. Secureblue's securecore hardening, a Niri session instead of GNOME or KDE, Intel graphics only.

The bootable artifact is a signed Unified Kernel Image. Install:

`ghcr.io/secure-code-jpg/niri-main-hardened:uki`

(`:latest-uki` is the same image.) Do not install `:latest`. That tag still has a separate vmlinuz and is only the input to the seal.

From a Fedora CoreOS live system, `sudo bash uki/install.sh` pulls the `:uki` tag, checks the cosign signature, and writes it with systemd-boot. It stops if `/boot/EFI/Linux` has no `.efi`. Put `cosign.pub` at the repo root before running it. The GHCR owner is `secure-code-jpg`.

UEFI only. The UKI and systemd-boot are signed with this image's db key. Enroll `uki/keys/db/db.der` while firmware is in setup mode. This image does not use secureblue's Platform Key and does not trust the Microsoft third-party CA by itself.

## What is inside the UKI

`systemd-ukify` packs the secureblue kernel, a composefs initramfs, and the command line into one signed EFI binary. The command line includes the composefs digest and the Intel-only module blacklist, so Nouveau and NVIDIA cannot be loaded without replacing the signed UKI.

## Secrets

| Secret | Use |
| --- | --- |
| `SIGNING_SECRET` | cosign key for the container image |
| `COSIGN_PASSWORD` | password for that key, if it is encrypted |
| `UKI_DB_KEY` | Secure Boot db private key (PEM) |
| `UKI_DB_CRT` | Secure Boot db certificate (PEM) |
| `UKI_PCR_KEY` | PCR policy private key (PEM) |

First local keypair, not for CI: `UKI_KEYS_GENERATE=1 bash uki/create-uki-keys.sh`

The public container key (`cosign.pub`) belongs in the repo. The private keys do not.
