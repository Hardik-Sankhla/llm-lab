# LLM Lab — Clean Environment Setup Guide

> A reproducible, from-scratch bootstrap for a development laptop or container.
> Target: Ubuntu 24.04 LTS / 26.04 (also works on Fedora 41+ with `dnf` equivalents).
> Goal: Fully functional toolchain for LLM development, research, and experimentation in ~20 minutes.

---

## 0. Prerequisites & Assumptions

- Fresh OS install (Ubuntu 24.04/26.04 or Fedora 41+)
- User has `sudo` access
- Internet connectivity
- UEFI + Secure Boot **disabled** (simplifies kernel modules, NVIDIA drivers, DKMS)

> **Partitioning (optional, at install time)**
> - `/` (root): 80–100 GB
> - `/var/lib/docker`: 100+ GB (separate LV / partition — avoids filling root with container layers)
> - `/home`: remainder
> - Swap: 2× RAM (or use zram)

---

## 1. System Update & Core Tooling

### Ubuntu / Debian

```bash
sudo apt update && sudo apt upgrade -y
sudo apt install -y \
  build-essential git curl wget ca-certificates gnupg \
  software-properties-common apt-transport-https lsb-release \
  unzip jq tree ncdu
```

### Fedora / RHEL

```bash
sudo dnf update -y
sudo dnf group install -y "C Development Tools and Libraries" "Development Tools"
sudo dnf install -y \
  git curl wget ca-certificates gnupg2 \
  dnf-plugins-core unzip jq tree ncdu
```

---

## 2. Shell: Zsh + Oh My Zsh (Optional but Recommended)

**Why Zsh?**
- Superior tab completion (cycles, flags, git branches, SSH hosts)
- Built-in typo correction (`gitt` → `git`)
- Recursive globbing (`**/*.py`) without `shopt`
- Shared history across terminals
- Rich prompts (git status, exit code, duration)

**Why Oh My Zsh?**
- 300+ plugins (git, docker, kubectl, node, python, etc.)
- 150+ themes
- Zero hand-configuration to start

> **Key point:** Changing your *interactive* shell to Zsh does **not** affect scripts. `#!/usr/bin/env bash` shebangs still run in Bash on servers, CI, Docker.

### Install

```bash
# Ubuntu
sudo apt install -y zsh
# Fedora
sudo dnf install -y zsh

# Set as default shell
chsh -s "$(which zsh)"

# Oh My Zsh (unattended)
RUNZSH=no CHSH=no sh -c "$(curl -fsSL https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh)"
```

### Useful Plugins to Enable (edit `~/.zshrc`)

```zsh
plugins=(
  git
  docker
  docker-compose
  kubectl
  node
  npm
  python
  uv
  rust
  fzf
  zsh-autosuggestions
  zsh-syntax-highlighting
  command-not-found
)
```

Install extra plugins:

```bash
git clone https://github.com/zsh-users/zsh-autosuggestions ${ZSH_CUSTOM:-~/.oh-my-zsh/custom}/plugins/zsh-autosuggestions
git clone https://github.com/zsh-users/zsh-syntax-highlighting ${ZSH_CUSTOM:-~/.oh-my-zsh/custom}/plugins/zsh-syntax-highlighting
```

### How to Remove

**Option A — Keep Zsh, drop Oh My Zsh:**

```bash
cp ~/.zshrc ~/.zshrc.bak
sh ~/.oh-my-zsh/tools/uninstall.sh
```

**Option B — Full revert to Bash:**

```bash
chsh -s /bin/bash
sh ~/.oh-my-zsh/tools/uninstall.sh
sudo apt remove -y zsh   # or dnf remove zsh
```

---

## 3. Docker Engine + Compose Plugin

### Ubuntu

```bash
sudo install -m 0755 -d /etc/apt/keyrings
curl -fsSL https://download.docker.com/linux/ubuntu/gpg | sudo gpg --dearmor -o /etc/apt/keyrings/docker.gpg
echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] https://download.docker.com/linux/ubuntu $(. /etc/os-release && echo $VERSION_CODENAME) stable" | sudo tee /etc/apt/sources.list.d/docker.list > /dev/null
sudo apt update
sudo apt install -y docker-ce docker-ce-cli containerd.io docker-compose-plugin
```

### Fedora

