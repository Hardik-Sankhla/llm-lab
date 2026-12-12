#!/usr/bin/env bash
# ==============================================================================
# LLM Lab — Full Environment Bootstrap Script
# Ubuntu 24.04/26.04 | Fedora 41+ | Run as regular user with sudo access
# ==============================================================================
# Usage:
#   chmod +x setup-llm-lab.sh
#   ./setup-llm-lab.sh           # Full install + verify
#   ./setup-llm-lab.sh --verify  # Verification only
#   ./setup-llm-lab.sh --help    # Show options
# ==============================================================================

set -euo pipefail

# -----------------------------------------------------------------------------
# Configuration & Globals
# -----------------------------------------------------------------------------
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LOG_FILE="${SCRIPT_DIR}/setup-llm-lab.log"
VERIFY_ONLY=false
SKIP_GPU=false
SKIP_DOCKER=false
SKIP_LLM_TOOLS=false
ASSUME_YES=false
DRY_RUN=false

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
BOLD='\033[1m'
NC='\033[0m' # No Color

# Test counters
TESTS_TOTAL=0
TESTS_PASSED=0
TESTS_FAILED=0
TESTS_SKIPPED=0

# -----------------------------------------------------------------------------
# Helper Functions
# -----------------------------------------------------------------------------
log() {
    local level="$1"; shift
    local msg="$*"
    local timestamp
    timestamp=$(date '+%Y-%m-%d %H:%M:%S')
    echo -e "${timestamp} [${level}] ${msg}" | tee -a "${LOG_FILE}"
}

info()  { log "INFO"  "${BLUE}$*${NC}"; }
ok()    { log "PASS"  "${GREEN}✓ $*${NC}"; }
warn()  { log "WARN"  "${YELLOW}⚠ $*${NC}"; }
err()   { log "FAIL"  "${RED}✗ $*${NC}"; }
section() {
    echo -e "\n${BOLD}${CYAN}═══════════════════════════════════════════════════════════════${NC}"
    echo -e "${BOLD}${CYAN}  $*${NC}"
    echo -e "${BOLD}${CYAN}═══════════════════════════════════════════════════════════════${NC}\n" | tee -a "${LOG_FILE}"
}

run() {
    if [[ "${DRY_RUN}" == "true" ]]; then
        info "[DRY-RUN] $*"
        return 0
    fi
    eval "$*" 2>&1 | tee -a "${LOG_FILE}"
    return "${PIPESTATUS[0]}"
}

run_sudo() {
    if [[ "${DRY_RUN}" == "true" ]]; then
        info "[DRY-RUN] sudo $*"
        return 0
    fi
    sudo bash -c "$*" 2>&1 | tee -a "${LOG_FILE}"
    return "${PIPESTATUS[0]}"
}

# Test assertion helpers (use $((var+1)) to avoid set -e exit on zero result)
assert_cmd() {
    local cmd="$1"
    local desc="${2:-$cmd}"
    TESTS_TOTAL=$((TESTS_TOTAL + 1))
    if command -v "${cmd}" >/dev/null 2>&1; then
        ok "${desc}"
        TESTS_PASSED=$((TESTS_PASSED + 1))
        return 0
    else
        err "${desc} (command not found: ${cmd})"
        TESTS_FAILED=$((TESTS_FAILED + 1))
        return 1
    fi
}

assert_cmd_output() {
    local cmd="$1"
    local expected_pattern="$2"
    local desc="${3:-$cmd}"
    TESTS_TOTAL=$((TESTS_TOTAL + 1))
    if eval "${cmd}" 2>/dev/null | grep -qE "${expected_pattern}"; then
        ok "${desc}"
        TESTS_PASSED=$((TESTS_PASSED + 1))
        return 0
    else
        err "${desc} (pattern '${expected_pattern}' not found in output)"
        TESTS_FAILED=$((TESTS_FAILED + 1))
        return 1
    fi
}

assert_file_exists() {
    local file="$1"
    local desc="${2:-$file}"
    TESTS_TOTAL=$((TESTS_TOTAL + 1))
    if [[ -f "${file}" ]]; then
        ok "${desc}"
        TESTS_PASSED=$((TESTS_PASSED + 1))
        return 0
    else
        err "${desc} (file not found: ${file})"
        TESTS_FAILED=$((TESTS_FAILED + 1))
        return 1
    fi
}

assert_dir_exists() {
    local dir="$1"
    local desc="${2:-$dir}"
    TESTS_TOTAL=$((TESTS_TOTAL + 1))
    if [[ -d "${dir}" ]]; then
        ok "${desc}"
        TESTS_PASSED=$((TESTS_PASSED + 1))
        return 0
    else
        err "${desc} (directory not found: ${dir})"
        TESTS_FAILED=$((TESTS_FAILED + 1))
        return 1
    fi
}

