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
    if jq -e '.artifacts[] | select(.name == "revisions")' artifacts.json >/dev/null; then
        gh run download "$run" -n revisions -D "$run"
        cmp sources.json "$run/sources.json"
    fi
    gh api "$base/jobs" > jobs.json
    while read -r artifact; do
        name=${artifact#firefox-}
        [[ "$name" =~ ^(windows|macos|linux|android|ios)-[a-z0-9_-]+$ ]] || continue
        [[ " ${names[*]} " != *" $name "* ]] || continue
        job=$(jq -er --arg name "$name" '.jobs[] | select(.name == $name and .conclusion == "success") | .id' jobs.json)
        # Runs predating the revisions artifact expose the resolved commit in the checkout log.
        if [[ ! -f "$run/sources.json" ]]; then
            case "$name" in
                android-*) source_key=android ;;
                ios-*) source_key=ios ;;
                *) source_key=desktop ;;
            esac
            sha=$(jq -er --arg key "$source_key" '.[$key].sha' sources.json)
            gh api --allow-escape-sequences "repos/$GITHUB_REPOSITORY/actions/jobs/$job/logs" |
                grep -F "\"sha\": \"$sha\"" >/dev/null
        fi
        gh run download "$run" -n "$artifact" -D reused
        names+=("$name")
    done < <(jq -r '.artifacts[] | select(.expired == false) | .name' artifacts.json)
done
echo "names=${names[*]}" >> "$GITHUB_OUTPUT"
