#!/usr/bin/env bash
# ==============================================================================
# ComfyUI + MiniMax H3 (INT8) One-Click Deployment Script
# Target: NVIDIA L4 (24GB VRAM) / RTX 3090 / RTX 4090 / Linux GPU Servers & Colab
#
# One-command usage:
#   bash <(curl -fsSL https://raw.githubusercontent.com/abbottyanginchina/comfyui-minimax-h3/main/deploy.sh)
#
# With options (e.g. mainland China mirror):
#   bash <(curl -fsSL https://raw.githubusercontent.com/abbottyanginchina/comfyui-minimax-h3/main/deploy.sh) --mirror modelscope
# ==============================================================================

set -Eeuo pipefail

# ----------------------------- Defaults ---------------------------------------
if [[ -d "/content" && -w "/content" ]]; then
  DEFAULT_WORKSPACE="/content/ComfyUI"
else
  DEFAULT_WORKSPACE="${HOME}/ComfyUI"
fi

WORKSPACE="${WORKSPACE:-$DEFAULT_WORKSPACE}"
H3_VARIANT="${H3_VARIANT:-fl2va}"                 # fl2va | ref2va | both | none
H3_QUANT="${H3_QUANT:-int8_convrot}"              # int8_convrot | w6a8 | fp8_scaled
H3_TEXT_ENCODER="${H3_TEXT_ENCODER:-nvfp4_awq}"   # nvfp4_awq | int8_convrot
H3_TURBO="${H3_TURBO:-1}"                         # 1 = download official turbo LoRA, 0 = skip
MODEL_MIRROR="${MODEL_MIRROR:-hf}"                # hf | hf-mirror | modelscope
TUNNEL_MODE="${TUNNEL_MODE:-cloudflared}"         # cloudflared | localtunnel | none
COMFYUI_PORT="${COMFYUI_PORT:-8188}"
INSTALL_MANAGER="${INSTALL_MANAGER:-1}"           # 1 = install ComfyUI-Manager, 0 = skip
UPDATE_COMFYUI="${UPDATE_COMFYUI:-1}"             # 1 = git pull if exists, 0 = skip
USE_VENV="${USE_VENV:-0}"                         # 1 = create/use .venv inside workspace
INSTALL_ONLY="${INSTALL_ONLY:-0}"                 # 1 = install & download only, don't start
DRY_RUN="${DRY_RUN:-0}"                           # 1 = print plan & URLs without executing
EXTRA_MODELS_FILE="${EXTRA_MODELS_FILE:-}"
HF_TOKEN="${HF_TOKEN:-}"
CIVITAI_API_TOKEN="${CIVITAI_API_TOKEN:-}"
COMFYUI_EXTRA_ARGS="${COMFYUI_EXTRA_ARGS:-}"

# Safe script directory detection (works even when piped via curl | bash)
SCRIPT_DIR=""
if [[ -n "${BASH_SOURCE[0]:-}" && -f "${BASH_SOURCE[0]}" ]]; then
  SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
fi
if [[ -z "$EXTRA_MODELS_FILE" && -n "$SCRIPT_DIR" && -f "${SCRIPT_DIR}/extra_models.txt" ]]; then
  EXTRA_MODELS_FILE="${SCRIPT_DIR}/extra_models.txt"
fi

# ----------------------------- Logging ----------------------------------------
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
BOLD='\033[1m'
NC='\033[0m'

info() { echo -e "${BLUE}[INFO]${NC} $*"; }
ok()   { echo -e "${GREEN}[OK]${NC}   $*"; }
warn() { echo -e "${YELLOW}[WARN]${NC} $*"; }
err()  { echo -e "${RED}[ERR]${NC}  $*" >&2; }
step() { echo -e "\n${CYAN}${BOLD}==> $*${NC}"; }