assert_group_member() {
    local group="$1"
    local user="${2:-$USER}"
    local desc="${3:-User $user in group $group}"
    TESTS_TOTAL=$((TESTS_TOTAL + 1))
    if groups "${user}" | grep -qw "${group}"; then
        ok "${desc}"
        TESTS_PASSED=$((TESTS_PASSED + 1))
        return 0
    else
        err "${desc}"
        TESTS_FAILED=$((TESTS_FAILED + 1))
        return 1
    fi
}

assert_service_active() {
    local service="$1"
    local desc="${2:-Service $service active}"
    TESTS_TOTAL=$((TESTS_TOTAL + 1))
    if systemctl is-active --quiet "${service}" 2>/dev/null; then
        ok "${desc}"
        TESTS_PASSED=$((TESTS_PASSED + 1))
        return 0
    else
        err "${desc} (systemctl is-active ${service} failed)"
        TESTS_FAILED=$((TESTS_FAILED + 1))
        return 1
    fi
}

skip_test() {
    local desc="$1"
    TESTS_TOTAL=$((TESTS_TOTAL + 1))
    TESTS_SKIPPED=$((TESTS_SKIPPED + 1))
    warn "SKIP: ${desc}"
}

print_summary() {
    section "VERIFICATION SUMMARY"
    echo -e "Total tests:    ${TESTS_TOTAL}"
    echo -e "${GREEN}Passed:         ${TESTS_PASSED}${NC}"
    echo -e "${RED}Failed:         ${TESTS_FAILED}${NC}"
    echo -e "${YELLOW}Skipped:        ${TESTS_SKIPPED}${NC}"
    echo ""
    if [[ ${TESTS_FAILED} -eq 0 ]]; then
        ok "All checks passed! 🎉"
        return 0
    else
        err "Some checks failed. Review the log: ${LOG_FILE}"
        return 1
    fi
}

# -----------------------------------------------------------------------------
# OS Detection
# -----------------------------------------------------------------------------
detect_os() {
    if [[ -f /etc/os-release ]]; then
        # shellcheck source=/dev/null
        source /etc/os-release
        OS_ID="${ID}"
        OS_VERSION="${VERSION_ID}"
        OS_CODENAME="${VERSION_CODENAME:-}"
    else
        err "Cannot detect OS (/etc/os-release missing)"
        exit 1
    fi
    info "Detected: ${PRETTY_NAME:-$ID $VERSION_ID}"
}

is_ubuntu() { [[ "${OS_ID}" == "ubuntu" ]]; }
is_fedora() { [[ "${OS_ID}" == "fedora" ]]; }
is_debian_like() { is_ubuntu || [[ "${OS_ID}" == "debian" ]] || [[ "${ID_LIKE:-}" == *"debian"* ]]; }
is_rhel_like() { is_fedora || [[ "${OS_ID}" == "rhel" ]] || [[ "${OS_ID}" == "centos" ]] || [[ "${ID_LIKE:-}" == *"fedora"* ]] || [[ "${ID_LIKE:-}" == *"rhel"* ]]; }

# -----------------------------------------------------------------------------
# Package Manager Wrappers
# -----------------------------------------------------------------------------
pkg_update() {
    if is_debian_like; then
        run_sudo "apt update"
    elif is_rhel_like; then
        run_sudo "dnf check-update || true"
    fi
}

pkg_install() {
    local pkgs=("$@")
    if is_debian_like; then
        run_sudo "apt install -y ${pkgs[*]}"
    elif is_rhel_like; then
        run_sudo "dnf install -y ${pkgs[*]}"
    else
        err "Unsupported package manager for OS: ${OS_ID}"
        return 1
    fi
}

pkg_install_group() {
    if is_debian_like; then
        return 0
    elif is_rhel_like; then
        run_sudo "dnf group install -y $*"
    fi
}

# -----------------------------------------------------------------------------
# Installation Sections
# -----------------------------------------------------------------------------

