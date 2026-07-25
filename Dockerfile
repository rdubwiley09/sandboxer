# Multi-architecture development container with uv, bun, node, golang, claude-code,
# opencode, herdr, t3 code, and tailscale
# Supports amd64 and arm64 architectures

FROM ubuntu:24.04

# Build arguments
ARG TARGETARCH
ARG GO_VERSION=1.23.5

# Prevent interactive prompts during package installation
ENV DEBIAN_FRONTEND=noninteractive

# Install system dependencies in a single layer
# python3 is required by node-gyp: t3 code depends on node-pty, which ships no
# linux prebuilds and so compiles from source at install time.
RUN apt-get update && apt-get install -y --no-install-recommends \
    build-essential \
    git \
    curl \
    wget \
    ca-certificates \
    unzip \
    ripgrep \
    fd-find \
    jq \
    sudo \
    tmux \
    iptables \
    python3 \
    podman \
    fuse-overlayfs \
    uidmap \
    && rm -rf /var/lib/apt/lists/* \
    && ln -s $(which fdfind) /usr/local/bin/fd

# Install latest Neovim from GitHub releases (architecture-aware)
RUN NVIM_VERSION=$(curl -s https://api.github.com/repos/neovim/neovim/releases/latest | grep -Po '"tag_name": "\K[^"]*') \
    && case "${TARGETARCH}" in \
        amd64) NVIM_ARCH="x86_64" ;; \
        arm64) NVIM_ARCH="arm64" ;; \
        *) NVIM_ARCH="x86_64" ;; \
    esac \
    && curl -LO "https://github.com/neovim/neovim/releases/download/${NVIM_VERSION}/nvim-linux-${NVIM_ARCH}.tar.gz" \
    && tar -xzf nvim-linux-${NVIM_ARCH}.tar.gz \
    && mv nvim-linux-${NVIM_ARCH} /opt/nvim \
    && ln -s /opt/nvim/bin/nvim /usr/local/bin/nvim \
    && rm nvim-linux-${NVIM_ARCH}.tar.gz

# Create non-root user with passwordless sudo
# Handle case where UID/GID 1000 may already exist (common in Ubuntu)
RUN userdel -r ubuntu 2>/dev/null || true \
    && groupdel ubuntu 2>/dev/null || true \
    && groupadd --gid 1000 developer \
    && useradd --uid 1000 --gid 1000 -m developer \
    && echo "developer ALL=(ALL) NOPASSWD:ALL" >> /etc/sudoers \
    && mkdir -p /home/developer/.local/bin \
    && chown -R developer:developer /home/developer

# Configure subuid/subgid mappings for rootless nested Podman
RUN echo "developer:100000:65536" >> /etc/subuid \
    && echo "developer:100000:65536" >> /etc/subgid

# Create XDG_RUNTIME_DIR for rootless Podman (normally created by systemd at login)
RUN mkdir -p /run/user/1000 \
    && chown developer:developer /run/user/1000 \
    && chmod 700 /run/user/1000

# Install Go (architecture-aware)
RUN case "${TARGETARCH}" in \
        amd64) GOARCH="amd64" ;; \
        arm64) GOARCH="arm64" ;; \
        *) GOARCH="amd64" ;; \
    esac \
    && curl -fsSL "https://go.dev/dl/go${GO_VERSION}.linux-${GOARCH}.tar.gz" | tar -C /usr/local -xz

# Install Node.js LTS (architecture-aware)
# Required by t3 code, which needs a real Node runtime (engines: >=24.10) and
# builds the native node-pty module - bun is not a substitute here.
RUN NODE_VERSION=$(curl -fsSL https://nodejs.org/dist/index.json | jq -r 'map(select(.lts != false)) | .[0].version') \
    && case "${TARGETARCH}" in \
        amd64) NODE_ARCH="x64" ;; \
        arm64) NODE_ARCH="arm64" ;; \
        *) NODE_ARCH="x64" ;; \
    esac \
    && curl -fsSL "https://nodejs.org/dist/${NODE_VERSION}/node-${NODE_VERSION}-linux-${NODE_ARCH}.tar.gz" \
        | tar -C /usr/local --strip-components=1 -xz \
            --exclude=CHANGELOG.md --exclude=LICENSE --exclude=README.md

# Switch to non-root user
USER developer
WORKDIR /home/developer

# Set up PATH and Go environment
ENV PATH="/home/developer/.local/bin:/home/developer/.bun/bin:/home/developer/.cargo/bin:/home/developer/go/bin:/usr/local/go/bin:${PATH}"
ENV GOPATH="/home/developer/go"
ENV XDG_RUNTIME_DIR="/run/user/1000"

# Create Go directories
RUN mkdir -p "${GOPATH}/src" "${GOPATH}/bin" "${GOPATH}/pkg"

# Install uv (Python package manager)
RUN curl -LsSf https://astral.sh/uv/install.sh | sh

# Install pyright (Python type checker)
RUN uv tool install pyright

# Install bun (JavaScript runtime)
RUN curl -fsSL https://bun.sh/install | bash

# Install Claude Code
RUN curl -fsSL https://claude.ai/install.sh | bash

# Install OpenCode (longer timeout as it compiles from source)
RUN curl -fsSL --connect-timeout 60 --max-time 300 https://opencode.ai/install | bash

# Install herdr (terminal-native agent multiplexer)
RUN curl -fsSL https://herdr.dev/install.sh | sh

# Install Tailscale
# There is no systemd here, so the packaged unit is unused - the daemon is
# started on demand by the ts-up helper installed below.
RUN curl -fsSL https://tailscale.com/install.sh | sh \
    && sudo rm -rf /var/lib/apt/lists/*

# Install t3 code (web GUI for coding agents, serves on port 3773)
RUN sudo npm install -g t3@latest

# Install lazygit (recommended for LazyVim)
RUN LAZYGIT_VERSION=$(curl -s "https://api.github.com/repos/jesseduffield/lazygit/releases/latest" | grep -Po '"tag_name": "v\K[^"]*') \
    && case "${TARGETARCH:-amd64}" in \
        amd64) LAZYGIT_ARCH="x86_64" ;; \
        arm64) LAZYGIT_ARCH="arm64" ;; \
        *) LAZYGIT_ARCH="x86_64" ;; \
    esac \
    && curl -Lo lazygit.tar.gz "https://github.com/jesseduffield/lazygit/releases/latest/download/lazygit_${LAZYGIT_VERSION}_Linux_${LAZYGIT_ARCH}.tar.gz" \
    && tar xf lazygit.tar.gz lazygit \
    && mv lazygit ~/.local/bin/ \
    && rm lazygit.tar.gz

# Install LazyVim (Neovim configuration)
RUN git clone https://github.com/LazyVim/starter ~/.config/nvim \
    && rm -rf ~/.config/nvim/.git

# Update bashrc with PATH for interactive shells
RUN echo 'export PATH="$HOME/.opencode/bin:$HOME/.local/bin:$HOME/.bun/bin:$HOME/.cargo/bin:$HOME/go/bin:/usr/local/go/bin:$PATH"' >> ~/.bashrc

# Install sandbox helper scripts (ts-up, t3-remote)
# Copied late so editing them does not invalidate the tool install layers above.
COPY scripts/ /tmp/sandboxer-scripts/
RUN sudo install -m 755 /tmp/sandboxer-scripts/ts-up /usr/local/bin/ts-up \
    && sudo install -m 755 /tmp/sandboxer-scripts/t3-remote /usr/local/bin/t3-remote \
    && sudo rm -rf /tmp/sandboxer-scripts

# Create project mount point and config directories
RUN mkdir -p /home/developer/project \
    /home/developer/.config \
    /home/developer/.cache

# Configure Podman for nested container operation (Podman-in-Podman)
RUN mkdir -p /home/developer/.config/containers

RUN printf '[storage]\n\
driver = "overlay"\n\
runroot = "/run/user/1000/containers"\n\
graphroot = "/home/developer/.local/share/containers/storage"\n\
\n\
[storage.options.overlay]\n\
mount_program = "/usr/bin/fuse-overlayfs"\n' > /home/developer/.config/containers/storage.conf

RUN printf '[containers]\n\
netns = "host"\n\
userns = "host"\n\
ipcns = "host"\n\
utsns = "host"\n\
cgroupns = "host"\n\
cgroups = "disabled"\n\
log_driver = "k8s-file"\n\
default_sysctls = []\n\
\n\
[engine]\n\
cgroup_manager = "cgroupfs"\n\
events_logger = "file"\n' > /home/developer/.config/containers/containers.conf

# Set working directory to project mount point
WORKDIR /home/developer/project

# Default command
CMD ["bash"]
