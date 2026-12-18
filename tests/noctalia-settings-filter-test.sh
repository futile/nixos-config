#!/usr/bin/env bash
# The git clean filter drops [theme] mode and nothing else.
set -euo pipefail
filter="$(dirname "$0")/../scripts/git-clean-noctalia-settings.awk"

check() {
  local got
  got=$(printf '%b' "$1" | awk -f "$filter"; echo .)
  [[ $got == "$(printf '%b' "$2"; echo .)" ]] || { echo "FAIL: $3"; printf '%s\n' "$got"; exit 1; }
}

check 'config_version = 20\n\n[theme]\nmode = "light"' 'config_version = 20\n' 'mode only: table vanishes'
check 'config_version = 20\n' 'config_version = 20\n' 'no theme table: unchanged'
check 'a = 1\n\n[theme]\nmode = "dark"\nsource = "custom"\n\n[bar.main]\nmode = "x"\n' \
  'a = 1\n\n[theme]\nsource = "custom"\n\n[bar.main]\nmode = "x"\n' 'other keys and other tables stay'
echo ok