install_core_tools() {
    section "1. CORE SYSTEM TOOLS"
    
    info "Updating package index..."
    pkg_update
    
    local core_pkgs=(
        build-essential git curl wget ca-certificates gnupg
        software-properties-common apt-transport-https lsb-release
        unzip jq tree ncdu
    )
    
    if is_fedora; then
        core_pkgs=(
            curl wget ca-certificates gnupg2
            dnf-plugins-core unzip jq tree ncdu
        )
        pkg_install_group "C Development Tools and Libraries" "Development Tools"
    fi
    
    info "Installing core packages: ${core_pkgs[*]}"
    pkg_install "${core_pkgs[@]}"
    
    # Verify
    assert_cmd git "git"
    assert_cmd curl "curl"
    assert_cmd wget "wget"
    assert_cmd jq "jq"
    assert_cmd unzip "unzip"
    assert_cmd tree "tree"
    assert_cmd ncdu "ncdu"
}

install_shell_zsh() {
    section "2. SHELL: ZSH + OH MY ZSH"
    
    info "Installing zsh..."
    pkg_install zsh
    
    info "Setting zsh as default shell..."
    local zsh_path
    zsh_path=$(which zsh)
    if [[ "${SHELL}" != "${zsh_path}" ]]; then
        run "chsh -s ${zsh_path}"
        ok "Default shell changed to ${zsh_path} (requires re-login)"
    else
        ok "zsh already default shell"
    fi
    
    info "Installing Oh My Zsh (unattended)..."
    if [[ ! -d "${HOME}/.oh-my-zsh" ]]; then
        RUNZSH=no CHSH=no run sh -c "$(curl -fsSL https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh)"
    else
        info "Oh My Zsh already installed"
    fi
    
    info "Installing extra plugins..."
    local zsh_custom="${ZSH_CUSTOM:-${HOME}/.oh-my-zsh/custom}"
    if [[ ! -d "${zsh_custom}/plugins/zsh-autosuggestions" ]]; then
        run git clone https://github.com/zsh-users/zsh-autosuggestions "${zsh_custom}/plugins/zsh-autosuggestions"
    fi
    if [[ ! -d "${zsh_custom}/plugins/zsh-syntax-highlighting" ]]; then
        run git clone https://github.com/zsh-users/zsh-syntax-highlighting "${zsh_custom}/plugins/zsh-syntax-highlighting"
    fi
    
    # Verify
    assert_cmd zsh "zsh"
    assert_dir_exists "${HOME}/.oh-my-zsh" "Oh My Zsh directory"
    assert_dir_exists "${zsh_custom}/plugins/zsh-autosuggestions" "zsh-autosuggestions plugin"
    assert_dir_exists "${zsh_custom}/plugins/zsh-syntax-highlighting" "zsh-syntax-highlighting plugin"
}

install_docker() {
    section "3. DOCKER ENGINE + COMPOSE PLUGIN"
    
    if [[ "${SKIP_DOCKER}" == "true" ]]; then
        warn "Skipping Docker installation (--skip-docker)"
        skip_test "Docker installation"
        skip_test "Docker daemon"
        skip_test "Docker group membership"
        return
    fi
    
    if is_ubuntu; then
        info "Adding Docker official repository (Ubuntu)..."
        run_sudo "install -m 0755 -d /etc/apt/keyrings"
        run "curl -fsSL https://download.docker.com/linux/ubuntu/gpg | sudo gpg --dearmor -o /etc/apt/keyrings/docker.gpg"
        run "echo \"deb [arch=\$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] https://download.docker.com/linux/ubuntu \$(. /etc/os-release && echo \$VERSION_CODENAME) stable\" | sudo tee /etc/apt/sources.list.d/docker.list > /dev/null"
        pkg_update
        pkg_install docker-ce docker-ce-cli containerd.io docker-compose-plugin
    elif is_fedora; then
        info "Adding Docker official repository (Fedora)..."
        run_sudo "dnf config-manager --add-repo https://download.docker.com/linux/fedora/docker-ce.repo"
        pkg_install docker-ce docker-ce-cli containerd.io docker-compose-plugin
        run_sudo "systemctl enable --now docker"
    fi
    
    info "Adding user to docker group..."
    run_sudo "usermod -aG docker ${USER}"
    
    # Verify (note: group membership requires re-login)
    assert_cmd docker "docker"
    assert_cmd docker-compose "docker-compose (plugin)"
    assert_group_member docker "${USER}" "User in docker group"
    
    if systemctl is-active --quiet docker 2>/dev/null; then
        assert_service_active docker "Docker daemon running"
        info "Testing docker with hello-world..."
        if run docker run --rm hello-world >/dev/null 2>&1; then
            ok "docker run hello-world"
        else
            warn "docker run hello-world failed (may need re-login for group)"
        fi
    else
        warn "Docker service not active (may need: sudo systemctl start docker)"
    fi
}

