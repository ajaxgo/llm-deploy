#!/usr/bin/env bash
# ============================================================
# Ollama API 冒烟测试：原生接口 + OpenAI 兼容接口
# 用法: ./test-api.sh [模型名]        默认 qwen2.5:0.5b
#       OLLAMA_BASE=http://ip:11434 ./test-api.sh 模型名   # 测远程
# ============================================================
set -euo pipefail

MODEL="${1:-qwen2.5:0.5b}"
BASE="${OLLAMA_BASE:-http://localhost:11434}"

echo "== 模型列表 /api/tags =="
curl -sf "$BASE/api/tags" | python3 -c '
import sys, json
for m in json.load(sys.stdin)["models"]:
    print("  %-32s %6.2f GB" % (m["name"], m["size"] / 1e9))
'

echo
echo "== 原生生成接口 /api/generate（stream=false） =="
curl -sf "$BASE/api/generate" \
  -d "{\"model\":\"$MODEL\",\"prompt\":\"一句话介绍大语言模型\",\"stream\":false}" \
  | python3 -c 'import sys, json; print(json.load(sys.stdin)["response"])'

echo
echo "== OpenAI 兼容接口 /v1/chat/completions =="
curl -sf "$BASE/v1/chat/completions" \
  -H "Content-Type: application/json" \
  -d "{\"model\":\"$MODEL\",\"messages\":[{\"role\":\"user\",\"content\":\"你好，一句话自我介绍\"}],\"stream\":false}" \
  | python3 -c '
import sys, json
d = json.load(sys.stdin)
print(d["choices"][0]["message"]["content"])
print("  [usage]", d.get("usage"))
'

echo
echo "全部测试通过 ✔"