# ----------------------------- Usage ------------------------------------------
usage() {
  cat <<'EOF'
ComfyUI + MiniMax H3 (INT8) One-Click Deployer

Usage:
  deploy.sh [OPTIONS]

Options:
  --dir <path>                 ComfyUI install directory (default: /content/ComfyUI or ~/ComfyUI)
  --variant <mode>             MiniMax H3 model set: fl2va | ref2va | both | none (default: fl2va)
                                 fl2va  = Text-to-Video + Image/First-Last-Frame-to-Video (~40 GB)
                                 ref2va = Reference-to-Video (~40 GB)
                                 both   = fl2va + ref2va (~61 GB)
                                 none   = ComfyUI only, skip MiniMax H3 weights
  --quant <type>               Diffusion weight quantization (default: int8_convrot)
                                 int8_convrot = 19.5 GB (Recommended for L4 24GB + PyTorch cu130)
                                 w6a8         = 14.9 GB (Smaller VRAM footprint)
                                 fp8_scaled   = 19.5 GB (Fallback if cu130 is unavailable)
  --text-encoder <type>        Qwen3-VL-32B text encoder quant (default: nvfp4_awq)
                                 nvfp4_awq    = 14.6 GB (Official default, fits 24GB L4; no Blackwell needed)
                                 int8_convrot = 25.3 GB (Higher VRAM / CPU offload)
  --mirror <source>            Model download source: hf | hf-mirror | modelscope (default: hf)
  --no-turbo                   Skip downloading MiniMax H3 Turbo LoRAs
  --tunnel <mode>              Public access tunnel: cloudflared | localtunnel | none (default: cloudflared)
  --port <port>                ComfyUI listen port (default: 8188)
  --extra-models <file>        Optional file listing extra models (<subdir> <url> [filename])
  --no-manager                 Skip installing ComfyUI-Manager custom node
  --no-update                  Do not run git pull if ComfyUI already exists
  --venv                       Create and use a Python virtual environment inside ComfyUI
  --install-only               Install dependencies & download models without starting ComfyUI
  --dry-run                    Print planned actions and download URLs without modifying anything
  -h, --help                   Show this help message

Environment Variables:
  HF_TOKEN                     Hugging Face access token (optional)
  CIVITAI_API_TOKEN            Civitai API token (optional, for extra_models.txt)
  COMFYUI_EXTRA_ARGS           Extra CLI arguments forwarded to ComfyUI main.py

Examples:
  # Default L4 24GB MiniMax H3 INT8 setup + Cloudflare Tunnel:
  bash deploy.sh

  # Mainland China mirror (ModelScope) + no tunnel (direct server IP:8188):
  bash deploy.sh --mirror modelscope --tunnel none

  # Preview download URLs & disk requirements without downloading:
  bash deploy.sh --dry-run
EOF
}

# ----------------------------- Parse Args -------------------------------------
while [[ $# -gt 0 ]]; do
  case "$1" in
    --dir)           WORKSPACE="$2"; shift 2 ;;
    --variant)       H3_VARIANT="$2"; shift 2 ;;
    --quant)         H3_QUANT="$2"; shift 2 ;;
    --text-encoder)  H3_TEXT_ENCODER="$2"; shift 2 ;;
    --mirror)        MODEL_MIRROR="$2"; shift 2 ;;
    --no-turbo)      H3_TURBO=0; shift ;;
    --tunnel)        TUNNEL_MODE="$2"; shift 2 ;;
    --port)          COMFYUI_PORT="$2"; shift 2 ;;
    --extra-models)  EXTRA_MODELS_FILE="$2"; shift 2 ;;
    --no-manager)    INSTALL_MANAGER=0; shift ;;
    --no-update)     UPDATE_COMFYUI=0; shift ;;
    --venv)          USE_VENV=1; shift ;;
    --install-only)  INSTALL_ONLY=1; shift ;;
    --dry-run)       DRY_RUN=1; shift ;;
    -h|--help)       usage; exit 0 ;;
    *)               err "Unknown option: $1"; usage; exit 1 ;;
  esac
done

# Validate choices
case "$H3_VARIANT" in fl2va|ref2va|both|none) ;; *) err "Invalid --variant: $H3_VARIANT"; exit 1 ;; esac
case "$H3_QUANT" in int8_convrot|w6a8|fp8_scaled) ;; *) err "Invalid --quant: $H3_QUANT"; exit 1 ;; esac
case "$H3_TEXT_ENCODER" in nvfp4_awq|int8_convrot) ;; *) err "Invalid --text-encoder: $H3_TEXT_ENCODER"; exit 1 ;; esac
case "$MODEL_MIRROR" in hf|hf-mirror|modelscope) ;; *) err "Invalid --mirror: $MODEL_MIRROR"; exit 1 ;; esac
case "$TUNNEL_MODE" in cloudflared|localtunnel|none) ;; *) err "Invalid --tunnel: $TUNNEL_MODE"; exit 1 ;; esac

