ARG BASE_IMAGE=registry.example.com/toolchain/trixie/aarch64/clang-22.1.8/main
FROM ${BASE_IMAGE}

# Pinned tool versions. Bump deliberately when upgrading the toolchain.
ARG CPPMAN_VERSION=0.6.3
ARG FISH_VERSION=4.9.3
ARG NVIM_VERSION=0.12.6
ARG TMUX_VERSION=3.8
ARG UV_VERSION=0.13.7
ARG GO_VERSION=1.27.4
ARG RUST_VERSION=1.100.1
ARG DOCKER_VERSION=29.9.3
ARG AWSCLI_VERSION=2.43.3
ARG GRPCURL_VERSION=1.9.4
ARG CODELLDB_VERSION=1.12.3
ARG NODE_VERSION=26.15.1

ENV DEBIAN_FRONTEND=noninteractive
ENV LANG=C.UTF-8
ENV LC_ALL=C.UTF-8

# Install essential CLI tools, shells, and utilities
RUN apt-get update -qq && \
    apt-get install -y -qq --no-install-recommends \
    bpython \
    bubblewrap \
    ca-certificates \
    curl \
    direnv \
    fd-find \
    fzf \
    git \
    git-delta \
    git-lfs \
    gosu \
    groff \
    gzip \
    htop \
    jq \
    kitty-terminfo \
    lazygit \
    less \
    libgcc-s1 \
    libstdc++6 \
    luarocks \
    most \
    ncurses-term \
    openjdk-25-jdk \
    procps \
    python3 \
    python3-pip \
    python3-venv \
    ripgrep \
    sudo \
    tar \
    thefuck \
    unzip \
    wget \
    xz-utils \
    && rm -rf /var/lib/apt/lists/*

# Symlink cc/c++ to detected toolchain and fd to fdfind
RUN if [ -f /usr/local/bin/clang ]; then \
    ln -sf /usr/local/bin/clang /usr/local/bin/cc && \
    ln -sf /usr/local/bin/clang++ /usr/local/bin/c++; \
    elif [ -f /usr/local/bin/gcc ]; then \
    ln -sf /usr/local/bin/gcc /usr/local/bin/cc && \
    ln -sf /usr/local/bin/g++ /usr/local/bin/c++; \
    fi && \
    ln -sf /usr/bin/fdfind /usr/local/bin/fd && \
    printf '#!/bin/sh\nexit 0\n' > /usr/local/bin/kitty && \
    chmod +x /usr/local/bin/kitty

# Install cppman for C++ documentation in Neovim (<leader>cp)
RUN python3 -m pip install --break-system-packages --ignore-installed typing_extensions "cppman==${CPPMAN_VERSION}" || true

# Install Fish shell from GitHub release
RUN set -ex; \
    ARCH="$(uname -m)"; \
    case "${ARCH}" in \
    aarch64|arm64) FISH_ARCH="aarch64" ;; \
    x86_64|amd64)  FISH_ARCH="x86_64" ;; \
    *) echo "Unsupported architecture: ${ARCH}" >&2; exit 1 ;; \
    esac; \
    echo "Installing fish ${FISH_VERSION} for ${FISH_ARCH}..."; \
    mkdir -p /tmp/fish-install; \
    curl -fsSL "https://github.com/fish-shell/fish-shell/releases/download/${FISH_VERSION}/fish-${FISH_VERSION}-linux-${FISH_ARCH}.tar.xz" \
    | tar -xJ -C /tmp/fish-install; \
    mv /tmp/fish-install/fish /usr/local/bin/fish; \
    ln -sf /usr/local/bin/fish /usr/local/bin/fish_indent; \
    ln -sf /usr/local/bin/fish /usr/local/bin/fish_key_reader; \
    ln -sf /usr/local/bin/fish /usr/bin/fish; \
    ln -sf /usr/local/bin/fish /usr/bin/fish_indent; \
    ln -sf /usr/local/bin/fish /usr/bin/fish_key_reader; \
    rm -rf /tmp/fish-install; \
    grep -qxF "/usr/local/bin/fish" /etc/shells 2>/dev/null || echo "/usr/local/bin/fish" >> /etc/shells; \
    grep -qxF "/usr/bin/fish" /etc/shells 2>/dev/null || echo "/usr/bin/fish" >> /etc/shells; \
    /usr/local/bin/fish --version

# Install Neovim from GitHub release
RUN set -ex; \
    ARCH="$(uname -m)"; \
    case "${ARCH}" in \
    aarch64|arm64) NVIM_ARCH="arm64" ;; \
    x86_64|amd64)  NVIM_ARCH="x86_64" ;; \
    *) echo "Unsupported architecture: ${ARCH}" >&2; exit 1 ;; \
    esac; \
    echo "Installing Neovim ${NVIM_VERSION} for linux-${NVIM_ARCH}..."; \
    mkdir -p /opt/nvim; \
    curl -fsSL "https://github.com/neovim/neovim/releases/download/v${NVIM_VERSION}/nvim-linux-${NVIM_ARCH}.tar.gz" \
    | tar -xz -C /opt/nvim --strip-components=1; \
    ln -sf /opt/nvim/bin/nvim /usr/local/bin/nvim; \
    /usr/local/bin/nvim --version | head -2

# Build latest tmux from source
RUN set -ex; \
    apt-get update -qq; \
    apt-get install -y -qq --no-install-recommends \
    bison \
    libevent-dev \
    libncurses-dev \
    make \
    pkg-config; \
    echo "Installing tmux ${TMUX_VERSION}..."; \
    mkdir -p /tmp/tmux-build; \
    curl -fsSL "https://github.com/tmux/tmux/releases/download/${TMUX_VERSION}/tmux-${TMUX_VERSION}.tar.gz" \
    | tar -xz -C /tmp/tmux-build --strip-components=1; \
    cd /tmp/tmux-build; \
    ./configure --prefix=/usr/local >/dev/null; \
    make -j"$(nproc)" >/dev/null; \
    make install; \
    cd /; rm -rf /tmp/tmux-build /var/lib/apt/lists/*; \
    /usr/local/bin/tmux -V


# Install uv
RUN set -ex; \
    curl -LsSf "https://astral.sh/uv/${UV_VERSION}/install.sh" | sh \
    && mv /root/.local/bin/u* /usr/bin/ \
    && uv --version

# Install Go from go.dev
RUN set -ex; \
    ARCH="$(uname -m)"; \
    case "${ARCH}" in \
    aarch64|arm64) GO_ARCH="arm64" ;; \
    x86_64|amd64)  GO_ARCH="amd64" ;; \
    *) echo "Unsupported architecture: ${ARCH}" >&2; exit 1 ;; \
    esac; \
    echo "Installing Go ${GO_VERSION} for linux-${GO_ARCH}..."; \
    rm -rf /usr/local/go; \
    curl -fsSL "https://go.dev/dl/go${GO_VERSION}.linux-${GO_ARCH}.tar.gz" \
    | tar -C /usr/local -xz; \
    ln -sf /usr/local/go/bin/go /usr/local/bin/go; \
    ln -sf /usr/local/go/bin/gofmt /usr/local/bin/gofmt; \
    /usr/local/bin/go version

# Install Rust via rustup. The toolchain is pinned; rustfmt, clippy, and
# rust-analyzer are included. Proxies in /usr/local/cargo/bin need RUSTUP_HOME
# and CARGO_HOME. start-dev-container replaces PATH, so /usr/local/bin wrappers
# set those variables. rust-analyzer is the real binary: editors launch
# /usr/local/cargo/bin/rust-analyzer, and the rustup proxy fails when that
# variable is unset.
ENV RUSTUP_HOME=/usr/local/rustup \
    CARGO_HOME=/usr/local/cargo

RUN set -ex; \
    echo "Installing Rust ${RUST_VERSION}..."; \
    curl --proto '=https' --tlsv1.2 -fsSL https://sh.rustup.rs \
    | sh -s -- -y --no-modify-path --profile minimal \
        --component rustfmt --component clippy --component rust-analyzer \
        --default-toolchain "${RUST_VERSION}"; \
    chmod -R a+w "${RUSTUP_HOME}" "${CARGO_HOME}"; \
    ARCH="$(uname -m)"; \
    case "${ARCH}" in \
    aarch64|arm64) triple="aarch64-unknown-linux-gnu" ;; \
    x86_64|amd64)  triple="x86_64-unknown-linux-gnu" ;; \
    *) echo "Unsupported architecture: ${ARCH}" >&2; exit 1 ;; \
    esac; \
    ln -sfn "${RUSTUP_HOME}/toolchains/${RUST_VERSION}-${triple}/bin/rust-analyzer" \
        /usr/local/cargo/bin/rust-analyzer; \
    ln -sfn "${RUSTUP_HOME}/toolchains/${RUST_VERSION}-${triple}/bin/rust-analyzer" \
        /usr/local/bin/rust-analyzer; \
    printf '%s\n' \
        'export RUSTUP_HOME="${RUSTUP_HOME:-/usr/local/rustup}"' \
        'export CARGO_HOME="${CARGO_HOME:-/usr/local/cargo}"' \
        >> /usr/local/cargo/env; \
    printf '%s\n' \
        'set -gx RUSTUP_HOME /usr/local/rustup' \
        'set -gx CARGO_HOME /usr/local/cargo' \
        >> /usr/local/cargo/env.fish; \
    printf '%s\n' \
        '#!/bin/sh' \
        'export RUSTUP_HOME="${RUSTUP_HOME:-/usr/local/rustup}"' \
        'export CARGO_HOME="${CARGO_HOME:-/usr/local/cargo}"' \
        'exec "/usr/local/cargo/bin/$(basename "$0")" "$@"' \
        > /usr/local/bin/rustup-proxy; \
    chmod 755 /usr/local/bin/rustup-proxy; \
    for tool in rustup rustc cargo rustdoc rustfmt cargo-fmt cargo-clippy clippy-driver rust-gdb rust-gdbgui rust-lldb; do \
        ln -sf rustup-proxy "/usr/local/bin/${tool}"; \
    done; \
    mkdir -p /etc/fish/conf.d; \
    printf '%s\n' \
        'set -gx RUSTUP_HOME /usr/local/rustup' \
        'set -gx CARGO_HOME /usr/local/cargo' \
        'fish_add_path -a /usr/local/cargo/bin' \
        > /etc/fish/conf.d/rust.fish; \
    rustc --version; \
    cargo --version; \
    rustfmt --version; \
    cargo clippy --version; \
    rust-analyzer --version

# Install Docker CLI (client only) so a mounted host socket can start containers
RUN set -ex; \
    ARCH="$(uname -m)"; \
    case "${ARCH}" in \
    aarch64|arm64) DOCKER_ARCH="aarch64" ;; \
    x86_64|amd64)  DOCKER_ARCH="x86_64" ;; \
    *) echo "Unsupported architecture: ${ARCH}" >&2; exit 1 ;; \
    esac; \
    echo "Installing Docker CLI ${DOCKER_VERSION} for linux-${DOCKER_ARCH}..."; \
    curl -fsSL "https://download.docker.com/linux/static/stable/${DOCKER_ARCH}/docker-${DOCKER_VERSION}.tgz" \
    | tar -xz -C /usr/local/bin --strip-components=1 docker/docker; \
    /usr/local/bin/docker --version

# Install AWS CLI v2 from the official installer (pinned version)
RUN set -ex; \
    ARCH="$(uname -m)"; \
    case "${ARCH}" in \
    aarch64|arm64) AWS_ARCH="aarch64" ;; \
    x86_64|amd64)  AWS_ARCH="x86_64" ;; \
    *) echo "Unsupported architecture: ${ARCH}" >&2; exit 1 ;; \
    esac; \
    echo "Installing AWS CLI ${AWSCLI_VERSION} for linux-${AWS_ARCH}..."; \
    curl -fsSL --retry 3 -o /tmp/awscliv2.zip \
    "https://awscli.amazonaws.com/awscli-exe-linux-${AWS_ARCH}-${AWSCLI_VERSION}.zip"; \
    unzip -q /tmp/awscliv2.zip -d /tmp; \
    /tmp/aws/install; \
    rm -rf /tmp/aws /tmp/awscliv2.zip; \
    aws --version

# Install GitHub CLI (gh) from the official apt repository
RUN set -ex; \
    mkdir -p -m 755 /etc/apt/keyrings; \
    out="$(mktemp)"; \
    curl -fsSL -o "${out}" https://cli.github.com/packages/githubcli-archive-keyring.gpg; \
    cat "${out}" > /etc/apt/keyrings/githubcli-archive-keyring.gpg; \
    chmod go+r /etc/apt/keyrings/githubcli-archive-keyring.gpg; \
    rm -f "${out}"; \
    mkdir -p -m 755 /etc/apt/sources.list.d; \
    echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main" > /etc/apt/sources.list.d/github-cli.list; \
    apt-get update -qq; \
    apt-get install -y -qq --no-install-recommends gh; \
    rm -rf /var/lib/apt/lists/*; \
    gh --version

# Install grpcurl via go
RUN set -ex; \
    GOBIN=/usr/local/bin /usr/local/bin/go install "github.com/fullstorydev/grpcurl/cmd/grpcurl@v${GRPCURL_VERSION}"; \
    /usr/local/bin/grpcurl -version

# Install CodeLLDB native debug adapter
RUN set -ex; \
    ARCH="$(uname -m)"; \
    case "${ARCH}" in \
    aarch64|arm64) CODELLDB_ARCH="arm64" ;; \
    x86_64|amd64)  CODELLDB_ARCH="x64" ;; \
    *) echo "Unsupported architecture: ${ARCH}" >&2; exit 1 ;; \
    esac; \
    echo "Installing CodeLLDB ${CODELLDB_VERSION} for linux-${CODELLDB_ARCH}..."; \
    curl --fail --location --retry 3 \
    "https://github.com/vadimcn/codelldb/releases/download/v${CODELLDB_VERSION}/codelldb-linux-${CODELLDB_ARCH}.vsix" \
    --output /tmp/codelldb.vsix; \
    mkdir -p /opt/codelldb; \
    unzip -q /tmp/codelldb.vsix 'extension/*' -d /opt/codelldb; \
    chmod +x /opt/codelldb/extension/adapter/codelldb; \
    ln -s /opt/codelldb/extension/adapter/codelldb /usr/local/bin/codelldb; \
    rm /tmp/codelldb.vsix; \
    test -x /usr/local/bin/codelldb

# Install Node.js from nodejs.org (includes npm and npx), pinned and checksum-verified
RUN set -ex; \
    ARCH="$(uname -m)"; \
    case "${ARCH}" in \
    aarch64|arm64) NODE_ARCH="arm64" ;; \
    x86_64|amd64)  NODE_ARCH="x64" ;; \
    *) echo "Unsupported architecture: ${ARCH}" >&2; exit 1 ;; \
    esac; \
    echo "Installing Node.js ${NODE_VERSION} for linux-${NODE_ARCH}..."; \
    cd /tmp; \
    NODE_TARBALL="node-v${NODE_VERSION}-linux-${NODE_ARCH}.tar.xz"; \
    curl -fsSLO "https://nodejs.org/dist/v${NODE_VERSION}/${NODE_TARBALL}"; \
    curl -fsSLO "https://nodejs.org/dist/v${NODE_VERSION}/SHASUMS256.txt"; \
    grep " ${NODE_TARBALL}\$" SHASUMS256.txt | sha256sum -c -; \
    rm -rf /usr/local/lib/nodejs; \
    mkdir -p /usr/local/lib/nodejs; \
    tar -xJf "${NODE_TARBALL}" -C /usr/local/lib/nodejs; \
    NODE_DIR="/usr/local/lib/nodejs/node-v${NODE_VERSION}-linux-${NODE_ARCH}"; \
    for bin in node npm npx corepack; do \
        ln -sf "${NODE_DIR}/bin/${bin}" "/usr/local/bin/${bin}"; \
    done; \
    rm -f "${NODE_TARBALL}" SHASUMS256.txt; \
    cd /; \
    node --version; \
    npm --version; \
    npx --version


COPY entrypoint.sh /usr/local/bin/entrypoint.sh
RUN chmod +x /usr/local/bin/entrypoint.sh

ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
CMD ["fish"]
