FROM ubuntu:24.04

ENV DEBIAN_FRONTEND=noninteractive
ENV LANG=en_US.UTF-8
ENV LC_ALL=en_US.UTF-8

# Base tools (neovim installed separately from GitHub — apt only has 0.9.5)
RUN apt-get update && apt-get install -y \
        zsh stow git curl wget unzip \
        build-essential ca-certificates gnupg \
        ripgrep fd-find \
        locales sudo \
        python3-pip python3-venv \
    && locale-gen en_US.UTF-8 \
    && ln -sf /usr/bin/fdfind /usr/local/bin/fd \
    && rm -rf /var/lib/apt/lists/*

# fzf from GitHub — Ubuntu apt 0.44 lacks zsh shell integration (key-bindings.zsh)
ARG FZF_VERSION=0.55.0
RUN ARCH=$(uname -m) \
    && FZF_ARCH=$([ "$ARCH" = "aarch64" ] && echo "arm64" || echo "amd64") \
    && curl -fsSL "https://github.com/junegunn/fzf/releases/download/v${FZF_VERSION}/fzf-${FZF_VERSION}-linux_${FZF_ARCH}.tar.gz" \
    | tar -xz -C /usr/local/bin \
    && mkdir -p /usr/share/doc/fzf/examples \
    && fzf --zsh > /usr/share/doc/fzf/examples/key-bindings.zsh \
    && fzf --zsh > /usr/share/doc/fzf/examples/completion.zsh \
    && fzf --bash > /usr/share/doc/fzf/examples/key-bindings.bash

# pynvim — neovim Python provider (pip for latest version; --break-system-packages ok in container)
RUN pip3 install --break-system-packages pynvim

# Neovim latest stable (0.11+ required for vim.pack + vim.ui.clipboard.osc52)
RUN ARCH=$(uname -m) \
    && NV_ARCH=$([ "$ARCH" = "aarch64" ] && echo "arm64" || echo "x86_64") \
    && curl -fsSL "https://github.com/neovim/neovim/releases/latest/download/nvim-linux-${NV_ARCH}.tar.gz" \
    | tar -xz -C /opt \
    && ln -sf /opt/nvim-linux-${NV_ARCH}/bin/nvim /usr/local/bin/nvim

# Node.js 22 (claude-code + opencode)
RUN curl -fsSL https://deb.nodesource.com/setup_22.x | bash - \
    && apt-get install -y nodejs \
    && rm -rf /var/lib/apt/lists/*

# Docker CLI only (daemon runs on host)
RUN curl -fsSL https://download.docker.com/linux/ubuntu/gpg \
        | gpg --dearmor -o /etc/apt/keyrings/docker.gpg \
    && echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] \
        https://download.docker.com/linux/ubuntu noble stable" \
        > /etc/apt/sources.list.d/docker.list \
    && apt-get update && apt-get install -y docker-ce-cli \
    && rm -rf /var/lib/apt/lists/*

# difftastic — built from source to apply tree-sitter-haskell aarch64 heap-corruption fix
# (PR https://github.com/tree-sitter/tree-sitter-haskell/pull/157, not yet released)
# RUSTUP_TOOLCHAIN=stable overrides difftastic's rust-toolchain.toml pin (1.85.0):
# the [patch] below forces a fresh dependency resolution, which now picks
# globset 0.4.20 — that needs rustc >= 1.88, so the pinned toolchain fails.
ARG DIFFT_VERSION=0.69.0
RUN curl -fsSL https://sh.rustup.rs | sh -s -- -y --profile minimal --no-modify-path \
    && . /root/.cargo/env \
    && curl -fsSL "https://github.com/Wilfred/difftastic/archive/refs/tags/${DIFFT_VERSION}.tar.gz" \
         | tar -xz -C /tmp \
    && cd /tmp/difftastic-${DIFFT_VERSION} \
    && printf '\n[patch.crates-io]\ntree-sitter-haskell = { git = "https://github.com/rynewang/tree-sitter-haskell.git", branch = "fix-array-strict-aliasing" }\n' >> Cargo.toml \
    && RUSTUP_TOOLCHAIN=stable cargo install --path . --root /usr/local \
    && rm -rf /tmp/difftastic-* /root/.cargo/registry /root/.rustup

# zellij (arch-aware)
ARG ZELLIJ_VERSION=0.44.3
RUN ARCH=$(uname -m) \
    && curl -fsSL "https://github.com/zellij-org/zellij/releases/download/v${ZELLIJ_VERSION}/zellij-${ARCH}-unknown-linux-musl.tar.gz" \
    | tar -xz -C /usr/local/bin

# lazygit (arch-aware)
ARG LAZYGIT_VERSION=0.44.1
RUN ARCH=$(uname -m) \
    && LG_ARCH=$([ "$ARCH" = "aarch64" ] && echo "arm64" || echo "x86_64") \
    && curl -fsSL "https://github.com/jesseduffield/lazygit/releases/download/v${LAZYGIT_VERSION}/lazygit_${LAZYGIT_VERSION}_Linux_${LG_ARCH}.tar.gz" \
    | tar -xz -C /usr/local/bin lazygit

# tbls — database schema documentation (arch-aware)
ARG TBLS_VERSION=1.95.0
RUN ARCH=$(uname -m) \
    && TBLS_ARCH=$([ "$ARCH" = "aarch64" ] && echo "arm64" || echo "amd64") \
    && curl -fsSL "https://github.com/k1LoW/tbls/releases/download/v${TBLS_VERSION}/tbls_v${TBLS_VERSION}_linux_${TBLS_ARCH}.tar.gz" \
    | tar -xz -C /usr/local/bin tbls

# gcloud SDK
RUN curl -fsSL https://dl.google.com/dl/cloudsdk/channels/rapid/install_google_cloud_sdk.bash \
    | bash -s -- --disable-prompts --install-dir=/opt
ENV PATH="/opt/google-cloud-sdk/bin:$PATH"

# claude-code + opencode + neovim Node.js provider + tree-sitter CLI (for nvim-treesitter parser compilation)
RUN npm install -g @anthropic-ai/claude-code \
    && npm install -g opencode-ai@latest \
    && npm install -g neovim \
    && npm install -g tree-sitter-cli

# Non-root user: create docker group (cli-only install doesn't create it), add dev to it
RUN groupadd -f docker \
    && useradd -m -s /usr/bin/zsh -G docker dev \
    && echo "dev ALL=(ALL) NOPASSWD:ALL" >> /etc/sudoers

# Entrypoint (installed as root, executable by all)
COPY entrypoint.sh /usr/local/bin/entrypoint.sh
RUN chmod +x /usr/local/bin/entrypoint.sh

# ── Switch to dev for user-level installs ────────────────────────────────────
USER dev
ENV HOME=/home/dev
ENV ZSH=/home/dev/.oh-my-zsh
ENV PATH="/home/dev/.local/bin:$PATH"

# Pre-create volume mount points as dev so Docker initialises new volumes with correct ownership
RUN mkdir -p /home/dev/.local/share/nvim \
    && mkdir -p /home/dev/.config/gcloud \
    && mkdir -p /home/dev/.config/opencode \
    && mkdir -p /home/dev/.claude \
    && mkdir -p /home/dev/.zsh_history_dir

# oh-my-zsh framework (custom/ deleted so stow can symlink it from dotfiles)
RUN sh -c "$(curl -fsSL https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh)" \
        "" --unattended \
    && rm -f /home/dev/.zshrc \
    && rm -rf /home/dev/.oh-my-zsh/custom

# uv (UV_NO_MODIFY_PATH=1 prevents writing to .zshrc/.bashrc)
RUN curl -LsSf https://astral.sh/uv/install.sh | UV_NO_MODIFY_PATH=1 sh

WORKDIR /home/dev

ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
CMD ["zsh"]
