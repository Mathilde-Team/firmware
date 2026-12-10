#!/usr/bin/env bash
# Sign a release kit: tools/release/sign_kit.sh [--allow-test-kit] [DIR]
#
# Signs DIR/SHA256SUMS (default dist/kit, as make_kit.sh writes it) with the project's kit key,
# writing DIR/SHA256SUMS.sig (ssh-keygen -Y sign, namespace openlsc-release). Every tarball listed in
# SHA256SUMS is then checked with kit/verify_kit.sh against keys/allowed_signers; when a check
# fails the signature is removed. An existing SHA256SUMS.sig is never overwritten.
#
# The secret key never enters the repository, a kit or a build host (keys/README.md):
#   OPENLSC_KIT_KEY      the key to sign with (default ~/.config/openlsc/kit-signing). A FIDO2
#                        key (ed25519-sk) is its key handle file and asks for a touch. For a key held
#                        in ssh-agent, give its .pub file.
#   OPENLSC_KIT_ALLOWED  trust file to check against (default keys/allowed_signers; tests only)
# --allow-test-kit: sign a kit_grade=test kit (development and tests only; never a release).
set -euo pipefail
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
die() { echo "sign_kit: $*" >&2; exit 1; }

ALLOW_TEST=0 DIR=''
while [ $# -gt 0 ]; do
    case $1 in
        --allow-test-kit) ALLOW_TEST=1; shift ;;
        -*) die "unknown option $1" ;;
        *) [ -z "$DIR" ] || die "usage: sign_kit.sh [--allow-test-kit] [DIR]"; DIR=$1; shift ;;
    esac
done
DIR=${DIR:-$ROOT/dist/kit}
SUMS=$DIR/SHA256SUMS
KEY=${OPENLSC_KIT_KEY:-$HOME/.config/openlsc/kit-signing}
ALLOWED=${OPENLSC_KIT_ALLOWED:-$ROOT/keys/allowed_signers}

command -v ssh-keygen >/dev/null || die "ssh-keygen not found"
[ -s "$SUMS" ] || die "$SUMS missing (build the kit first: kit/make_kit.sh)"
[ ! -e "$SUMS.sig" ] || die "$SUMS.sig exists already: remove it first if you mean to sign again"
[ -f "$ALLOWED" ] || die "$ALLOWED missing: the kit public key must be committed before signing"
[ -f "$KEY" ] || die "signing key $KEY not found (set OPENLSC_KIT_KEY)"
case $KEY in
    *.pub) ;;
    *) case $(stat -c %a "$KEY" 2>/dev/null || stat -f %Lp "$KEY") in
        600 | 400) ;;
        *) die "$KEY is readable by group or others: chmod 600 it" ;;
    esac ;;
esac
TARBALLS=$(awk '{ n = $2; sub(/^\*/, "", n); print n }' "$SUMS")
[ -n "$TARBALLS" ] || die "$SUMS lists no file"
for t in $TARBALLS; do
    case $t in openlsc-kit-*.tar.xz) ;; *) die "$SUMS lists $t, which is not a kit tarball" ;; esac
    [ -f "$DIR/$t" ] || die "$DIR/$t (listed in SHA256SUMS) not found"
done

ssh-keygen -Y sign -f "$KEY" -n openlsc-release "$SUMS" >/dev/null || { rm -f "$SUMS.sig"; die "signing failed"; }
VARGS=(--allowed-signers "$ALLOWED")
[ "$ALLOW_TEST" = 0 ] || VARGS+=(--allow-test-kit)
for t in $TARBALLS; do
    if ! bash "$ROOT/kit/verify_kit.sh" "${VARGS[@]}" "$DIR/$t"; then
        rm -f "$SUMS.sig"
        die "$t does not verify with the new signature against $ALLOWED; signature removed"
    fi
done
echo "signed: $SUMS.sig"
