#!/usr/bin/env bash
# One time, inside WSL (Ubuntu): Python, NeMo (CPU), sherpa-onnx, and the files next to this script.
#   bash setup.sh
set -euo pipefail
cd "$(dirname "$0")"

echo "== system packages"
sudo apt-get update -q
sudo apt-get install -y -q python3-venv python3-dev build-essential ffmpeg libsndfile1 curl

echo "== Python environment (~/shenava-venv)"
python3 -m venv ~/shenava-venv
. ~/shenava-venv/bin/activate
pip install -q --upgrade pip wheel
pip install -q torch==2.5.1 torchaudio==2.5.1 --index-url https://download.pytorch.org/whl/cpu
pip install -q -r requirements.txt -c constraints.txt --extra-index-url https://download.pytorch.org/whl/cpu
python -c "import torch, torchaudio; print(torch.__version__, torchaudio.__version__)"

echo "== the app's current model (for comparison), from Inzo's server"
mkdir -p current
[ -s current/shenava-koochik-int8.onnx ] || curl -fL --retry 3 -o current/shenava-koochik-int8.onnx https://api.inzochat.ir/stt/shenava-koochik-int8.onnx

for f in base/shenava-koochik-v1.0.nemo fleurs/train.jsonl data/train.jsonl; do
  [ -s "$f" ] || { echo "missing $f — unpack the three .tar.gz files from the GitHub release here first (see README)"; exit 1; }
done
echo
echo "Ready. Next:  . ~/shenava-venv/bin/activate && python train.py --quick"
