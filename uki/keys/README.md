Run `UKI_KEYS_GENERATE=1 bash uki/create-uki-keys.sh` once to create local
keys under `$XDG_DATA_HOME/niri-hardened/uki`, defaulting to
`~/.local/share/niri-hardened/uki`. Set `UKI_KEY_DIR` to choose a different
directory outside the checkout. Keep the original key pairs for updates.

For an existing installation, move the original `db` and `PCR` directories
to that location. Only public certificates and keys enter the build context.
