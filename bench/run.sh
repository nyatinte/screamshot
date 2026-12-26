#!/bin/sh
# Run Bloodshot's image pipeline benchmarks and save a dated JSON result.
# Usage: bench/run.sh [output-name]   (SAMPLES=5 by default)
set -eu
cd "$(dirname "$0")/.."
export PATH="$HOME/.local/blood:$HOME/.blood/bin:$PATH"
name="${1:-$(date +%F)}"
mkdir -p bench/results
blood bench --samples "${SAMPLES:-5}" --json > "bench/results/$name.json"
echo "wrote bench/results/$name.json"