```bash
sudo dnf config-manager --add-repo https://download.docker.com/linux/fedora/docker-ce.repo
sudo dnf install -y docker-ce docker-ce-cli containerd.io docker-compose-plugin
sudo systemctl enable --now docker
```

### Common (both)

```bash
sudo usermod -aG docker $USER
# Log out and back in (or: newgrp docker)
docker run --rm hello-world
```

> **Rootless Docker (optional, more secure):**
> ```bash
> dockerd-rootless-setuptool.sh install
> systemctl --user enable --now docker
> export DOCKER_HOST=unix://$XDG_RUNTIME_DIR/docker.sock
> ```

---

## 4. Editor: VS Code (or VS Code Server / Cursor)

### Ubuntu (Microsoft repo)

```bash
wget -qO- https://packages.microsoft.com/keys/microsoft.asc | gpg --dearmor | sudo tee /etc/apt/trusted.gpg.d/packages.microsoft.gpg > /dev/null
echo "deb [arch=amd64,arm64,armhf signed-by=/etc/apt/trusted.gpg.d/packages.microsoft.gpg] https://packages.microsoft.com/repos/code stable main" | sudo tee /etc/apt/sources.list.d/vscode.list > /dev/null
sudo apt update
sudo apt install -y code
```

### Fedora

```bash
sudo rpm --import https://packages.microsoft.com/keys/microsoft.asc
echo -e "[code]\nname=Visual Studio Code\nbaseurl=https://packages.microsoft.com/yumrepos/vscode\nenabled=1\ngpgcheck=1\ngpgkey=https://packages.microsoft.com/keys/microsoft.asc" | sudo tee /etc/yum.repos.d/vscode.repo
sudo dnf install -y code
```

### Recommended Extensions (CLI install)

```bash
code --install-extension ms-python.python
code --install-extension ms-python.vscode-pylance
code --install-extension rust-lang.rust-analyzer
code --install-extension tamasfe.even-better-toml
code --install-extension redhat.vscode-yaml
code --install-extension docker.docker
code --install-extension ms-azuretools.vscode-docker
code --install-extension github.copilot
code --install-extension github.copilot-chat
code --install-extension charliermarsh.ruff
code --install-extension ms-vscode.cmake-tools
code --install-extension twxs.cmake
```

---

## 5. Node.js via `nvm` (Node Version Manager)

```bash
curl -o- https://raw.githubusercontent.com/nvm-sh/nvm/v0.40.3/install.sh | bash
source ~/.zshrc   # or ~/.bashrc

nvm install --lts
nvm alias default lts/*
node --version
npm --version
```

### Global npm packages (optional)

```bash
npm install -g pnpm yarn typescript tsx @anthropic-ai/claude-code @openai/codex
```

---

## 6. Python Toolchain: `uv` (Replaces pip, venv, pyenv, pip-tools, pipx)

> **Why uv?**
> - Single binary: Python version management + virtual envs + dependency resolution + lockfiles + tool installs
> - 10–100× faster than pip
> - No system Python required (downloads standalone CPython builds)
> - Drop-in replacement: `uv add`, `uv run`, `uv sync`, `uv lock`, `uvx`, `uv tool install`

### Install

```bash
curl -LsSf https://astral.sh/uv/install.sh | sh
source ~/.zshrc
uv --version
```

If `uv: command not found`:

```bash
echo 'export PATH="$HOME/.local/bin:$PATH"' >> ~/.zshrc
source ~/.zshrc
```

### Day-to-Day Commands

```bash
# Python versions
uv python install 3.12        # install specific version
uv python list                # show available/installed
uv python pin 3.12            # write .python-version in current dir

# Project bootstrap
uv init myproject             # creates pyproject.toml + .python-version
cd myproject

# Virtual environment
uv venv                       # creates .venv (uses pinned Python)
uv venv --python 3.11         # explicit version

# Dependencies
uv add requests flask         # add to [dependencies] + install
uv add --dev pytest ruff      # add to [dev-dependencies]
uv remove requests            # remove dependency
uv sync                       # install all from lockfile
uv lock                       # regenerate uv.lock

# Running
uv run main.py                # run script in project env
uv run pytest                 # run any command in project env
uvx ruff check .              # one-off tool (no project needed)
uv tool install ruff          # install CLI globally (like pipx)

# Self-update
uv self update
```