install_vscode() {
    section "4. EDITOR: VISUAL STUDIO CODE"
    
    if is_ubuntu; then
        info "Adding Microsoft repository..."
        run "wget -qO- https://packages.microsoft.com/keys/microsoft.asc | gpg --dearmor | sudo tee /etc/apt/trusted.gpg.d/packages.microsoft.gpg > /dev/null"
        run "echo \"deb [arch=amd64,arm64,armhf signed-by=/etc/apt/trusted.gpg.d/packages.microsoft.gpg] https://packages.microsoft.com/repos/code stable main\" | sudo tee /etc/apt/sources.list.d/vscode.list > /dev/null"
        pkg_update
        pkg_install code
    elif is_fedora; then
        info "Adding Microsoft repository (Fedora)..."
        run_sudo "rpm --import https://packages.microsoft.com/keys/microsoft.asc"
        run "echo -e \"[code]\nname=Visual Studio Code\nbaseurl=https://packages.microsoft.com/yumrepos/vscode\nenabled=1\ngpgcheck=1\ngpgkey=https://packages.microsoft.com/keys/microsoft.asc\" | sudo tee /etc/yum.repos.d/vscode.repo"
        pkg_install code
    fi
    
    # Install recommended extensions
    info "Installing recommended VS Code extensions..."
    local extensions=(
        ms-python.python
        ms-python.vscode-pylance
        rust-lang.rust-analyzer
        tamasfe.even-better-toml
        redhat.vscode-yaml
        docker.docker
        ms-azuretools.vscode-docker
        github.copilot
        github.copilot-chat
        charliermarsh.ruff
        ms-vscode.cmake-tools
        twxs.cmake
    )
    for ext in "${extensions[@]}"; do
        run "code --install-extension ${ext} --force" || warn "Failed to install ${ext}"
    done
    
    assert_cmd code "VS Code (code)"
}

install_nodejs() {
    section "5. NODE.JS VIA NVM"
    
    info "Installing nvm..."
    if [[ ! -d "${HOME}/.nvm" ]]; then
        run "curl -o- https://raw.githubusercontent.com/nvm-sh/nvm/v0.40.3/install.sh | bash"
    else
        info "nvm already installed"
    fi
    
    # Source nvm for this script
    export NVM_DIR="${HOME}/.nvm"
    # shellcheck source=/dev/null
    [[ -s "${NVM_DIR}/nvm.sh" ]] && source "${NVM_DIR}/nvm.sh"
    
    info "Installing Node.js LTS..."
    run "nvm install --lts"
    run "nvm alias default lts/*"
    
    # Global npm packages
    info "Installing global npm packages..."
    run "npm install -g pnpm yarn typescript tsx @anthropic-ai/claude-code @openai/codex" || warn "Some global npm packages failed"
    
    assert_cmd node "node"
    assert_cmd npm "npm"
    assert_cmd nvm "nvm"
    assert_cmd pnpm "pnpm"
    assert_cmd yarn "yarn"
}

install_python_uv() {
    section "6. PYTHON TOOLCHAIN: UV"
    
    info "Installing uv..."
    if ! command -v uv >/dev/null 2>&1; then
        run "curl -LsSf https://astral.sh/uv/install.sh | sh"
    else
        info "uv already installed"
    fi
    
    # Ensure PATH includes ~/.local/bin
    export PATH="${HOME}/.local/bin:${PATH}"
    
    info "Installing Python 3.12 via uv..."
    run "uv python install 3.12"
    run "uv python pin 3.12"
    
    assert_cmd uv "uv"
    assert_cmd_output "uv --version" "uv [0-9]+" "uv version"
    assert_cmd_output "uv python list" "3.12" "Python 3.12 available in uv"
}

install_rust() {
    section "7. RUST TOOLCHAIN"
    
    info "Installing rustup..."
    if [[ ! -d "${HOME}/.rustup" ]]; then
        run "curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y"
    else
        info "rustup already installed"
    fi
    
    # Source cargo for this script
    export PATH="${HOME}/.cargo/bin:${PATH}"
    
    info "Adding useful components..."
    run "rustup component add rustfmt clippy rust-analyzer"
    run "rustup target add wasm32-unknown-unknown"
    
    info "Installing cargo tools..."
    run "cargo install cargo-edit cargo-watch cargo-audit cargo-outdated" || warn "Some cargo tools failed to install"
    
    assert_cmd rustc "rustc"
    assert_cmd cargo "cargo"
    assert_cmd rustfmt "rustfmt"
    assert_cmd clippy "clippy"
}