# ----------------------------- Helpers ----------------------------------------
SUDO=""
if [[ "${EUID:-$(id -u)}" -ne 0 ]] && command -v sudo >/dev/null 2>&1; then
  SUDO="sudo"
fi

run_cmd() {
  if [[ "$DRY_RUN" -eq 1 ]]; then
    echo -e "${YELLOW}[DRY-RUN]${NC} $*"
  else
    "$@"
  fi
}

model_base_url() {
  case "$MODEL_MIRROR" in
    hf)         echo "https://huggingface.co/Comfy-Org/MiniMax-H3/resolve/main" ;;
    hf-mirror)  echo "https://hf-mirror.com/Comfy-Org/MiniMax-H3/resolve/main" ;;
    modelscope) echo "https://modelscope.cn/models/Comfy-Org/MiniMax-H3/resolve/master" ;;
  esac
}

estimate_disk_gb() {
  if [[ "$H3_VARIANT" == "none" ]]; then
    echo 5
    return
  fi
  local diff_gb=20
  [[ "$H3_QUANT" == "w6a8" ]] && diff_gb=15
  local te_gb=15
  [[ "$H3_TEXT_ENCODER" == "int8_convrot" ]] && te_gb=26
  local base_gb=$((te_gb + 4)) # VAEs (3.2GB) + latent upscaler (0.64GB)
  local turbo_gb=0
  [[ "$H3_TURBO" -eq 1 ]] && turbo_gb=2
  case "$H3_VARIANT" in
    fl2va|ref2va) echo $((base_gb + diff_gb + turbo_gb)) ;;
    both)         echo $((base_gb + diff_gb * 2 + turbo_gb * 2)) ;;
  esac
}

# ----------------------------- Step 1: Pre-flight -----------------------------
step "1/6 Hardware & Environment Check"

info "Workspace:     ${WORKSPACE}"
info "Variant:       ${H3_VARIANT} | Diffusion Quant: ${H3_QUANT} | Text Encoder: ${H3_TEXT_ENCODER}"
info "Turbo LoRA:    $([[ "$H3_TURBO" -eq 1 ]] && echo "enabled" || echo "disabled") | Mirror: ${MODEL_MIRROR}"
info "Tunnel:        ${TUNNEL_MODE} | Port: ${COMFYUI_PORT}"

if command -v nvidia-smi >/dev/null 2>&1; then
  GPU_INFO="$(nvidia-smi --query-gpu=name,memory.total,driver_version --format=csv,noheader | head -n 1 || true)"
  ok "GPU detected: ${GPU_INFO}"
  VRAM_MB="$(nvidia-smi --query-gpu=memory.total --format=csv,noheader,nounits | head -n 1 | tr -d ' ' || echo 0)"
  if [[ "${VRAM_MB:-0}" -gt 0 && "${VRAM_MB:-0}" -lt 20000 && "$H3_VARIANT" != "none" && "$H3_QUANT" != "w6a8" ]]; then
    warn "GPU VRAM is ${VRAM_MB} MiB (< 20 GB). Consider using --quant w6a8 for tighter VRAM."
  fi
else
  warn "nvidia-smi not found. Make sure you are running on a CUDA GPU machine."
fi

NEED_GB="$(estimate_disk_gb)"
CHECK_PATH="$(dirname "$WORKSPACE")"
[[ -d "$WORKSPACE" ]] && CHECK_PATH="$WORKSPACE"
mkdir -p "$CHECK_PATH" 2>/dev/null || true
AVAIL_GB="$(df -BG "$CHECK_PATH" 2>/dev/null | awk 'NR==2 {gsub(/G/,"",$4); print $4}' || echo 0)"
info "Disk space:    ${AVAIL_GB} GB available (estimated needed: ~${NEED_GB} GB)"
if [[ "${AVAIL_GB:-0}" -gt 0 && "${AVAIL_GB:-0}" -lt "$NEED_GB" ]]; then
  warn "Available disk space (${AVAIL_GB} GB) may be insufficient for ~${NEED_GB} GB of models!"
