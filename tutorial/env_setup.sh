#!/usr/bin/env bash
set -euo pipefail

# AI Engineering from Scratch — uv-based Environment Setup
# This script sets up the complete development environment using uv.

PYTHON_MIN_MAJOR=3
PYTHON_MIN_MINOR=11
VENV_DIR=".venv"
REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

pass() { echo -e "  ${GREEN}[PASS]${NC} $1"; }
fail() { echo -e "  ${RED}[FAIL]${NC} $1"; }
warn() { echo -e "  ${YELLOW}[WARN]${NC} $1"; }
info() { echo -e "  ${BLUE}[INFO]${NC} $1"; }

cd "$REPO_ROOT"

echo ""
echo "=== AI Engineering from Scratch: uv Environment Setup ==="
echo ""
echo "Repo root: $REPO_ROOT"
echo ""

# Check for uv
if ! command -v uv &> /dev/null; then
    fail "uv not found. Install it first:"
    echo "  curl -LsSf https://astral.sh/uv/install.sh | sh"
    echo "  # or: pipx install uv"
    exit 1
fi
pass "uv found: $(uv --version)"

# Check Python version
PYTHON_CMD=""
for cmd in python3 python; do
    if command -v "$cmd" &> /dev/null; then
        version=$("$cmd" -c 'import sys; print(f"{sys.version_info.major}.{sys.version_info.minor}")' 2>/dev/null || true)
        if [ -n "$version" ]; then
            major=$(echo "$version" | cut -d. -f1)
            minor=$(echo "$version" | cut -d. -f2)
            if [ "$major" -ge "$PYTHON_MIN_MAJOR" ] && [ "$minor" -ge "$PYTHON_MIN_MINOR" ]; then
                PYTHON_CMD="$cmd"
                break
            fi
        fi
    fi
done

if [ -z "$PYTHON_CMD" ]; then
    fail "Python ${PYTHON_MIN_MAJOR}.${PYTHON_MIN_MINOR}+ not found"
    echo ""
    echo "Install Python ${PYTHON_MIN_MAJOR}.${PYTHON_MIN_MINOR}+ via uv:"
    echo "  uv python install 3.12"
    exit 1
fi
pass "Python: $($PYTHON_CMD --version)"

echo ""
echo "--- Creating virtual environment ---"
echo ""

if [ -d "$VENV_DIR" ]; then
    warn "Existing $VENV_DIR found. Reusing it."
else
    uv venv "$VENV_DIR" --python "$PYTHON_CMD"
    pass "Created $VENV_DIR"
fi

# Activate venv
if [ -f "$VENV_DIR/bin/activate" ]; then
    # shellcheck source=/dev/null
    source "$VENV_DIR/bin/activate"
elif [ -f "$VENV_DIR/Scripts/activate" ]; then
    # shellcheck source=/dev/null
    source "$VENV_DIR/Scripts/activate"
else
    fail "Could not find activation script in $VENV_DIR"
    exit 1
fi
pass "Activated virtual environment"

VENV_PYTHON="$(which python)"
if [[ "$VENV_PYTHON" != *"$VENV_DIR"* ]]; then
    fail "Python is not running from the venv: $VENV_PYTHON"
    exit 1
fi
pass "Python path: $VENV_PYTHON"

echo ""
echo "--- Installing project dependencies (with dev extras) ---"
echo ""

# Install package in editable mode with dev dependencies
uv pip install -e ".[dev]"
pass "Installed project with dev dependencies"

echo ""
echo "--- Installing optional dependency groups ---"
echo ""

# Offer to install optional groups
for group in eval serve data; do
    read -rp "  Install [$group] dependencies? [y/N] " -n 1 REPLY
    echo
    if [[ "$REPLY" =~ ^[Yy]$ ]]; then
        uv pip install -e ".[$group]"
        pass "Installed [$group] dependencies"
    fi
done

echo ""
echo "--- Verifying installation ---"
echo ""

FAILURES=0
verify_package() {
    local pkg=$1
    local import_name=${2:-$1}
    if python -c "import $import_name; print(f'  $pkg: {getattr($import_name, \"__version__\", \"unknown\")}')" 2>/dev/null; then
        return 0
    else
        fail "$pkg"
        FAILURES=$((FAILURES + 1))
        return 1
    fi
}

verify_package "numpy" "numpy"
verify_package "torch" "torch"
verify_package "transformers" "transformers"
verify_package "accelerate" "accelerate"
verify_package "datasets" "datasets"
verify_package "pandas" "pandas"
verify_package "jupyter" "jupyter_core"

echo ""
python -c "
import numpy as np
a = np.random.randn(3, 3)
b = np.random.randn(3, 3)
c = a @ b
print(f'  Matrix multiply check: ({a.shape}) @ ({b.shape}) = ({c.shape})')
"
pass "NumPy operations working"

if python -c "import torch" 2>/dev/null; then
    TORCH_VERSION=$(python -c "import torch; print(torch.__version__)")
    CUDA_AVAIL=$(python -c "import torch; print(torch.cuda.is_available())")
    pass "PyTorch $TORCH_VERSION (CUDA: $CUDA_AVAIL)"
else
    warn "PyTorch not available"
fi

echo ""
echo "=== Summary ==="
echo ""
echo "  Repo root:    $REPO_ROOT"
echo "  Venv:         $REPO_ROOT/$VENV_DIR"
echo "  Python:       $(python --version)"
echo "  uv:           $(uv --version)"
echo "  Package:      llm-lab (editable)"
echo ""

if [ "$FAILURES" -gt 0 ]; then
    fail "$FAILURES package(s) failed verification"
    exit 1
else
    pass "All checks passed"
    echo ""
    echo "Activate this environment in future sessions:"
    echo ""
    echo "  source $REPO_ROOT/$VENV_DIR/bin/activate"
    echo ""
    echo "Run the CLI:"
    echo ""
    echo "  llm-lab"
    echo ""
    echo "Start Jupyter Lab:"
    echo ""
    echo "  jupyter lab"
    echo ""
fi