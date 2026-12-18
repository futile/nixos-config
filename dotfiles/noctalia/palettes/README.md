# Noctalia custom palettes

Linked to `~/.config/noctalia/palettes` by `home-modules/noctalia.nix`. A host selects one
with `[theme] source = "custom"` and `custom_palette = "<file name without .json>"`.

## EldritchReadable.json

Copy of Noctalia's built-in Eldritch palette (`src/theme/builtin_palettes.cpp`, v5.8.0).
Only the light variant's terminal colours differ:

- `bright`: black to cyan keep their hue and saturation but are darkened to a contrast of
  4.5 against the light background `#f0f3f4`. Upstream leaves the dark-mode neons there
  (bright yellow `#fff952` has contrast 1.0).
- `cursor`: the light-mode normal green `#1a9960` instead of neon `#38ff9f`.

Noctalia does not watch palette files. After an edit run `noctalia msg config-reload`.
