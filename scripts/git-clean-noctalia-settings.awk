# Git clean filter for dotfiles/noctalia/hosts/*/settings.toml (see .gitattributes):
# drops keys that change with daily use, so they never show up in git.
# After such a change `git status` can still list the file with an empty diff: git skips
# the filter when the file size changed. `git add` on the file clears that.
# shortcut: line-based, assumes Noctalia's one-key-per-line output; use a TOML parser if a multi-line value ever starts a line with "[".

# Hold table headers and blank lines until the table has a kept key, so emptied tables vanish too.
/^\[/ { section = $0; held = held $0 "\n"; next }
/^[ \t]*$/ { held = held "\n"; next }

# The ignored keys, one line each.
section == "[theme]" && /^mode[ \t]*=/ { next }

{ printf "%s", held; held = ""; print }
