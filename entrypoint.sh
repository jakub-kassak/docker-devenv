#!/bin/bash
set -e

DOTFILES="/dotfiles"

# ── Submodules (omz plugins + powerlevel10k) ──────────────────────────────────
if [ -d "$DOTFILES/.git" ] && command -v git >/dev/null 2>&1; then
    git -C "$DOTFILES" submodule update --init --recursive --quiet 2>/dev/null || true
fi

# ── stow all packages ─────────────────────────────────────────────────────────
# zsh      → ~/.zshrc, ~/.p10k.zsh
# nvim     → ~/.config/nvim/
# oh-my-zsh → ~/.oh-my-zsh/custom/  (framework pre-installed, custom/ deleted in image)
# zellij   → ~/.config/zellij/config.kdl
for pkg in zsh nvim oh-my-zsh zellij lazygit; do
    if [ -d "$DOTFILES/$pkg" ]; then
        stow --dir="$DOTFILES" --target="$HOME" --restow "$pkg" 2>/dev/null || true
    fi
done

# ── zsh history (named volume is a dir; history file lives inside) ────────────
if [ -d "$HOME/.zsh_history_dir" ]; then
    touch "$HOME/.zsh_history_dir/.zsh_history" 2>/dev/null || true
    ln -sf "$HOME/.zsh_history_dir/.zsh_history" "$HOME/.zsh_history" 2>/dev/null || true
fi

# ── nvim plugins (vim.pack, first run only) ───────────────────────────────────
NVIM_PACK_DIR="$HOME/.local/share/nvim/site/pack/core/opt"
if [ ! -d "$NVIM_PACK_DIR" ] || [ -z "$(ls -A "$NVIM_PACK_DIR" 2>/dev/null)" ]; then
    echo "Installing nvim plugins (first run, ~30s)..."
    timeout 120 nvim --headless +'lua vim.pack.update(); vim.cmd("qa!")' 2>/dev/null || true
    echo "Compiling treesitter parsers..."
    timeout 120 nvim --headless +'TSUpdate' +'sleep 60' +'qa!' 2>/dev/null || true
fi

# ── SSH (macOS config has UseKeychain/AddKeysToAgent which Linux rejects) ─────
if [ -d "$HOME/.ssh_host" ]; then
    mkdir -p "$HOME/.ssh"
    chmod 700 "$HOME/.ssh"
    # Symlink all key files
    for f in "$HOME/.ssh_host"/*; do
        fname=$(basename "$f")
        [ "$fname" = "config" ] && continue
        ln -sf "$f" "$HOME/.ssh/$fname" 2>/dev/null || true
    done
    # Strip macOS-only options from config
    if [ -f "$HOME/.ssh_host/config" ]; then
        grep -Ev '^\s*(UseKeychain|AddKeysToAgent)' "$HOME/.ssh_host/config" \
            > "$HOME/.ssh/config"
        chmod 600 "$HOME/.ssh/config"
    fi
fi

exec "$@"