install_git_ssh() {
    section "8. GIT & SSH CONFIGURATION"
    
    info "Configuring Git..."
    run "git config --global user.name \"Your Name\""
    run "git config --global user.email \"you@example.com\""
    run "git config --global init.defaultBranch main"
    run "git config --global pull.rebase false"
    run "git config --global core.editor \"code --wait\""
    
    info "Generating SSH key (Ed25519)..."
    if [[ ! -f "${HOME}/.ssh/id_ed25519" ]]; then
        run "ssh-keygen -t ed25519 -C \"you@example.com\" -f ${HOME}/.ssh/id_ed25519 -N \"\""
    else
        info "SSH key already exists"
    fi
    
    info "Starting ssh-agent and adding key..."
    eval "$(ssh-agent -s)" >/dev/null
    run "ssh-add ${HOME}/.ssh/id_ed25519" 2>/dev/null || warn "ssh-add failed (key may have passphrase)"
    
    info "Creating SSH config..."
    mkdir -p "${HOME}/.ssh"
    cat > "${HOME}/.ssh/config" <<'SSHEOF'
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
SSHEOF
    chmod 600 "${HOME}/.ssh/config"
    
    assert_cmd git "git"
    assert_file_exists "${HOME}/.ssh/id_ed25519" "SSH private key"
    assert_file_exists "${HOME}/.ssh/id_ed25519.pub" "SSH public key"
    assert_file_exists "${HOME}/.ssh/config" "SSH config"
}

install_cli_tools() {
    section "9. POWER-USER CLI TOOLKIT"
    
    local cli_pkgs=(tmux neovim fzf ripgrep bat htop btop duf dust eza zoxide fd-find)
    
    info "Installing CLI tools: ${cli_pkgs[*]}"
    pkg_install "${cli_pkgs[@]}"
    
    # Shell integrations (add to .zshrc if not present)
    local zshrc="${HOME}/.zshrc"
    local integrations='
# fzf
source <(fzf --zsh)

# zoxide (smart cd)
eval "$(zoxide init zsh)"

# eza (modern ls)
alias ls="eza --icons --group-directories-first"
alias ll="eza -l --icons --git"
alias lt="eza --tree --icons"

# bat (cat with syntax highlighting)
alias cat="bat --paging=never"

# ripgrep
alias rg="rg --hidden --glob \"!.git\""
'
    if [[ -f "${zshrc}" ]] && ! grep -q "zoxide init zsh" "${zshrc}"; then
        echo "${integrations}" >> "${zshrc}"
        ok "Added shell integrations to .zshrc"
    fi
    
    assert_cmd tmux "tmux"
    assert_cmd nvim "neovim"
    assert_cmd fzf "fzf"
    assert_cmd rg "ripgrep"
    assert_cmd bat "bat"
    assert_cmd htop "htop"
    assert_cmd btop "btop"
    assert_cmd duf "duf"
    assert_cmd dust "dust"
    assert_cmd eza "eza"
    assert_cmd zoxide "zoxide"
    assert_cmd fd "fd (fd-find)"
}

install_gpu_support() {
    section "10. GPU SUPPORT (NVIDIA CUDA / AMD ROCm)"
    
    if [[ "${SKIP_GPU}" == "true" ]]; then
        warn "Skipping GPU setup (--skip-gpu)"
        skip_test "NVIDIA driver"
        skip_test "CUDA toolkit"
        skip_test "NVIDIA Container Toolkit"
        skip_test "AMD ROCm"
        return
    fi
    
    # Detect GPU
    local has_nvidia=false
    local has_amd=false
    if lspci | grep -qi nvidia; then
        has_nvidia=true
        info "NVIDIA GPU detected"
    fi
    if lspci | grep -qi "amd\|advanced micro devices"; then
        has_amd=true
        info "AMD GPU detected"
    fi
    
    if [[ "${has_nvidia}" == "false" && "${has_amd}" == "false" ]]; then
        warn "No NVIDIA or AMD GPU detected, skipping GPU driver installation"
        skip_test "GPU drivers"
        return
    fi
    
    if [[ "${has_nvidia}" == "true" && is_ubuntu ]]; then
        info "Installing NVIDIA driver + CUDA toolkit..."
        pkg_update
        pkg_install nvidia-driver-560 nvidia-cuda-toolkit
        
        info "Installing NVIDIA Container Toolkit..."
        run "curl -fsSL https://nvidia.github.io/libnvidia-container/gpgkey | sudo gpg --dearmor -o /usr/share/keyrings/nvidia-container-toolkit-keyring.gpg"
        run "curl -s -L https://nvidia.github.io/libnvidia-container/stable/deb/nvidia-container-toolkit.list | sed 's#deb https://#deb [signed-by=/usr/share/keyrings/nvidia-container-toolkit-keyring.gpg] https://#g' | sudo tee /etc/apt/sources.list.d/nvidia-container-toolkit.list"
        pkg_update
        pkg_install nvidia-container-toolkit
        run_sudo "nvidia-ctk runtime configure --runtime=docker"
        run_sudo "systemctl restart docker"
        
        assert_cmd nvidia-smi "nvidia-smi"
        assert_cmd nvcc "nvcc (CUDA)"
        assert_cmd_output "nvidia-smi" "NVIDIA-SMI" "nvidia-smi works"
    fi
    
    if [[ "${has_amd}" == "true" && is_ubuntu ]]; then
        info "Installing AMD ROCm..."
        pkg_install rocm
        run_sudo "usermod -aG render,video ${USER}"
        
        assert_cmd rocminfo "rocminfo"
        assert_cmd /opt/rocm/bin/hipcc "hipcc (ROCm)"
    fi
}