fi

# ----------------------------- Step 2: System Deps ----------------------------
step "2/6 Installing System Dependencies (git, aria2, curl, ffmpeg, tunnel)"

install_apt_packages() {
  local pkgs=()
  command -v git    >/dev/null 2>&1 || pkgs+=(git)
  command -v curl   >/dev/null 2>&1 || pkgs+=(curl)
  command -v wget   >/dev/null 2>&1 || pkgs+=(wget)
  command -v aria2c >/dev/null 2>&1 || pkgs+=(aria2)
  command -v ffmpeg >/dev/null 2>&1 || pkgs+=(ffmpeg)

  if [[ ${#pkgs[@]} -gt 0 ]]; then
    if command -v apt-get >/dev/null 2>&1; then
      info "Installing apt packages: ${pkgs[*]}"
      run_cmd $SUDO apt-get update -qq
      run_cmd $SUDO env DEBIAN_FRONTEND=noninteractive apt-get install -y -qq "${pkgs[@]}"
    else
      warn "apt-get not found; please ensure these tools are installed: ${pkgs[*]}"
    fi
  else
    ok "Core CLI tools already installed (git, curl, wget, aria2c, ffmpeg)."
  fi
}

install_cloudflared() {
  if command -v cloudflared >/dev/null 2>&1; then
    ok "cloudflared already installed: $(cloudflared --version 2>&1 | head -n 1)"
    return
  fi
  local arch="amd64"
  case "$(uname -m)" in
    aarch64|arm64) arch="arm64" ;;
    x86_64|amd64)  arch="amd64" ;;
    *)             warn "Unsupported arch $(uname -m) for cloudflared"; return ;;
  esac
  local bin_dir="/usr/local/bin"
  if [[ ! -w "$bin_dir" && -z "$SUDO" ]]; then
    bin_dir="${HOME}/.local/bin"
    mkdir -p "$bin_dir"
    export PATH="${bin_dir}:${PATH}"
  fi
  local url="https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-linux-${arch}"
  info "Downloading cloudflared (${arch}) -> ${bin_dir}/cloudflared"
  if [[ "$DRY_RUN" -eq 1 ]]; then
    echo -e "${YELLOW}[DRY-RUN]${NC} curl -fsSL ${url} -o ${bin_dir}/cloudflared && chmod +x ${bin_dir}/cloudflared"
  else
    local tmp_bin
    tmp_bin="$(mktemp)"
    curl -fsSL "$url" -o "$tmp_bin"
    chmod +x "$tmp_bin"
    $SUDO mv "$tmp_bin" "${bin_dir}/cloudflared"
    ok "cloudflared installed."
  fi
}

install_localtunnel() {
  if command -v lt >/dev/null 2>&1; then
    ok "localtunnel already installed."
    return
  fi
  if ! command -v npm >/dev/null 2>&1; then
    warn "npm not found; installing nodejs/npm via apt-get..."
    run_cmd $SUDO apt-get update -qq
    run_cmd $SUDO apt-get install -y -qq nodejs npm
  fi
  info "Installing localtunnel globally via npm..."
  run_cmd $SUDO npm install -g localtunnel
}

install_apt_packages
case "$TUNNEL_MODE" in
  cloudflared) install_cloudflared ;;
  localtunnel) install_localtunnel ;;
  none)        info "Tunnel disabled (--tunnel none)." ;;
esac

# ----------------------------- Step 3: ComfyUI Setup --------------------------
step "3/6 Setting Up ComfyUI & Python Environment"

if [[ -d "${WORKSPACE}/.git" ]]; then
  ok "ComfyUI repo already exists at ${WORKSPACE}."
  if [[ "$UPDATE_COMFYUI" -eq 1 ]]; then
    info "Updating ComfyUI (git pull)..."
    run_cmd git -C "$WORKSPACE" pull --ff-only || warn "git pull failed (local modifications?); continuing."
  fi
else
  info "Cloning ComfyUI into ${WORKSPACE}..."
  run_cmd mkdir -p "$(dirname "$WORKSPACE")"
  run_cmd git clone --depth 1 https://github.com/comfyanonymous/ComfyUI.git "$WORKSPACE"
