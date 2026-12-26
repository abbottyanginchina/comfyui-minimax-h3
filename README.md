# ComfyUI + MiniMax H3 (INT8) 一键部署

在全新的 **Google Colab (L4 24GB)** 或 Linux GPU 服务器上，一条命令完成 ComfyUI、ComfyUI-Manager、**MiniMax H3 INT8** 全套模型、官方工作流与 **Cloudflare 公网链接**的部署和启动。

---

## 一键部署

### 在 Colab 代码单元格中运行
新建空白 Colab（运行时选择 **L4 GPU**），粘贴运行这一条命令即可：

```bash
!curl -fsSL https://raw.githubusercontent.com/abbottyanginchina/comfyui-minimax-h3/main/deploy.sh | bash
```

### 在终端中运行
```bash
curl -fsSL https://raw.githubusercontent.com/abbottyanginchina/comfyui-minimax-h3/main/deploy.sh | bash
```

> 运行结束后会自动启动 ComfyUI 与 Cloudflare Tunnel，终端会打印出可直接点击的公网链接：
> ```text
> ComfyUI Public URL: https://xxxx-xxxx.trycloudflare.com
> ```
> 打开页面后，在左侧 **Workflows**（或 **Template Library → Video → MiniMax H3**）中选择 `video_minimax_h3_t2v.json` / `video_minimax_h3_i2v.json` 即可开始生成。

### 后续重启 ComfyUI
模型已下载完成时，无需重新部署，直接重启即可：

```bash
bash /content/ComfyUI/start_comfyui.sh
```

---

## 默认部署内容（适配 L4 24GB 显存，约 40 GB）

| 组件 | 模型文件 | 大小 | 目录 |
| --- | --- | --- | --- |
| Diffusion 主模型 | `minimax_h3_fl2va_pruned_int8_convrot.safetensors` | 19.53 GB | `models/diffusion_models/` |
| 文本编码器 | `qwen3vl_32b_minimax_h3_nvfp4_awq.safetensors` | 14.61 GB | `models/text_encoders/` |
| 视频 VAE | `minimax_h3_video_vae_int8_convrot.safetensors` | 2.62 GB | `models/vae/` |
| 音频 VAE | `minimax_h3_audio_vae_fp32.safetensors` | 0.56 GB | `models/vae/` |
| Latent Upscaler | `minimax_h3_latent_upscaler_3d_v1_bf16.safetensors` | 0.64 GB | `models/latent_upscale_models/` |
| Turbo 8 步加速 LoRA | `minimax_h3_fl2v_turbo_8step_v1.0_comfyui_bf16.safetensors` | 1.82 GB | `models/loras/` |

> **使用提示**
> - `int8_convrot` 权重**不要开启** Comfy Kitchen Attention（保持默认注意力后端即可）。
> - 建议先用默认分辨率 `0.4 MP`（864×480）+ 8 步 Turbo LoRA 快速出片，满意后再提高到 `0.98 MP`（1344×768）。

---

## 常用可选参数

需要自定义参数时，在 `| bash` 后加上 `-s --` 即可：

```bash
# 同时下载 FL2VA (文生/图生/首尾帧) + Ref2VA (参考生视频，共约 61 GB)
curl -fsSL https://raw.githubusercontent.com/abbottyanginchina/comfyui-minimax-h3/main/deploy.sh | bash -s -- --variant both

# 只部署 ComfyUI，不下载 MiniMax H3 模型
curl -fsSL https://raw.githubusercontent.com/abbottyanginchina/comfyui-minimax-h3/main/deploy.sh | bash -s -- --variant none

# 仅安装与下载模型，不立即启动
curl -fsSL https://raw.githubusercontent.com/abbottyanginchina/comfyui-minimax-h3/main/deploy.sh | bash -s -- --install-only

# 查看完整参数列表
curl -fsSL https://raw.githubusercontent.com/abbottyanginchina/comfyui-minimax-h3/main/deploy.sh | bash -s -- --help
```