### Migrating Existing Projects

```bash
# From requirements.txt / pyproject.toml (pip/poetry)
uv sync                    # reads pyproject.toml + uv.lock
uv pip compile requirements.txt -o requirements.lock  # generate lockfile
```

---

## 7. Rust Toolchain (via `rustup`)

```bash
curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y
source "$HOME/.cargo/env"
rustc --version
cargo --version
```

### Useful Components

```bash
rustup component add rustfmt clippy rust-analyzer
rustup target add wasm32-unknown-unknown   # for WASM
cargo install cargo-edit cargo-watch cargo-audit cargo-outdated
```

---

## 8. Git & SSH Configuration

```bash
git config --global user.name "Your Name"
git config --global user.email "you@example.com"
git config --global init.defaultBranch main
git config --global pull.rebase false
git config --global core.editor "code --wait"

# SSH key (Ed25519)
ssh-keygen -t ed25519 -C "you@example.com"
eval "$(ssh-agent -s)"
ssh-add ~/.ssh/id_ed25519

# Copy public key to GitHub/GitLab/etc.
cat ~/.ssh/id_ed25519.pub
```

### SSH Config (`~/.ssh/config`)

```ssh
Host github.com
  HostName github.com
  User git
  IdentityFile ~/.ssh/id_ed25519
  IdentitiesOnly yes

Host gitlab.com
  HostName gitlab.com
  User git
  IdentityFile ~/.ssh/id_ed25519
  IdentitiesOnly yes
```

---

## 9. Power-User CLI Toolkit

```bash
# Ubuntu
sudo apt install -y tmux neovim fzf ripgrep bat htop btop duf dust eza zoxide fd-find

# Fedora
sudo dnf install -y tmux neovim fzf ripgrep bat htop btop duf dust eza zoxide fd-find
```

### Shell Integrations (add to `~/.zshrc`)

```zsh
# fzf
source <(fzf --zsh)

# zoxide (smart cd)
eval "$(zoxide init zsh)"

# eza (modern ls)
alias ls='eza --icons --group-directories-first'
alias ll='eza -l --icons --git'
alias lt='eza --tree --icons'

# bat (cat with syntax highlighting)
alias cat='bat --paging=never'

# ripgrep
alias rg='rg --hidden --glob "!.git"'

# tmux sessionizer (optional)
bindkey -s '^f' 'tmux-sessionizer\n'
```

---

## 10. GPU / CUDA / ROCm (For LLM Workloads)

### NVIDIA (CUDA 12.x on Ubuntu 24.04)

```bash
# Check GPU
lspci | grep -i nvidia

# Install NVIDIA driver + CUDA toolkit (Ubuntu 24.04)
sudo apt update
sudo apt install -y nvidia-driver-560 nvidia-cuda-toolkit

# Verify
nvidia-smi
nvcc --version

# Docker GPU support
curl -fsSL https://nvidia.github.io/libnvidia-container/gpgkey | sudo gpg --dearmor -o /usr/share/keyrings/nvidia-container-toolkit-keyring.gpg
curl -s -L https://nvidia.github.io/libnvidia-container/stable/deb/nvidia-container-toolkit.list | \
  sed 's#deb https://#deb [signed-by=/usr/share/keyrings/nvidia-container-toolkit-keyring.gpg] https://#g' | \
  sudo tee /etc/apt/sources.list.d/nvidia-container-toolkit.list
sudo apt update
sudo apt install -y nvidia-container-toolkit
sudo nvidia-ctk runtime configure --runtime=docker
sudo systemctl restart docker

# Test
docker run --rm --gpus all nvidia/cuda:12.6-base-ubuntu24.04 nvidia-smi
```

### AMD (ROCm on Ubuntu 24.04)

```bash
# Add ROCm repo
sudo apt update
sudo apt install -y rocm

# Add user to render/video groups
sudo usermod -aG render,video $LOGNAME

# Verify
rocminfo
/opt/rocm/bin/hipcc --version
```

> **Note:** For LLM inference, also install `llama.cpp` (CPU/GPU), `vLLM`, `Ollama`, or `TGIE` via Docker.

---

## 11. LLM-Specific Tooling

### Ollama (Local model runner)

