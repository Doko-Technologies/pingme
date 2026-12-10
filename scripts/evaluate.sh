#!/bin/bash
set -euo pipefail

if [[ ${1:-} == --help || ${1:-} == -h ]]; then
    printf '%s\n' 'Usage: ./scripts/evaluate.sh MODEL' 'Optional: set PINGME_EVAL_STRATEGY to batch or independent.' 'Optional: set PINGME_EVAL_OLLAMA_ADDRESS to a loopback Ollama URL.'
    exit 0
fi
if [[ $# != 1 || -z $1 ]]; then
    printf '%s\n' 'Usage: ./scripts/evaluate.sh MODEL' >&2
    exit 2
fi

project="$(cd "$(dirname "$0")/.." && pwd)"
case "${PINGME_EVAL_DATASET:-baseline}" in
    baseline) fixture=rule-evaluation.json ;;
    expanded) fixture=rule-expanded.json ;;
    holdout) fixture=rule-holdout.json ;;
    *) printf '%s\n' 'Use baseline, expanded, or holdout for PINGME_EVAL_DATASET.' >&2; exit 2 ;;
esac
build_dir="$(mktemp -d "${TMPDIR:-/tmp}/pingme-eval.XXXXXXXX")"
trap 'rm -rf "$build_dir"' EXIT

sdk="$(xcrun --sdk macosx --show-sdk-path)"
swiftc=(xcrun --sdk macosx swiftc -sdk "$sdk" -target "$(uname -m)-apple-macosx14.0"
        -swift-version 5 -module-cache-path "$build_dir/module-cache")

"${swiftc[@]}" -emit-library -static -emit-module -module-name PingMeCore \
    -emit-module-path "$build_dir/PingMeCore.swiftmodule" \
    "$project"/Sources/PingMeCore/*.swift -o "$build_dir/libPingMeCore.a"

"${swiftc[@]}" -parse-as-library -I "$build_dir" \
    "$project/mac/Providers/HTTP.swift" "$project/mac/Providers/OllamaProvider.swift" \
    "$project/scripts/EvaluationStrategy.swift" "$project/scripts/Evaluate.swift" "$build_dir/libPingMeCore.a" -o "$build_dir/pingme-eval"

"$build_dir/pingme-eval" "$1" "$project/Tests/PingMeAppTests/Fixtures/$fixture"
