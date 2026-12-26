# ComfyUI + MiniMax H3 (INT8) 一键部署脚本

专为 **NVIDIA L4 (24GB VRAM)** / **RTX 3090 / 4090 (24GB)** 等单卡 GPU 服务器与 Google Colab 打造的一键拉取并部署脚本：自动安装 ComfyUI、依赖环境、ComfyUI-Manager、**MiniMax H3 INT8 (`int8_convrot`)** 全套模型、官方工作流以及公网穿透（Cloudflare Tunnel）。

---

## 一键部署命令

将本仓库推送到你的 GitHub 后，任何人在目标 Linux GPU 服务器上只需运行**一条命令**（将 `<YOUR_USERNAME>/<YOUR_REPO>` 替换为你的 GitHub 仓库名）：

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/<YOUR_USERNAME>/<YOUR_REPO>/main/deploy.sh)
```

### 常用变体命令

```bash
# 国内服务器推荐使用 ModelScope 镜像源（无需科学上网）
bash <(curl -fsSL https://raw.githubusercontent.com/<YOUR_USERNAME>/<YOUR_REPO>/main/deploy.sh) --mirror modelscope

# 或者使用 hf-mirror 镜像 + 不开启公网隧道（直接使用服务器 IP:8188）
bash <(curl -fsSL https://raw.githubusercontent.com/<YOUR_USERNAME>/<YOUR_REPO>/main/deploy.sh) --mirror hf-mirror --tunnel none

# 同时下载 FL2VA (文生/图生/首尾帧) + Ref2VA (参考生视频)
bash <(curl -fsSL https://raw.githubusercontent.com/<YOUR_USERNAME>/<YOUR_REPO>/main/deploy.sh) --variant both

# 仅安装和下载模型，不立即启动 ComfyUI
bash <(curl -fsSL https://raw.githubusercontent.com/<YOUR_USERNAME>/<YOUR_REPO>/main/deploy.sh) --install-only

# 预览将要执行的步骤和所有模型下载链接（不实际下载）
bash <(curl -fsSL https://raw.githubusercontent.com/<YOUR_USERNAME>/<YOUR_REPO>/main/deploy.sh) --dry-run
```

安装完成后，后续重启 ComfyUI 无需重新运行部署脚本，直接执行生成的启动脚本即可：

```bash
bash /content/ComfyUI/start_comfyui.sh
# 或指定端口 / 穿透方式：
bash /content/ComfyUI/start_comfyui.sh --port 8188 --tunnel cloudflared
```

---

## 为什么这套配置适合 L4 (24GB 显存)？

默认下载官方 [Comfy-Org/MiniMax-H3](https://huggingface.co/Comfy-Org/MiniMax-H3) 重打包的 `fl2va` INT8 套件（总计约 **40 GB** 磁盘空间，支持文生视频 + 图生/首尾帧视频 + 原生 32kHz 立体声音频）：

| 组件 | 默认文件 | 大小 | 存放目录 | 说明 |
| --- | --- | --- | --- | --- |
| Diffusion 主模型 | `minimax_h3_fl2va_pruned_int8_convrot.safetensors` | 19.53 GB | `models/diffusion_models/` | 官方模板默认 INT8 量化版，适配 L4 24GB + PyTorch cu130 |
| 文本编码器 | `qwen3vl_32b_minimax_h3_nvfp4_awq.safetensors` | 14.61 GB | `models/text_encoders/` | 官方模板默认，**无需 Blackwell 显卡**，24GB 显存可流畅加载（INT8 版 25.3GB 会超 24GB） |
| 视频 VAE | `minimax_h3_video_vae_int8_convrot.safetensors` | 2.62 GB | `models/vae/` | INT8 视频解码，比 FP16 快约 2× |
| 音频 VAE | `minimax_h3_audio_vae_fp32.safetensors` | 0.56 GB | `models/vae/` | 原生立体声音频编解码必需 |
| Latent Upscaler | `minimax_h3_latent_upscaler_3d_v1_bf16.safetensors` | 0.64 GB | `models/latent_upscale_models/` | 官方工作流必需文件（即使关闭放大也会校验） |
| Turbo 加速 LoRA | `minimax_h3_fl2v_turbo_8step_v1.0_comfyui_bf16.safetensors` | 1.82 GB | `models/loras/` | 将默认 20 步推理压缩至 **8 步**，大幅提速 |

> **重要注意事项（L4 / INT8）：**
> 1. **不要开启 Comfy Kitchen Attention (`--use-ck-attention`)**：官方明确说明 Comfy Kitchen Attention 不支持 `int8_convrot` 权重，请保持默认注意力后端。
> 2. **PyTorch CUDA 版本**：`int8_convrot` 推荐搭配 **PyTorch cu130**；脚本会自动检测现有 CUDA PyTorch 并保护其不被覆盖，若未安装则自动安装 `cu130` 版本。如果旧驱动无法使用 `cu130`，可加参数 `--quant fp8_scaled`。
> 3. **工作流位置**：打开 ComfyUI 后，既可直接在左侧 **Workflows** 打开脚本预置的 `video_minimax_h3_t2v.json` / `video_minimax_h3_i2v.json`，也可以在 **Template Library → Video → MiniMax H3** 中选择官方模板。
> 4. **分辨率建议**：先用默认的 `0.4 MP`（如 864×480）+ 8 步 Turbo LoRA 快速抽卡，满意后再提高到 `0.98 MP`（1344×768）。

---

## 参数说明

| 参数 | 默认值 | 说明 |
| --- | --- | --- |
| `--dir <path>` | `/content/ComfyUI` 或 `~/ComfyUI` | ComfyUI 安装目录 |
| `--variant <mode>` | `fl2va` | 模型套件：`fl2va`（T2V/I2V）、`ref2va`（参考生视频）、`both`、`none` |
| `--quant <type>` | `int8_convrot` | 主模型量化：`int8_convrot`（19.5G）、`w6a8`（14.9G）、`fp8_scaled`（19.5G） |
| `--text-encoder <type>` | `nvfp4_awq` | 文本编码器：`nvfp4_awq`（14.6G，24G 显存推荐）或 `int8_convrot`（25.3G） |
| `--mirror <source>` | `hf` | 下载源：`hf`、`hf-mirror`、`modelscope` |
| `--no-turbo` | 关闭 | 不下载 Turbo 加速 LoRA |
| `--tunnel <mode>` | `cloudflared` | 公网访问：`cloudflared`、`localtunnel`、`none` |
| `--port <port>` | `8188` | ComfyUI 监听端口 |
| `--extra-models <file>` | 无 | 额外模型下载清单（格式见 `extra_models.example.txt`） |
| `--no-manager` | 关闭 | 不安装 ComfyUI-Manager |
| `--no-update` | 关闭 | 已存在 ComfyUI 时不执行 `git pull` |
| `--venv` | 关闭 | 在 ComfyUI 目录内创建独立 `.venv` 虚拟环境 |
| `--install-only` | 关闭 | 仅安装和下载模型，不自动启动服务 |
| `--dry-run` | 关闭 | 仅打印执行计划和下载地址，不做任何改动 |

支持环境变量：`HF_TOKEN`（Hugging Face Token）、`CIVITAI_API_TOKEN`（Civitai Token，用于额外模型）、`COMFYUI_EXTRA_ARGS`（透传给 `main.py` 的额外参数）。

---

## 推送到你的 GitHub 仓库

```bash
cd /content/comfyui-minimax-h3
git init -b main
git add .
git commit -m "feat: one-click ComfyUI + MiniMax H3 INT8 deploy script"
git remote add origin https://github.com/<YOUR_USERNAME>/<YOUR_REPO>.git
git push -u origin main
```

推送完成后，把上方 README 里的 `<YOUR_USERNAME>/<YOUR_REPO>` 替换成你的仓库名即可分享给他人一键使用。
