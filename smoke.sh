#!/bin/sh
set -eu
tool=$(realpath "$(dirname "$0")")
repo=$(mktemp -d)
cd "$repo"
export GIT_AUTHOR_NAME=Test GIT_AUTHOR_EMAIL=test@example.invalid
export GIT_COMMITTER_NAME=Test GIT_COMMITTER_EMAIL=test@example.invalid
git init -q -b main
printf 'Demo\n' > README.md
printf 'old\n' > totals.py
git add README.md totals.py
git commit -qm Base
git switch -qc topic
printf 'Feature\n' >> README.md
printf 'new\n' > totals.py
git commit -qam Feature
export LOCAL_REVIEW_HOME="$tool"
LOCAL_REVIEW_SESSION=$("$tool/git-local-review" topic main --status | python3 -c 'import json,sys; print(json.dumps(json.load(sys.stdin)["session"]))')
export LOCAL_REVIEW_SESSION
nvim --headless -u "$tool/minimal.lua" -i NONE \
    -c 'lua dofile(vim.env.LOCAL_REVIEW_HOME .. "/review.lua")' -c "luafile $tool/smoke.lua"
"$tool/git-local-review" topic main --status | python3 -c '
import json,sys
data = json.load(sys.stdin)
assert data["checks"]["tests"]["state"] == "pass", data
assert data["checks"]["build"]["state"] == "deferred", data
assert data["checks"]["agent"]["state"] == "not-applicable", data
assert data["notes"][1]["resolved"] == 0, data'
sed -i '1iHeader' README.md
git commit -qam Update
"$tool/git-local-review" topic main --status | python3 -c '
import json,sys
data = json.load(sys.stdin)
assert data["notes"][0]["at"] == ["README.md",3], data
assert data["notes"][1]["at"] == ["README.md",1], data
assert data["checks"]["tests"]["state"] == "pending", data'
git switch -q main
printf 'Base update\n' > other
git add other
git commit -qm Base-update
git switch -q topic
git rebase -q main
"$tool/git-local-review" topic main --status | python3 -c '
import json,sys
data = json.load(sys.stdin)
assert data["notes"][0]["at"] == ["README.md",3], data
assert data["notes"][1]["at"] == ["README.md",1], data
assert not data["moved"], data'
