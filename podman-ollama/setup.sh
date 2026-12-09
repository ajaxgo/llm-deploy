#!/usr/bin/env bash
# ============================================================
# Ollama 小模型 Podman 本地部署脚本 —— 大模型部署练手
# （Linux / macOS / WSL 使用；Windows 原生请用 setup.ps1）
#
# 流程与生产环境部署大模型完全同构：
#   1) 安装容器运行时   —— 生产对应：准备 GPU 服务器 / K8s 节点
#   2) 启动推理服务容器 —— 生产对应：vLLM / SGLang / TGI 容器
#   3) 拉取模型权重     —— 生产对应：HuggingFace / ModelScope 下载权重
#   4) 挂载持久化卷     —— 生产对应：PVC / host path 挂载权重目录
#   5) 暴露 API + 冒烟  —— 生产对应：OpenAI 兼容接口 / 压测联调
#
# 用法：
#   ./setup.sh                    # 默认拉取 qwen2.5:0.5b（约400MB，2G内存可跑）
#   ./setup.sh qwen2.5:1.5b       # 指定其他模型
#   USE_MIRROR=1 ./setup.sh       # 国内网络走 Docker Hub 镜像加速
# ============================================================
set -euo pipefail

MODEL="${1:-qwen2.5:0.5b}"
NAME="ollama"
PORT="11434"

# 国内网络镜像加速：直接改用加速器地址拉镜像（Linux/macOS 通用，无需改 registries.conf）
if [[ "${USE_MIRROR:-0}" == "1" ]]; then
  IMAGE="docker.1ms.run/ollama/ollama:latest"
else
  IMAGE="ollama/ollama:latest"
fi

log() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }

# ---------- 1. 安装 Podman（已装则跳过） ----------
if ! command -v podman >/dev/null 2>&1; then
  log "未检测到 Podman，开始安装"
  case "$(uname -s)" in
    Linux)
      if command -v apt-get >/dev/null 2>&1; then
        sudo apt-get update && sudo apt-get install -y podman
      elif command -v dnf >/dev/null 2>&1; then
        sudo dnf install -y podman
      elif command -v yum >/dev/null 2>&1; then
        sudo yum install -y podman
      elif command -v pacman >/dev/null 2>&1; then
        sudo pacman -S --noconfirm podman
      else
        echo "不支持的发行版，请参考手动安装: https://podman.io/docs/installation" && exit 1
      fi
      ;;
    Darwin)
      brew install podman
      ;;
    *)
      echo "Windows 请使用 setup.ps1 或安装 Podman Desktop: https://podman-desktop.io" && exit 1
      ;;
  esac
fi

# macOS 需要 podman machine 虚拟机（幂等：已初始化/已运行则跳过）
if [[ "$(uname -s)" == "Darwin" ]]; then
  podman machine init 2>/dev/null || true
  podman machine start 2>/dev/null || true
fi

log "Podman 版本: $(podman --version)"

# ---------- 2. 启动 Ollama 服务容器 ----------
log "启动 Ollama 容器（模型持久化到命名卷 ollama_models）"
podman rm -f "$NAME" >/dev/null 2>&1 || true
podman run -d --name "$NAME" \
  -p "${PORT}:11434" \
  -v ollama_models:/root/.ollama \
  --restart=unless-stopped \
  "$IMAGE"

# 如需 NVIDIA GPU 推理（仅 Linux，需已装驱动），上面 run 改为：
#   podman run -d --name ollama -p 11434:11434 \
#     -v ollama_models:/root/.ollama \
#     --device nvidia.com/gpu=all --security-opt label=disable \
#     ollama/ollama:latest

# ---------- 3. 等待服务就绪 ----------
log "等待服务就绪..."
for i in $(seq 1 60); do
  if curl -sf "http://localhost:${PORT}/" >/dev/null 2>&1; then
    break
  fi
  if [[ "$i" -eq 60 ]]; then
    echo "服务未就绪，查看日志: podman logs $NAME" && exit 1
  fi
  sleep 1
done
echo "服务已就绪: http://localhost:${PORT}"

# ---------- 4. 拉取模型权重 ----------
log "拉取模型 ${MODEL}（模型来自 ollama.com，与镜像加速无关）"
podman exec "$NAME" ollama pull "$MODEL"
podman exec "$NAME" ollama list

# ---------- 5. 冒烟测试 ----------
log "CLI 对话冒烟测试"
podman exec "$NAME" ollama run "$MODEL" "用一句话介绍你自己"

log "OpenAI 兼容 API 冒烟测试"
curl -s "http://localhost:${PORT}/v1/chat/completions" \
  -H "Content-Type: application/json" \
  -d "{\"model\":\"${MODEL}\",\"messages\":[{\"role\":\"user\",\"content\":\"你好\"}]}" \
  | python3 -c 'import sys,json; print(json.load(sys.stdin)["choices"][0]["message"]["content"])'

cat <<TIP

==================== 部署完成 ====================
常用命令：
  进入交互对话:    podman exec -it ${NAME} ollama run ${MODEL}
  查看模型列表:    curl http://localhost:${PORT}/api/tags
  查看运行日志:    podman logs -f ${NAME}
  停止 / 启动:     podman stop ${NAME} / podman start ${NAME}
  彻底删除:        podman rm -f ${NAME} && podman volume rm ollama_models
  运行 API 测试:   ./test-api.sh ${MODEL}
==================================================
TIP