install_llm_tools() {
    section "11. LLM-SPECIFIC TOOLING"
    
    if [[ "${SKIP_LLM_TOOLS}" == "true" ]]; then
        warn "Skipping LLM tools (--skip-llm-tools)"
        skip_test "Ollama"
        skip_test "llama.cpp"
        skip_test "Hugging Face Hub CLI"
        return
    fi
    
    # Ollama
    info "Installing Ollama..."
    if ! command -v ollama >/dev/null 2>&1; then
        run "curl -fsSL https://ollama.com/install.sh | sh"
    else
        info "Ollama already installed"
    fi
    
    # llama.cpp via uv tool
    info "Installing llama-cpp-python via uv..."
    export PATH="${HOME}/.local/bin:${PATH}"
    run "uv tool install llama-cpp-python" || warn "llama-cpp-python install failed"
    
    # Hugging Face Hub CLI
    info "Installing Hugging Face Hub CLI..."
    run "uv tool install huggingface_hub[cli]" || warn "huggingface_hub install failed"
    
    # Python ML stack (in a test project)
    info "Setting up Python ML stack with uv..."
    local test_project="${HOME}/llm-lab-test"
    run "rm -rf ${test_project}"
    run "uv init ${test_project} --python 3.12"
    cd "${test_project}"
    run "uv add torch torchvision torchaudio --index-url https://download.pytorch.org/whl/cu124" || warn "PyTorch install failed (CUDA may not be available)"
    run "uv add transformers accelerate datasets tokenizers peft bitsandbytes" || warn "Some ML packages failed"
    run "uv add --dev pytest ruff black isort mypy" || warn "Dev packages failed"
    cd "${HOME}"
    run "rm -rf ${test_project}"
    
    assert_cmd ollama "ollama"
    assert_cmd uv "uv (for llama.cpp)"
    assert_cmd hf "Hugging Face Hub CLI"
}