fi

# Resolve Python interpreter
PYTHON_BIN="$(command -v python3)"
if [[ "$USE_VENV" -eq 1 ]]; then
  VENV_DIR="${WORKSPACE}/.venv"
  if [[ ! -d "$VENV_DIR" ]]; then
    info "Creating Python venv at ${VENV_DIR}..."
    run_cmd "$PYTHON_BIN" -m venv "$VENV_DIR"
  fi
  PYTHON_BIN="${VENV_DIR}/bin/python"
fi

pip_install() {
  if command -v uv >/dev/null 2>&1; then
    if [[ "$USE_VENV" -eq 1 ]]; then
      run_cmd uv pip install --python "$PYTHON_BIN" "$@"
    else
      run_cmd uv pip install --system --python "$PYTHON_BIN" "$@"
    fi
  else
    run_cmd "$PYTHON_BIN" -m pip install --no-cache-dir "$@"
  fi
}

# Check PyTorch + CUDA status
TORCH_STATUS="missing"
if [[ "$DRY_RUN" -eq 0 ]] && "$PYTHON_BIN" -c "import torch; assert torch.cuda.is_available()" >/dev/null 2>&1; then
  TORCH_INFO="$("$PYTHON_BIN" -c "import torch; print(f'{torch.__version__} (CUDA {torch.version.cuda})')")"
  TORCH_CUDA="$("$PYTHON_BIN" -c "import torch; print(torch.version.cuda or '')")"
  ok "PyTorch with CUDA already installed: ${TORCH_INFO}"
  TORCH_STATUS="ok"
  if [[ "$H3_QUANT" == "int8_convrot" && -n "$TORCH_CUDA" ]]; then
    CUDA_MAJOR="${TORCH_CUDA%%.*}"
    if [[ "${CUDA_MAJOR:-0}" -lt 13 ]]; then
      warn "Detected PyTorch CUDA ${TORCH_CUDA}. Comfy-Org recommends PyTorch cu130 for int8_convrot."
      warn "If you hit int8_convrot kernel errors, upgrade PyTorch to cu130 or use --quant fp8_scaled."
    fi
  fi
elif [[ "$DRY_RUN" -eq 1 ]]; then
  info "[DRY-RUN] Would check PyTorch CUDA and install cu130 wheels if missing."
fi

if [[ "$TORCH_STATUS" == "missing" && "$DRY_RUN" -eq 0 ]]; then
  info "Installing PyTorch with CUDA 13.0 (cu130, recommended for MiniMax H3 int8_convrot)..."
  pip_install torch torchvision torchaudio --index-url https://download.pytorch.org/whl/cu130 || {
    warn "cu130 wheel install failed; falling back to cu128..."
    pip_install torch torchvision torchaudio --index-url https://download.pytorch.org/whl/cu128
  }
fi

# Install ComfyUI requirements without overwriting existing CUDA PyTorch
info "Installing ComfyUI requirements..."
if [[ "$DRY_RUN" -eq 1 ]]; then
  echo -e "${YELLOW}[DRY-RUN]${NC} Install filtered ${WORKSPACE}/requirements.txt (preserving installed CUDA torch)"
else
  # Ensure torchvision exists (matching installed torch if missing)
  if ! "$PYTHON_BIN" -c "import torchvision" >/dev/null 2>&1; then
    pip_install torchvision --index-url https://download.pytorch.org/whl/cu130 || pip_install torchvision
  fi
  FILTERED_REQ="$(mktemp)"
  grep -Ev '^[[:space:]]*(torch|torchvision|torchaudio)([[:space:]]|[<>=!~]|$)' "${WORKSPACE}/requirements.txt" > "$FILTERED_REQ"
  pip_install -r "$FILTERED_REQ"
  rm -f "$FILTERED_REQ"
  ok "ComfyUI Python dependencies installed."
fi

# ----------------------------- Step 4: Custom Nodes ---------------------------
step "4/6 Installing Custom Nodes"

