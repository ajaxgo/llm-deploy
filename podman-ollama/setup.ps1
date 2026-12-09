# ============================================================
# Ollama 小模型 Podman 本地部署（Windows PowerShell 原生版）
# 与 setup.sh 流程一致：装运行时 -> 起容器 -> 拉模型 -> 冒烟测试
#
# 用法（在 D:\llm_deploy 目录下打开 PowerShell）：
#   powershell -ExecutionPolicy Bypass -File .\setup.ps1
#   .\setup.ps1 -Model qwen2.5:1.5b        # 换模型
#   $env:USE_MIRROR = "1"; .\setup.ps1     # 国内网络镜像加速
# ============================================================
param(
    [string]$Model = "qwen2.5:0.5b",
    [int]$Port = 11434
)

[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

$Name = "ollama"
if ($env:USE_MIRROR -eq "1") { $Image = "docker.1ms.run/ollama/ollama:latest" }
else { $Image = "ollama/ollama:latest" }

function Log($msg) { Write-Host "`n==> $msg" -ForegroundColor Cyan }

# ---------- 1. 检查/安装 Podman ----------
if (-not (Get-Command podman -ErrorAction SilentlyContinue)) {
    Log "未检测到 Podman，尝试 winget 安装 CLI 版"
    winget install -e --id RedHat.Podman --accept-source-agreements --accept-package-agreements
    if (-not (Get-Command podman -ErrorAction SilentlyContinue)) {
        Write-Host "请关闭并重新打开终端（刷新 PATH）后再运行本脚本；" -ForegroundColor Yellow
        Write-Host "或图形化安装 Podman Desktop: https://podman-desktop.io" -ForegroundColor Yellow
        exit 1
    }
}
Log "Podman 版本: $((podman --version) 2>$null)"

# ---------- 2. 初始化 podman machine（基于 WSL2） ----------
Log "初始化/启动 podman machine"
podman machine init 2>$null | Out-Null
podman machine start 2>$null | Out-Null

# ---------- 3. 启动 Ollama 服务容器 ----------
Log "启动 Ollama 容器（模型持久化到命名卷 ollama_models）"
podman rm -f $Name 2>$null | Out-Null
podman run -d --name $Name -p "${Port}:11434" -v "ollama_models:/root/.ollama" --restart=unless-stopped $Image

# 如需 NVIDIA GPU 推理，上面 run 追加参数：
#   --device nvidia.com/gpu=all --security-opt label=disable

# ---------- 4. 等待服务就绪 ----------
Log "等待服务就绪..."
$ready = $false
for ($i = 0; $i -lt 60; $i++) {
    curl.exe -sf "http://localhost:$Port/" *>$null
    if ($LASTEXITCODE -eq 0) { $ready = $true; break }
    Start-Sleep -Seconds 1
}
if (-not $ready) {
    Write-Host "服务未就绪，查看日志: podman logs $Name" -ForegroundColor Red
    exit 1
}
Write-Host "服务已就绪: http://localhost:$Port"

# ---------- 5. 拉取模型权重 ----------
Log "拉取模型 $Model"
podman exec $Name ollama pull $Model
podman exec $Name ollama list

# ---------- 6. 冒烟测试 ----------
Log "CLI 对话冒烟测试"
podman exec $Name ollama run $Model "用一句话介绍你自己"

Log "OpenAI 兼容 API 冒烟测试"
$body = @{
    model    = $Model
    messages = @(@{ role = "user"; content = "你好" })
} | ConvertTo-Json -Depth 5
$resp = Invoke-RestMethod -Uri "http://localhost:$Port/v1/chat/completions" `
    -Method Post -ContentType "application/json; charset=utf-8" `
    -Body ([System.Text.Encoding]::UTF8.GetBytes($body))
Write-Host $resp.choices[0].message.content

Write-Host @"

==================== 部署完成 ====================
常用命令：
  进入交互对话:   podman exec -it $Name ollama run $Model
  查看模型列表:   curl http://localhost:$Port/api/tags
  查看运行日志:   podman logs -f $Name
  停止 / 启动:    podman stop $Name / podman start $Name
  彻底删除:       podman rm -f $Name ; podman volume rm ollama_models
  运行 API 测试:  .\test-api.ps1 -Model $Model
==================================================
"@
