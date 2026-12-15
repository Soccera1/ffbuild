#!/usr/bin/env bash
set -euo pipefail
mkdir reused
names=()
read -ra ids <<< "$RUNS"
for run in "${ids[@]}"; do
    [[ $run =~ ^[0-9]+$ ]] || exit 1
    base="repos/$GITHUB_REPOSITORY/actions/runs/$run"
    gh api "$base" | jq -e '
        .path == ".github/workflows/firefox.yml" and .head_branch == "main" and
        (.event == "workflow_dispatch" or .event == "schedule")
    ' >/dev/null
    gh api "$base/artifacts" > artifacts.json
    gh run download "$run" -n revisions -D "$run"
    gh api "$base/jobs" > jobs.json
    while read -r artifact; do
        name=${artifact#firefox-}
        [[ "$name" =~ ^(windows|macos|linux|android|ios)-[a-z0-9_-]+$ ]] || continue
        [[ " ${names[*]} " != *" $name "* ]] || continue
        case "$name" in
            android-*) source_key=android ;;
            ios-*) source_key=ios ;;
            *) source_key=desktop ;;
        esac
        if ! jq -e --arg key "$source_key" --slurpfile prior "$run/sources.json" \
            '.[$key].sha != null and .[$key] == $prior[0][$key]' sources.json >/dev/null; then
            echo "Skipping $name from $run because its source revision changed"
            continue
        fi
        jq -e --arg name "$name" '.jobs[] | select(.name == $name and .conclusion == "success")' jobs.json >/dev/null
        gh run download "$run" -n "$artifact" -D reused
        names+=("$name")
    done < <(jq -r '.artifacts[] | select(.expired == false) | .name' artifacts.json)
done
echo "names=${names[*]}" >> "$GITHUB_OUTPUT"