install_k8s_tools() {
    section "12. KUBERNETES / CONTAINER ORCHESTRATION TOOLS"
    
    # kind
    info "Installing kind..."
    if ! command -v kind >/dev/null 2>&1; then
        run "curl -Lo ./kind https://kind.sigs.k8s.io/dl/v0.27.0/kind-linux-amd64"
        run "chmod +x ./kind"
        run_sudo "mv ./kind /usr/local/bin/kind"
    fi
    
    # kubectl
    info "Installing kubectl..."
    if ! command -v kubectl >/dev/null 2>&1; then
        local k8s_version
        k8s_version=$(curl -L -s https://dl.k8s.io/release/stable.txt)
        run "curl -LO https://dl.k8s.io/release/${k8s_version}/bin/linux/amd64/kubectl"
        run "chmod +x kubectl"
        run_sudo "mv kubectl /usr/local/bin/"
    fi
    
    # Helm
    info "Installing Helm..."
    if ! command -v helm >/dev/null 2>&1; then
        run "curl https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3 | bash"
    fi
    
    # k9s
    info "Installing k9s..."
    if ! command -v k9s >/dev/null 2>&1; then
        run "curl -sS https://webinstall.dev/k9s | bash"
    fi
    
    assert_cmd kind "kind"
    assert_cmd kubectl "kubectl"
    assert_cmd helm "helm"
    assert_cmd k9s "k9s"
}

setup_dotfiles() {
    section "13. DOTFILES STRUCTURE"
    
    local dotfiles_dir="${HOME}/dotfiles"
    info "Creating dotfiles structure at ${dotfiles_dir}..."
    mkdir -p "${dotfiles_dir}/.config/nvim"
    mkdir -p "${dotfiles_dir}/.config/code"
    mkdir -p "${dotfiles_dir}/.ssh"
    
    # Create sample .zshrc
    cat > "${dotfiles_dir}/.zshrc" <<'ZSHEOF'
# LLM Lab dotfiles - sourced by install.sh
export PATH="$HOME/.local/bin:$HOME/.cargo/bin:$PATH"

# Oh My Zsh
export ZSH="$HOME/.oh-my-zsh"
ZSH_THEME="robbyrussell"
plugins=(git docker docker-compose kubectl node npm python uv rust fzf zsh-autosuggestions zsh-syntax-highlighting command-not-found)
source $ZSH/oh-my-zsh.sh

# fzf
source <(fzf --zsh)

# zoxide
eval "$(zoxide init zsh)"

# eza
alias ls='eza --icons --group-directories-first'
alias ll='eza -l --icons --git'
alias lt='eza --tree --icons'

# bat
alias cat='bat --paging=never'

# ripgrep
alias rg='rg --hidden --glob "!.git"'

# uv
alias uvr='uv run'
alias uva='uv add'
alias uvs='uv sync'

# Python
alias py='python3'
alias pip='uv pip'

# Docker
alias d='docker'
alias dc='docker compose'

# Git
alias g='git'
alias gs='git status'
alias ga='git add'
alias gc='git commit'
alias gp='git push'
alias gl='git pull'
ZSHEOF
    
    # Create sample .gitconfig
    cat > "${dotfiles_dir}/.gitconfig" <<'GITEOF'
[user]
    name = Your Name
    email = you@example.com
[init]
    defaultBranch = main
[pull]
    rebase = false
[core]
    editor = code --wait
    autocrlf = input
[alias]
    st = status
    co = checkout
    br = branch
    ci = commit
    lg = log --oneline --graph --decorate --all
GITEOF
    
    # Create install script
    cat > "${dotfiles_dir}/install.sh" <<'INSTALLEOF'
#!/usr/bin/env bash
set -euo pipefail
DOTFILES="$HOME/dotfiles"

ln -sf "$DOTFILES/.zshrc" "$HOME/.zshrc"
ln -sf "$DOTFILES/.gitconfig" "$HOME/.gitconfig"
mkdir -p "$HOME/.ssh" && ln -sf "$DOTFILES/.ssh/config" "$HOME/.ssh/config"
mkdir -p "$HOME/.config" && ln -sf "$DOTFILES/.config/nvim" "$HOME/.config/nvim"

if [[ ! -d "$HOME/.oh-my-zsh" ]]; then
    RUNZSH=no CHSH=no sh -c "$(curl -fsSL https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh)"
fi

echo "Dotfiles linked. Restart shell or run: exec zsh"
INSTALLEOF
    chmod +x "${dotfiles_dir}/install.sh"
    
    assert_dir_exists "${dotfiles_dir}" "dotfiles directory"
    assert_file_exists "${dotfiles_dir}/.zshrc" "dotfiles .zshrc"
    assert_file_exists "${dotfiles_dir}/.gitconfig" "dotfiles .gitconfig"
    assert_file_exists "${dotfiles_dir}/install.sh" "dotfiles install.sh"
}

run_verification() {
    section "14. COMPREHENSIVE VERIFICATION"
    
    info "Running full verification suite..."
    
    # Core
    assert_cmd git "git"
    assert_cmd curl "curl"
    assert_cmd wget "wget"
    assert_cmd jq "jq"
    assert_cmd unzip "unzip"
    assert_cmd tree "tree"
    assert_cmd ncdu "ncdu"
    
    # Shell
    assert_cmd zsh "zsh"
    assert_dir_exists "${HOME}/.oh-my-zsh" "Oh My Zsh"
    
    # Containers
    assert_cmd docker "docker"
    assert_cmd docker-compose "docker-compose"
    if systemctl is-active --quiet docker 2>/dev/null; then
        assert_service_active docker "Docker daemon"
    fi
    
    # Languages
    assert_cmd node "node"
    assert_cmd npm "npm"
    assert_cmd python3 "python3"
    assert_cmd uv "uv"
    assert_cmd rustc "rustc"
    assert_cmd cargo "cargo"
    
    # Python/uv
    assert_cmd_output "uv --version" "uv [0-9]+" "uv version"
    assert_cmd_output "uv python list" "3.12" "Python 3.12 in uv"
    
    # CLI tools
    assert_cmd tmux "tmux"
    assert_cmd nvim "neovim"
    assert_cmd fzf "fzf"
    assert_cmd rg "ripgrep"
    assert_cmd bat "bat"
    assert_cmd htop "htop"
    assert_cmd eza "eza"
    assert_cmd zoxide "zoxide"
    assert_cmd fd "fd"
    
    # Editors
    assert_cmd code "VS Code"
    
    # LLM tools
    assert_cmd ollama "ollama"
    assert_cmd hf "Hugging Face Hub"
    
    # K8s
    assert_cmd kind "kind"
    assert_cmd kubectl "kubectl"
    assert_cmd helm "helm"
    assert_cmd k9s "k9s"
    
    # GPU (if not skipped)
    if [[ "${SKIP_GPU}" != "true" ]]; then
        if lspci | grep -qi nvidia; then
            assert_cmd nvidia-smi "nvidia-smi"
            assert_cmd nvcc "nvcc"
        fi
        if lspci | grep -qi "amd\|advanced micro devices"; then
            assert_cmd rocminfo "rocminfo"
        fi
    fi
    
    # Dotfiles
    assert_dir_exists "${HOME}/dotfiles" "dotfiles directory"
    assert_file_exists "${HOME}/dotfiles/install.sh" "dotfiles install.sh"
    
    # Print summary
    print_summary
}

# -----------------------------------------------------------------------------
# Main
# -----------------------------------------------------------------------------
usage() {
    cat <<EOF
Usage: $0 [OPTIONS]

LLM Lab Environment Bootstrap Script

OPTIONS:
    --verify            Run verification only (no installation)
    --skip-gpu          Skip GPU driver installation
    --skip-docker       Skip Docker installation
    --skip-llm-tools    Skip LLM-specific tools (Ollama, llama.cpp, HF Hub)
    -y, --yes           Assume yes for all prompts
    --dry-run           Show what would be done without executing
    -h, --help          Show this help

EXAMPLES:
    $0                      # Full install + verify
    $0 --verify             # Only run verification checks
    $0 --skip-gpu -y        # Full install without GPU, no prompts
    $0 --dry-run            # Preview actions

LOG FILE: ${LOG_FILE}
EOF
}

parse_args() {
    while [[ $# -gt 0 ]]; do
        case $1 in
            --verify) VERIFY_ONLY=true ;;
            --skip-gpu) SKIP_GPU=true ;;
            --skip-docker) SKIP_DOCKER=true ;;
            --skip-llm-tools) SKIP_LLM_TOOLS=true ;;
            -y|--yes) ASSUME_YES=true ;;
            --dry-run) DRY_RUN=true ;;
            -h|--help) usage; exit 0 ;;
            *) err "Unknown option: $1"; usage; exit 1 ;;
        esac
        shift
    done
}

