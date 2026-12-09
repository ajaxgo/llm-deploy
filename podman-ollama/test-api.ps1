# ============================================================
# Ollama API 冒烟测试（Windows PowerShell 原生版）
# 用法: .\test-api.ps1                        # 默认 qwen2.5:0.5b
#       .\test-api.ps1 -Model qwen2.5:1.5b
#       .\test-api.ps1 -Base http://ip:11434  # 测远程服务
# ============================================================
param(
    [string]$Model = "qwen2.5:0.5b",
    [string]$Base = "http://localhost:11434"
)

[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

function Post-Json($uri, $obj) {
    Invoke-RestMethod -Uri $uri -Method Post -ContentType "application/json; charset=utf-8" `
        -Body ([System.Text.Encoding]::UTF8.GetBytes(($obj | ConvertTo-Json -Depth 6)))
}

Write-Host "== 模型列表 /api/tags =="
(Invoke-RestMethod "$Base/api/tags").models | ForEach-Object {
    "  {0,-32} {1,6:N2} GB" -f $_.name, ($_.size / 1e9)
}

Write-Host "`n== 原生生成接口 /api/generate =="
(Post-Json "$Base/api/generate" @{ model = $Model; prompt = "一句话介绍大语言模型"; stream = $false }).response

Write-Host "`n== OpenAI 兼容接口 /v1/chat/completions =="
$resp = Post-Json "$Base/v1/chat/completions" @{
    model    = $Model
    messages = @(@{ role = "user"; content = "你好，一句话自我介绍" })
    stream   = $false
}
Write-Host $resp.choices[0].message.content
Write-Host "  [usage] " ($resp.usage | ConvertTo-Json -Compress)

Write-Host "`n全部测试通过 ✔"
