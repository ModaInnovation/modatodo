#!/bin/bash
# CI supplies its pinned checkout, including when it stages a standalone rehearsal.
infra_ref=3007776386777de278ef464d6ec704589088439d
if [[ -z "${MODA_INFRA_DIR:-}" ]]; then
    cache="$PWD/.build/moda-infra-$infra_ref"
    if [[ ! -d "$cache" ]]; then
        mkdir -p .build
        temp=$(mktemp -d .build/moda-infra.XXXXXX)
        trap 'rm -rf "$temp"' EXIT
        git init -q "$temp"
        git -C "$temp" sparse-checkout set scripts/macos
        git -C "$temp" fetch --depth 1 --filter=blob:none https://github.com/ModaInnovation/.github.git "$infra_ref"
        git -C "$temp" checkout -q FETCH_HEAD
        mv "$temp" "$cache"
        trap - EXIT
    fi
    export MODA_INFRA_DIR="$cache"
fi
