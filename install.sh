#!/usr/bin/env bash
set -euo pipefail

repo_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
dotfiles="$repo_dir/dotfiles"
stamp=$(date +%Y%m%d-%H%M%S)
backup_dir="$HOME/.dotfiles-backup/dynamic-island-$stamp"

[ -f /etc/arch-release ] || { echo "This installer supports Arch Linux and CachyOS only." >&2; exit 1; }
[ "$(id -u)" -ne 0 ] || { echo "Run this script as your regular user, not root." >&2; exit 1; }

read -r -p "This replaces Hyprland, Kitty, Quickshell, Cava, Fastfetch, and script configs. Continue? [y/N] " answer
[[ "$answer" =~ ^[Yy]$ ]] || exit 0

sudo pacman -Syu --needed --noconfirm \
    base-devel git hyprland hyprlock kitty awww python-pywal cava playerctl \
    pipewire wireplumber bluez bluez-utils networkmanager imagemagick libnotify \
    grim slurp wl-clipboard fastfetch jq curl xdg-desktop-portal-hyprland \
    ttf-jetbrains-mono-nerd

if ! command -v yay >/dev/null; then
    build_dir=$(mktemp -d)
    trap 'rm -rf "$build_dir"' EXIT
    git clone https://aur.archlinux.org/yay-bin.git "$build_dir/yay-bin"
    (cd "$build_dir/yay-bin" && makepkg -si --noconfirm)
fi
yay -S --needed --noconfirm quickshell-git dynamic-glacier-git

backup() {
    local path="$1"
    [ -e "$path" ] || return
    mkdir -p "$backup_dir$(dirname "${path#$HOME}")"
    mv "$path" "$backup_dir${path#$HOME}"
}

backup "$HOME/.config/hypr"
backup "$HOME/.config/kitty"
backup "$HOME/.config/quickshell"
backup "$HOME/.config/cava"
backup "$HOME/.config/fastfetch"
backup "$HOME/.config/scripts"
backup "$HOME/wallpapers"

mkdir -p "$HOME/.config" "$HOME/.local/bin" "$HOME/wallpapers"
cp -a "$dotfiles/.config/." "$HOME/.config/"
install -Dm755 "$dotfiles/.local/bin/start-quickshell.sh" "$HOME/.local/bin/start-quickshell.sh"
find "$HOME/.config/scripts" -type f -exec chmod +x {} +

cp -a "$repo_dir/wallpapers/." "$HOME/wallpapers/"
ln -sfn "$HOME/wallpapers/default.png" "$HOME/wallpapers/current"
magick "$HOME/wallpapers/default.png" -resize 1920x -blur 0x8 -quality 85 "$HOME/wallpapers/.current-blurred.jpg"
wal -i "$HOME/wallpapers/default.png" -n -q
sed -i "s|/home/alves|$HOME|g" "$HOME/.config/fastfetch/config.jsonc"

sudo systemctl enable --now NetworkManager.service bluetooth.service
systemctl --user disable --now swaync.service 2>/dev/null || true

echo
echo "Installed. Log out and choose Hyprland, or run: Hyprland"
echo "Backups: $backup_dir"
