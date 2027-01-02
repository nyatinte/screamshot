#!/bin/bash
set -euo pipefail

export PATH="${HOME}/.local/blood:${HOME}/.blood/bin:${PATH}"

blood check
blood lint
blood test -k "arch rules"
blood test -k "live repository passes static and architectural check_rules"
blood test -k "budget:"
blood test -k "window frame"
for pat in bench_window_frame bench_render_cache bench_checkerboard_screen bench_downsample_half; do
    blood bench -k "${pat}" --samples 5
done
