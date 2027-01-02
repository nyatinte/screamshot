#!/bin/bash
set -euo pipefail

export PATH="${HOME}/.local/blood:${HOME}/.blood/bin:${PATH}"

blood check
blood lint
blood test -k "arch rules"
blood test -k "live repository passes static and architectural check_rules"
if [ "$(uname -s)" = "Darwin" ]; then
    blood test -k "RenderCache"
else
    blood test -k "RenderCache dirty-rect"
fi
blood test -k "budget:"
blood test -k "snapshot"
blood test -k "sticker"
blood test -k "window frame"
for pat in bench_window_frame bench_render_cache bench_sticker_apply bench_history_snapshots bench_annotate_effects bench_downsample_half bench_checkerboard_screen; do
    blood bench -k "${pat}" --samples 5
done
