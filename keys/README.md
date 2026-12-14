# Release keys

OpenLSC has two keys. They protect different things and are kept apart: a leak of one cannot sign what the other
protects.

| Key | Signs | Checked by | Public half |
|---|---|---|---|
| **Kit key** | the `SHA256SUMS` of a kit (OpenLSC's own files, built centrally) | `kit/verify_kit.sh` on the owner's PC | `allowed_signers` |
| **Image key** | a flash image (the AKSG trailer) | `openlsc-verify` on the camera, before a network update writes flash | `release-ed25519.pub` (the maintainer's own cameras only) |

Owners always build their image from their own stock APP, so a central key cannot sign the images they flash. The
project signs only the kit, and the owner checks it before building. No image key is put in an image unless its
builder gives one (`--ota-pub FILE`): each owner uses their own key pair
([build, section 10](../docs/manual/build.md#10-sign-the-image)), and an image without one refuses every network update.

## Kit key (`allowed_signers`)

`allowed_signers` is an `ssh-keygen` allowed-signers file: principal `openlsc-release`,
`namespaces="openlsc-release"`. `kit/verify_kit.sh` uses it when no `--allowed-signers FILE` is given. Its first line is
the kit key in use. The second line is a standby key, which replaces the main key if that key is lost or leaked.

This file is only worth what your copy of the repository is worth. Print the fingerprints of your copy:

    grep -v '^#' keys/allowed_signers | cut -d' ' -f3- | ssh-keygen -l -f -

and compare them with these, read from a second place (this page on the project's site, not in your copy):

    256 SHA256:GjcMBWlkc/JN80YrfLp81AfkNdBm2U4xROULI5xWHS0 openlsc-release (ED25519)
    256 SHA256:6r/HShvtigAlly6/0RvI4iHTa7v12wyKnY6X2/es4vs openlsc-release-standby (ED25519)

Today the fingerprints are published only in this repository (here and in the main README), and no kit has been
signed yet. Publishing them in a second place that the repository's host does not control is part of the first
release ([roadmap](../specs/roadmap.md)).

Rules for the secret halves, which the key owner keeps:

- The kit key is on a FIDO2 token (`ed25519-sk`, a touch per signature) or in a passphrase-protected file. Default
  path: `~/.config/openlsc/kit-signing` (mode 0600).
- The standby key is passphrase-protected and stored offline, not on the PC that holds the kit key: one stolen PC must
  not leak both.
- Neither is ever in this repository, in a kit or on a build host.

Generate (once, by the key owner; the standby key in the same way, then moved offline):

    ssh-keygen -t ed25519-sk -C openlsc-release -f ~/.config/openlsc/kit-signing   # or -t ed25519
    printf 'openlsc-release namespaces="openlsc-release" %s\n' "$(cut -d' ' -f1,2 ~/.config/openlsc/kit-signing.pub)"

The `ssh-keygen` of macOS cannot make an `ed25519-sk` key (`No FIDO SecurityKeyProvider specified`): use the one of
Homebrew's `openssh`, or `-t ed25519` with a passphrase. `ssh-keygen -p -f FILE` sets or changes the passphrase of a
key file; its public half stays the same.

Sign a kit after `kit/make_kit.sh`: `tools/release/sign_kit.sh [dist/kit]`. It writes `SHA256SUMS.sig`, then
verifies the kit against this file and removes the signature if the check fails.

**Changing the kit key:** add the new key's line, sign new kits with it, and remove the old line once no kit that
matters needs it. A leaked key is removed at once, and the standby key takes over. Kits signed only by a removed key
no longer verify.

## Image key (`release-ed25519.pub`)

`release-ed25519.pub` is the public half of the maintainer's image key: 64 hex digits (ed25519, RFC 8032). It is in an
image only when the build is given `--ota-pub keys/release-ed25519.pub` (the maintainer's own cameras), as
`/usr/local/openlsc/keys/release.pub` (indoor) or `/etc/openlsc/release.pub` (solar), and checked by `openlsc-verify`
before an OTA writes flash. It is never in a kit or in an image built for someone else. A
`release-ed25519.next.pub` may sit next to it during a key change (`--ota-next-pub`); such images carry both.

The secret half is **never** in this repository, in a kit or on a build host. The key owner keeps it in the macOS
Keychain (item `openlsc-release-ed25519`) or in `~/.config/openlsc/release-ed25519.key` (mode 0600), with an
encrypted backup off the machine. If it is lost, a camera can still be updated from a card
(`installer/make-card.sh update`) or over UART. A key kept under the Akam names (Keychain item
`akam-release-ed25519`, `~/.config/akam/release-ed25519.key`) is still found by `tools/release/sign_image.sh`.

Generate (once, by the key owner):

    make -C firmware/verify host
    firmware/verify/openlsc-sign keygen ~/.config/openlsc/release-ed25519.key keys/release-ed25519.pub

Sign an image: `tools/release/sign_image.sh --board av130|av100 --version V --counter N IMAGE`.
The trailer format is in `firmware/verify/trailer.h`.