```bash
curl -fsSL https://ollama.com/install.sh | sh
ollama serve &
ollama pull llama3.2:3b
ollama run llama3.2:3b
```

### llama.cpp (Quantized inference)

```bash
# Via uv (recommended)
uv tool install llama-cpp-python

# Or build from source (GPU acceleration)
git clone https://github.com/ggerganov/llama.cpp
cd llama.cpp
make LLAMA_CUDA=1   # or LLAMA_HIPBLAS=1 for AMD
```

### vLLM (High-throughput serving)

```bash
uv pip install vllm   # or: pip install vllm --extra-index-url https://download.pytorch.org/whl/cu124
# Requires CUDA 12.1+
```

### Hugging Face Hub CLI

```bash
uv tool install huggingface_hub[cli]
hf auth login
```

### Python ML Stack (via uv)

```bash
uv python install 3.11
uv python pin 3.11

# In your project:
uv add torch torchvision torchaudio --index-url https://download.pytorch.org/whl/cu124
uv add transformers accelerate datasets tokenizers peft bitsandbytes
uv add --dev pytest ruff black isort mypy
```

---

## 12. Container / Orchestration Extras

```bash
# Kind (Kubernetes in Docker)
curl -Lo ./kind https://kind.sigs.k8s.io/dl/v0.27.0/kind-linux-amd64
chmod +x ./kind
sudo mv ./kind /usr/local/bin/kind

# kubectl
curl -LO "https://dl.k8s.io/release/$(curl -L -s https://dl.k8s.io/release/stable.txt)/bin/linux/amd64/kubectl"
chmod +x kubectl
sudo mv kubectl /usr/local/bin/

# Helm
curl https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3 | bash

# k9s (TUI for k8s)
curl -sS https://webinstall.dev/k9s | bash
```

---

## 13. Dotfiles & Backup Strategy

### Minimal dotfiles repo structure

```
~/dotfiles/
├── .zshrc
├── .gitconfig
├── .ssh/config
├── .config/
│   ├── nvim/
│   ├── code/
│   └── git/
├── install.sh
└── Brewfile (for macOS)
```

### Sync script (`install.sh`)

```bash
#!/usr/bin/env bash
set -euo pipefail

DOTFILES="$HOME/dotfiles"

# Symlink configs
ln -sf "$DOTFILES/.zshrc" "$HOME/.zshrc"
ln -sf "$DOTFILES/.gitconfig" "$HOME/.gitconfig"
mkdir -p "$HOME/.ssh" && ln -sf "$DOTFILES/.ssh/config" "$HOME/.ssh/config"
mkdir -p "$HOME/.config" && ln -sf "$DOTFILES/.config/nvim" "$HOME/.config/nvim"

# Install Oh My Zsh if missing
if [[ ! -d "$HOME/.oh-my-zsh" ]]; then
  RUNZSH=no CHSH=no sh -c "$(curl -fsSL https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh)"
fi
```

---

## 14. Verification Checklist

Run after setup to confirm everything works:

```bash
#!/usr/bin/env bash
# verify-setup.sh

check() { command -v "$1" >/dev/null && echo "✓ $1" || echo "✗ $1"; }

echo "=== Core ==="
check git; check curl; check wget; check jq; check unzip

echo "=== Shell ==="
check zsh; check fzf; check rg; check bat; check eza; check zoxide

echo "=== Containers ==="
check docker; check docker-compose; docker run --rm hello-world >/dev/null && echo "✓ docker daemon"

echo "=== Languages ==="
check node; check npm; check python3; check uv; check rustc; check cargo

echo "=== Python (uv) ==="
uv python list | head -5
uv --version

echo "=== GPU ==="
command -v nvidia-smi >/dev/null && nvidia-smi -L || echo "No NVIDIA GPU / driver"
command -v rocminfo >/dev/null && rocminfo | head -3 || echo "No AMD GPU / ROCm"

echo "=== Editors ==="
check code; check nvim

echo "=== LLM Tools ==="
check ollama; check hf

echo "=== Done ==="
```

---

## 15. Dockerfile Template (For Reproducible Images)

