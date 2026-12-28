#!/bin/sh
# Adds TTS Mod Vault to the application menu of the current user.
set -eu

app_dir=$(cd "$(dirname "$0")" && pwd)
menu_dir="${XDG_DATA_HOME:-$HOME/.local/share}/applications"

# These characters have a special meaning in menu entries
case "$app_dir" in
  *[\"\`\$\\%]*)
    echo "Move the app to a folder without \" \` \$ \\ or % in its path first" >&2
    exit 1
    ;;
esac

mkdir -p "$menu_dir"
while IFS= read -r line; do
  case "$line" in
    Exec=*) printf 'Exec="%s/tts_mod_vault"\n' "$app_dir" ;;
    Icon=*) printf 'Icon=%s/data/flutter_assets/assets/icon/tts_mod_vault_icon.png\n' "$app_dir" ;;
    *) printf '%s\n' "$line" ;;
  esac
done < "$app_dir/tts-mod-vault.desktop" > "$menu_dir/tts-mod-vault.desktop"

echo "Added $menu_dir/tts-mod-vault.desktop"