main() {
    parse_args "$@"
    
    # Initialize log
    echo "=== LLM Lab Setup Started: $(date) ===" > "${LOG_FILE}"
    
    detect_os
    
    if [[ "${VERIFY_ONLY}" == "true" ]]; then
        info "Running in VERIFICATION ONLY mode"
        run_verification
        exit $?
    fi
    
    if [[ "${DRY_RUN}" == "true" ]]; then
        warn "DRY RUN MODE - no changes will be made"
    fi
    
    info "Starting LLM Lab environment setup..."
    info "Log file: ${LOG_FILE}"
    
    # Check sudo access
    if ! sudo -n true 2>/dev/null; then
        info "This script requires sudo access. You may be prompted for your password."
        sudo -v || { err "Sudo access required"; exit 1; }
    fi
    
    # Run installation sections
    install_core_tools
    install_shell_zsh
    install_docker
    install_vscode
    install_nodejs
    install_python_uv
    install_rust
    install_git_ssh
    install_cli_tools
    install_gpu_support
    install_llm_tools
    install_k8s_tools
    setup_dotfiles
    
    # Final verification
    run_verification
    
    # Final message
    section "SETUP COMPLETE"
    info "Log saved to: ${LOG_FILE}"
    info "Next steps:"
    echo "  1. Log out and back in (or run: exec zsh) for shell/group changes"
    echo "  2. Add your SSH public key to GitHub/GitLab:"
    echo "     cat ~/.ssh/id_ed25519.pub"
    echo "  3. Configure Git user:"
    echo "     git config --global user.name \"Your Name\""
    echo "     git config --global user.email \"you@example.com\""
    echo "  4. Test GPU in Docker:"
    echo "     docker run --rm --gpus all nvidia/cuda:12.6-base-ubuntu24.04 nvidia-smi"
    echo "  5. Run dotfiles installer:"
    echo "     ~/dotfiles/install.sh"
    
    if [[ ${TESTS_FAILED} -gt 0 ]]; then
        exit 1
    fi
}

main "$@"