```dockerfile
# Base: Ubuntu 24.04 with essential build tools
FROM ubuntu:24.04 AS base

ENV DEBIAN_FRONTEND=noninteractive
ENV SHELL=/bin/bash

# Core packages
RUN apt-get update && apt-get install -y --no-install-recommends \
    build-essential git curl wget ca-certificates gnupg \
    software-properties-common apt-transport-https lsb-release \
    unzip jq tree ncdu zsh sudo \
    && rm -rf /var/lib/apt/lists/*

# Create non-root user
ARG USERNAME=dev
ARG USER_UID=1000
ARG USER_GID=1000
RUN groupadd --gid $USER_GID $USERNAME \
    && useradd --uid $USER_UID --gid $USER_GID -m -s /bin/bash $USERNAME \
    && echo "$USERNAME ALL=(ALL) NOPASSWD:ALL" > /etc/sudoers.d/$USERNAME

USER $USERNAME
WORKDIR /home/$USERNAME

# Install uv (Python toolchain)
RUN curl -LsSf https://astral.sh/uv/install.sh | sh
ENV PATH="/home/$USERNAME/.local/bin:${PATH}"

# Install nvm + Node LTS
RUN curl -o- https://raw.githubusercontent.com/nvm-sh/nvm/v0.40.3/install.sh | bash \
    && . "$HOME/.nvm/nvm.sh" \
    && nvm install --lts \
    && nvm alias default lts/*

# Install Rust
RUN curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y
ENV PATH="/home/$USERNAME/.cargo/bin:${PATH}"

# Install CLI tools
RUN sudo apt-get update && sudo apt-get install -y --no-install-recommends \
    tmux neovim fzf ripgrep bat htop btop duf dust eza zoxide fd-find \
    && rm -rf /var/lib/apt/lists/*

# Shell config
RUN sh -c "$(curl -fsSL https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh)" "" --unattended \
    && git clone https://github.com/zsh-users/zsh-autosuggestions ${ZSH_CUSTOM:-~/.oh-my-zsh/custom}/plugins/zsh-autosuggestions \
    && git clone https://github.com/zsh-users/zsh-syntax-highlighting ${ZSH_CUSTOM:-~/.oh-my-zsh/custom}/plugins/zsh-syntax-highlighting

COPY .zshrc /home/$USERNAME/.zshrc

# Default command
CMD ["zsh"]
```

---

## 16. Maintenance & Updates

```bash
# System
sudo apt update && sudo apt upgrade -y && sudo apt autoremove -y   # Ubuntu
sudo dnf upgrade -y && sudo dnf autoremove -y                       # Fedora

# Toolchain
uv self update
rustup update
nvm install --lts --reinstall-packages-from=current
npm update -g

# Docker images
docker image prune -f
docker system df

# CLI tools (if installed via cargo)
cargo install-update -a
```

---

## 17. Troubleshooting Quick Reference

| Issue | Fix |
|-------|-----|
| `uv: command not found` | `echo 'export PATH="$HOME/.local/bin:$PATH"' >> ~/.zshrc && source ~/.zshrc` |
| Docker permission denied | `sudo usermod -aG docker $USER && newgrp docker` |
| GPU not visible in Docker | `sudo nvidia-ctk runtime configure --runtime=docker && sudo systemctl restart docker` |
| Zsh not default after `chsh` | Log out/in, or `exec zsh` |
| `nvm` not found | `source ~/.nvm/nvm.sh` (add to `~/.zshrc`) |
| Python version mismatch | `uv python pin 3.11 && uv venv --python 3.11` |
| SSH key not working | `chmod 600 ~/.ssh/id_ed25519 && chmod 644 ~/.ssh/id_ed25519.pub` |

---

## 18. References & Further Reading

- [uv Documentation](https://docs.astral.sh/uv/)
- [Oh My Zsh Wiki](https://github.com/ohmyzsh/ohmyzsh/wiki)
- [Docker Engine Install](https://docs.docker.com/engine/install/)
- [NVIDIA Container Toolkit](https://docs.nvidia.com/datacenter/cloud-native/container-toolkit/latest/install-guide.html)
- [ROCm Install](https://rocm.docs.amd.com/en/latest/deploy/linux/os-native/install.html)
- [llama.cpp](https://github.com/ggerganov/llama.cpp)
- [vLLM](https://docs.vllm.ai/en/latest/getting_started/installation.html)

---

*Generated for LLM Lab — keep this file version-controlled alongside your dotfiles and Dockerfiles.*