install_custom_node() {
  local repo_url="$1"
  local name
  name="$(basename "$repo_url" .git)"
  local target="${WORKSPACE}/custom_nodes/${name}"
  if [[ -d "${target}/.git" ]]; then
    ok "Custom node already exists: ${name}"
    if [[ "$UPDATE_COMFYUI" -eq 1 ]]; then
      run_cmd git -C "$target" pull --ff-only || true
    fi
  else
    info "Cloning custom node: ${name}..."
    run_cmd mkdir -p "${WORKSPACE}/custom_nodes"
    run_cmd git clone --depth 1 "$repo_url" "$target"
  fi
  if [[ "$DRY_RUN" -eq 0 && -f "${target}/requirements.txt" ]]; then
    info "Installing requirements for ${name}..."
    pip_install -r "${target}/requirements.txt" || warn "Some requirements for ${name} failed; continuing."
  fi
}

if [[ "$INSTALL_MANAGER" -eq 1 ]]; then
  install_custom_node "https://github.com/Comfy-Org/ComfyUI-Manager.git"
else
  info "Skipping ComfyUI-Manager (--no-manager)."
fi

# ----------------------------- Step 5: Models & Workflows ---------------------
step "5/6 Downloading MiniMax H3 Models & Workflows"

download_file() {
  local url="$1"
  local dest_dir="$2"
  local filename="${3:-}"

  if [[ -z "$filename" ]]; then
    filename="$(basename "${url%%\?*}")"
  fi

  local dest_path="${dest_dir}/${filename}"

  if [[ "$DRY_RUN" -eq 1 ]]; then
    echo -e "${YELLOW}[DRY-RUN]${NC} ${url}\n           -> ${dest_path}"
    return 0
  fi

  mkdir -p "$dest_dir"

  # Skip if complete file already exists (no .aria2 partial control file)
  if [[ -f "$dest_path" && ! -f "${dest_path}.aria2" && -s "$dest_path" ]]; then
    ok "Already exists, skipping: ${dest_path}"
    return 0
  fi

  local final_url="$url"
  local -a aria_headers=()
  if [[ "$url" == *"huggingface.co"* || "$url" == *"hf-mirror.com"* ]]; then
    if [[ -n "$HF_TOKEN" ]]; then
      aria_headers+=(--header="Authorization: Bearer ${HF_TOKEN}")
    fi
  elif [[ "$url" == *"civitai.com"* && -n "$CIVITAI_API_TOKEN" && "$url" != *"token="* ]]; then
    if [[ "$url" == *"?"* ]]; then
      final_url="${url}&token=${CIVITAI_API_TOKEN}"
    else
      final_url="${url}?token=${CIVITAI_API_TOKEN}"
    fi
  fi

  info "Downloading ${filename} -> ${dest_dir}/"
  if command -v aria2c >/dev/null 2>&1; then
    aria2c \
      --console-log-level=warn \
      --summary-interval=15 \
      --file-allocation=none \
      --auto-file-renaming=false \
      -c -x 16 -s 16 -k 1M \
      "${aria_headers[@]}" \
      -d "$dest_dir" \
      -o "$filename" \
      "$final_url"
  else
    local -a curl_headers=()
    if [[ -n "$HF_TOKEN" && ( "$url" == *"huggingface.co"* || "$url" == *"hf-mirror.com"* ) ]]; then
      curl_headers+=(-H "Authorization: Bearer ${HF_TOKEN}")
    fi
    curl -fL -C - "${curl_headers[@]}" -o "$dest_path" "$final_url"
  fi
  ok "Downloaded: ${filename}"
}

