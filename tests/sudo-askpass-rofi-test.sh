#!/usr/bin/env bash
# The askpass passes the escaped prompt and the parent sudo command line to rofi.
set -euo pipefail
askpass="$(cd "$(dirname "$0")/.." && pwd)/bin/sudo-askpass-rofi"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
printf '#!/bin/sh\nprintf "%%s\\n" "$@" > "%s/args"\necho secret\n' "$tmp" >"$tmp/rofi"
chmod +x "$tmp/rofi"
export SUDO_ASKPASS_ROFI_CMD="$tmp/rofi"

# Parent named like sudo; the trailing `true` keeps bash from exec'ing the askpass directly.
out=$(bash -c 'exec -a /run/wrappers/bin/sudo bash -c "\"\$0\" \"\$1\"; true" "$0" "$1"' "$askpass" 'Update <a> & b: ')
[[ $out == secret ]] || { echo "FAIL: password not passed through: $out"; exit 1; }
grep -qxF '<b>Update &lt;a&gt; &amp; b</b>' "$tmp/args" || { echo "FAIL: prompt"; cat "$tmp/args"; exit 1; }
grep -q '^<tt>sudo -c ' "$tmp/args" || { echo "FAIL: command line"; cat "$tmp/args"; exit 1; }
grep -qxF -- '-password' "$tmp/args" || { echo "FAIL: input not masked"; exit 1; }

# Any other parent: no command line shown.
"$askpass" 'Plain' >/dev/null
! grep -q '<tt>' "$tmp/args" || { echo "FAIL: command shown for a non-sudo parent"; exit 1; }
echo ok
