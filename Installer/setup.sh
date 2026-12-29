#!/bin/bash
set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:/usr/local/bin
export OLLAMA_HOST=127.0.0.1:11434
cd "$(dirname "$0")"
target="${1:-$HOME/Applications}"
mkdir -p "$target"
tmp=$(mktemp -d "$target/.aikitab.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
fail() { echo "$1"; exit 1; }
model=qwen2.5-coder:0.5b-base
api=http://127.0.0.1:11434/api
ready() { curl --noproxy '*' -fsS --max-time 2 "$api/version" >/dev/null 2>&1; }
echo "Checking local Ollama…"
if ! ready; then
    ollamaApp=""
    for candidate in /Applications/Ollama.app "$HOME/Applications/Ollama.app"; do
        if [[ -d "$candidate" ]]; then ollamaApp=$candidate; break; fi
    done
    if [[ -z "$ollamaApp" ]] && ! command -v ollama >/dev/null; then
        echo "Downloading Ollama from ollama.com…"
        curl -fsSL --proto '=https' --retry 2 https://ollama.com/download/Ollama-darwin.zip -o "$tmp/Ollama.zip" || fail "Ollama download failed. Check your connection and reopen setup."
        echo "Verifying Ollama’s signature…"
        ditto -x -k "$tmp/Ollama.zip" "$tmp/extracted"
        src="$tmp/extracted/Ollama.app"
        codesign --verify --strict --deep -R='anchor apple generic and certificate leaf[subject.OU] = "3MU9H2V9Y9" and identifier "com.electron.ollama"' "$src" || fail "Could not verify the Ollama publisher. Installation stopped."
        ollamaApp="$target/Ollama.app"
        [[ ! -e "$ollamaApp" ]] || fail "An Ollama app already exists. Start it and reopen setup."
        mv "$src" "$ollamaApp"
    fi
    echo "Starting Ollama. Complete any first-launch prompts."
    if [[ -n "$ollamaApp" ]]; then
        open -g "$ollamaApp"
    else
        nohup ollama serve </dev/null >/dev/null 2>&1 &
    fi
    for i in {1..120}; do ready && break; sleep 1; done
    ready || fail "Start Ollama and reopen setup."
fi
post() { curl --noproxy '*' -fsS --max-time "$1" -H 'Content-Type: application/json' -d "$3" "$api/$2"; }
if ! post 15 show "{\"model\":\"$model\"}" >/dev/null 2>&1; then
    echo "Downloading the 531 MB Qwen model. This may take several minutes."
    post 3600 pull "{\"model\":\"$model\",\"stream\":false}" >/dev/null || fail "Model download failed. Reopen setup to resume."
fi
echo "Verifying the local model…"
post 30 show "{\"model\":\"$model\"}" >/dev/null || fail "Ollama could not find the model."
post 90 generate "{\"model\":\"$model\",\"stream\":false,\"keep_alive\":\"10m\",\"options\":{\"num_ctx\":2048}}" | plutil -extract done raw -o - - | grep -qx true || fail "Ollama could not load Qwen. Please check available memory."
echo "Installing AikiTab…"
ditto AikiTab.app "$tmp/AikiTab.app"
codesign --verify --strict "$tmp/AikiTab.app"
dest="$target/AikiTab.app"
if [[ -e "$dest" ]]; then
    [[ ! -L "$dest" && $(plutil -extract CFBundleIdentifier raw "$dest/Contents/Info.plist") == local.aikitab.desktop ]] || fail "Another app uses the AikiTab name. It was left untouched."
    mv "$dest" "$tmp/old.app"
fi
if ! mv "$tmp/AikiTab.app" "$dest"; then
    if [[ -e "$tmp/old.app" ]]; then mv "$tmp/old.app" "$dest"; fi
    fail "Could not place AikiTab in Applications."
fi