download_minimax_h3() {
  if [[ "$H3_VARIANT" == "none" ]]; then
    info "Skipping MiniMax H3 models (--variant none)."
    return 0
  fi

  local base
  base="$(model_base_url)"

  # 1. Diffusion model(s)
  if [[ "$H3_VARIANT" == "fl2va" || "$H3_VARIANT" == "both" ]]; then
    local f="minimax_h3_fl2va_pruned_${H3_QUANT}.safetensors"
    download_file "${base}/diffusion_models/${f}" "${WORKSPACE}/models/diffusion_models" "$f"
  fi
  if [[ "$H3_VARIANT" == "ref2va" || "$H3_VARIANT" == "both" ]]; then
    local f="minimax_h3_ref2va_pruned_${H3_QUANT}.safetensors"
    download_file "${base}/diffusion_models/${f}" "${WORKSPACE}/models/diffusion_models" "$f"
  fi

  # 2. Text encoder (Qwen3-VL-32B)
  local te_file="qwen3vl_32b_minimax_h3_${H3_TEXT_ENCODER}.safetensors"
  download_file "${base}/text_encoders/${te_file}" "${WORKSPACE}/models/text_encoders" "$te_file"

  # 3. Video + Audio VAEs
  download_file "${base}/vae/minimax_h3_video_vae_int8_convrot.safetensors" "${WORKSPACE}/models/vae" "minimax_h3_video_vae_int8_convrot.safetensors"
  download_file "${base}/vae/minimax_h3_audio_vae_fp32.safetensors"         "${WORKSPACE}/models/vae" "minimax_h3_audio_vae_fp32.safetensors"

  # 4. Latent upscaler (required by official MiniMax H3 templates even when upscaling is off)
  download_file "${base}/latent_upscale_models/minimax_h3_latent_upscaler_3d_v1_bf16.safetensors" \
    "${WORKSPACE}/models/latent_upscale_models" \
    "minimax_h3_latent_upscaler_3d_v1_bf16.safetensors"

  # 5. Turbo LoRAs (optional, enabled by default for fast 8-step / 4-step generation)
  if [[ "$H3_TURBO" -eq 1 ]]; then
    if [[ "$H3_VARIANT" == "fl2va" || "$H3_VARIANT" == "both" ]]; then
      download_file "${base}/loras/minimax_h3_fl2v_turbo_8step_v1.0_comfyui_bf16.safetensors" \
        "${WORKSPACE}/models/loras" \
        "minimax_h3_fl2v_turbo_8step_v1.0_comfyui_bf16.safetensors"
    fi
    if [[ "$H3_VARIANT" == "ref2va" || "$H3_VARIANT" == "both" ]]; then
      download_file "${base}/loras/minimax_h3_ref2v_turbo_4step_v0.1_comfyui_bf16.safetensors" \
        "${WORKSPACE}/models/loras" \
        "minimax_h3_ref2v_turbo_4step_v0.1_comfyui_bf16.safetensors"
    fi
  fi
}

download_official_workflows() {
  local wf_dir="${WORKSPACE}/user/default/workflows"
  local wf_base="https://raw.githubusercontent.com/Comfy-Org/workflow_templates/main/templates"
  local -a wf_list=()
  case "$H3_VARIANT" in
    fl2va)  wf_list=(video_minimax_h3_t2v.json video_minimax_h3_i2v.json) ;;
    ref2va) wf_list=(video_minimax_h3_r2v.json) ;;
    both)   wf_list=(video_minimax_h3_t2v.json video_minimax_h3_i2v.json video_minimax_h3_r2v.json) ;;
    none)   return 0 ;;
  esac
  for wf in "${wf_list[@]}"; do
    download_file "${wf_base}/${wf}" "$wf_dir" "$wf" || warn "Could not download workflow ${wf} (you can still use built-in Template Library)."
  done
}

download_extra_models() {
  if [[ -z "$EXTRA_MODELS_FILE" ]]; then
    return 0
  fi
  if [[ ! -f "$EXTRA_MODELS_FILE" ]]; then
    warn "Extra models file not found: ${EXTRA_MODELS_FILE}"
    return 0
  fi
  info "Processing extra models list: ${EXTRA_MODELS_FILE}"
  while IFS= read -r line || [[ -n "$line" ]]; do
    line="${line%%#*}"
    line="$(echo "$line" | xargs || true)"
    [[ -z "$line" ]] && continue
    read -r subdir url fname <<< "$line"
    [[ -z "${subdir:-}" || -z "${url:-}" ]] && continue
    download_file "$url" "${WORKSPACE}/models/${subdir}" "${fname:-}"
  done < "$EXTRA_MODELS_FILE"
}

download_minimax_h3
download_official_workflows
download_extra_models

# ----------------------------- Step 6: Launcher -------------------------------
step "6/6 Generating Reusable Launcher & Starting ComfyUI"

LAUNCHER_PATH="${WORKSPACE}/start_comfyui.sh"

write_launcher() {
  if [[ "$DRY_RUN" -eq 1 ]]; then
    echo -e "${YELLOW}[DRY-RUN]${NC} Generate launcher script at ${LAUNCHER_PATH}"
    return 0
  fi

  cat > "$LAUNCHER_PATH" <<EOF
#!/usr/bin/env bash
set -Eeuo pipefail

WORKSPACE="${WORKSPACE}"
PYTHON_BIN="${PYTHON_BIN}"
PORT="\${COMFYUI_PORT:-${COMFYUI_PORT}}"
TUNNEL="\${TUNNEL_MODE:-${TUNNEL_MODE}}"
EXTRA_ARGS="\${COMFYUI_EXTRA_ARGS:-${COMFYUI_EXTRA_ARGS}}"

while [[ \$# -gt 0 ]]; do
  case "\$1" in
    --port)   PORT="\$2"; shift 2 ;;
    --tunnel) TUNNEL="\$2"; shift 2 ;;
    *)        EXTRA_ARGS="\${EXTRA_ARGS} \$1"; shift ;;
  esac
done

TUNNEL_PID=""
cleanup() {
  if [[ -n "\${TUNNEL_PID}" ]] && kill -0 "\${TUNNEL_PID}" 2>/dev/null; then
    kill "\${TUNNEL_PID}" 2>/dev/null || true
  fi
}
trap cleanup INT TERM EXIT

start_tunnel_watcher() {
  local mode="\$1"
  local port="\$2"

  # Wait for ComfyUI HTTP port to become ready
  for _ in \$(seq 1 240); do
    if "\$PYTHON_BIN" -c "import socket,sys; s=socket.socket(); r=s.connect_ex(('127.0.0.1', \${port})); s.close(); sys.exit(r)" 2>/dev/null; then
      break
    fi
    sleep 1
  done

  if [[ "\$mode" == "cloudflared" ]]; then
    echo ""
    echo "======================================================================"
    echo " ComfyUI is ready on port \${port}! Starting Cloudflare Quick Tunnel..."
    echo "======================================================================"
    cloudflared tunnel --url "http://127.0.0.1:\${port}" 2>&1 | while IFS= read -r line; do
      if [[ "\$line" == *"trycloudflare.com"* ]]; then
        url="\$(echo "\$line" | grep -oE 'https://[a-zA-Z0-9.-]+trycloudflare\.com' | head -n 1 || true)"
        if [[ -n "\$url" ]]; then
          echo ""
          echo "======================================================================"
          echo "  ComfyUI Public URL: \${url}"
          echo "======================================================================"
          echo ""
        fi
      fi
    done
  elif [[ "\$mode" == "localtunnel" ]]; then
    local pub_ip
    pub_ip="\$(curl -fsS https://ipv4.icanhazip.com 2>/dev/null || echo 'unknown')"
    echo ""
    echo "======================================================================"
    echo " LocalTunnel Endpoint Password (IP): \${pub_ip}"
    echo "======================================================================"
    lt --port "\${port}"
  fi
}

cd "\$WORKSPACE"

if [[ "\$TUNNEL" != "none" ]]; then
  start_tunnel_watcher "\$TUNNEL" "\$PORT" &
  TUNNEL_PID=\$!
else
  echo "======================================================================"
  echo " Starting ComfyUI directly on http://0.0.0.0:\${PORT} (no tunnel)"
  echo "======================================================================"
fi

# NOTE: Do NOT pass --use-ck-attention when using MiniMax H3 int8_convrot checkpoints.
# shellcheck disable=SC2086
exec "\$PYTHON_BIN" main.py --listen 0.0.0.0 --port "\$PORT" --dont-print-server \$EXTRA_ARGS
EOF
  chmod +x "$LAUNCHER_PATH"
  ok "Launcher written to: ${LAUNCHER_PATH}"
}

write_launcher

echo ""
ok "Deployment complete!"
info "Next time you can restart ComfyUI directly with:"
echo "  bash ${LAUNCHER_PATH}"
echo ""

if [[ "$INSTALL_ONLY" -eq 1 || "$DRY_RUN" -eq 1 ]]; then
  info "Stopping here ($([[ "$DRY_RUN" -eq 1 ]] && echo "--dry-run" || echo "--install-only") mode)."
  exit 0
fi

exec bash "$LAUNCHER_PATH" --port "$COMFYUI_PORT" --tunnel "$TUNNEL_MODE"
