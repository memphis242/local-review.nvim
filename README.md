# local-review.nvim

Review a branch on any Git remote using [Diffview](https://github.com/sindrets/diffview.nvim).
Open the merge base on the left and the reviewed tip on the right, with a changed-file tree.
No checkout, server changes, GitHub account or network access required after fetching.

## Install

Install Git, Python 3.10+ with SQLite, Neovim and Diffview. Put a symlink on your PATH
from this checkout (keep the files together).

```sh
mkdir -p ~/.local/bin
ln -s "$PWD/git-local-review" ~/.local/bin/git-local-review
```

Tested on Linux with Neovim 0.12.5 and Diffview 4516612f. The integration uses Diffview's
Lua layout and event APIs. Run `python3 -B -m unittest` and `sh smoke.sh` after upgrades.
The smoke test and `--minimal` profile expect Diffview under Neovim's data directory at
`lazy/diffview.nvim`. Normal mode uses your existing Neovim configuration.
Review sessions disable ShaDa to avoid saving command history.

## Review

```sh
git fetch origin
git local-review origin/feat/topic origin/main
```

The second ref defaults to origin/main. Use the same ref names on each visit.
Use `--minimal` for a dedicated Diffview session or `--status` for JSON in a terminal.
Use named branches instead of HEAD so changing branches keeps discussions separate.
A reused branch name can bring back old notes.

| Action | Command or key |
| --- | --- |
| List commands or show a description and example | :ReviewHelp or :ReviewHelp ReviewCheck |
| Toggle zoom in either diff pane | Z |
| Select file in tree | Enter |
| Next or previous file | Tab or Shift-Tab |
| Next or previous change | ]c or [c |
| Show or hide tree | :DiffviewToggleFiles |
| Comment on cursor line in either pane | :ReviewNote What happens on empty input? |
| Refresh checks and list all notes | :ReviewStatus |
| Visit note 2 | :ReviewJump 2 |
| Resolve or reopen | :ReviewResolve 2 or :ReviewReopen 2 |
| Record a result with optional evidence | :ReviewCheck tests pass pytest -q, 48 passed |
| Exit this dedicated editor | :qa |

Help uses the statusline until you move or start a command. Long messages also
appear in the message area. Press Z again to restore the original split widths.
Leaving the pane or changing files also restores them. In review panes Z takes
precedence over the built-in ZZ and ZQ sequences.

Use build, tests, agent and guidelines with any of these states.

| State | Color | Meaning |
| --- | --- | --- |
| pending | Yellow | Awaiting verification |
| pass | Green | Verified successfully |
| fail | Red | Verification failed |
| not-applicable | Faded gray | This check does not apply |
| deferred | Orange | Deliberately postponed |

For example, use `:ReviewCheck tests deferred Waiting for hardware`.
Results are manual
attestations. The tool never runs a branch's scripts, calls a model, enforces a gate or
performs a merge. Record the actual command or report location with the result.
Check status shows UTC timestamps. Any new head or target commit gets its own checklist.
An open session remains pinned. Status warns if local refs move. Fetch and reopen to update.

Notes are scoped to the branch and target names, with independent anchors for the base
and head. Unchanged files, Git-detected renames and uniquely matching lines or context
can carry forward across rebases. Matching text cannot prove semantic identity.
Changed, ambiguous or garbage-collected anchors stay listed as outdated. A file may
also leave the diff. Resolve old notes and add new ones as needed.
Notes are single-line. Resolution applies across revisions.

Data lives in `$(git rev-parse --git-common-dir)/local-review/reviews.sqlite3`, shared
across linked worktrees. Git push does not send it. The database is plaintext and may
be included in filesystem backups. Avoid secrets in notes, evidence and logs.

## Before merging

1. Copy the reviewed SHA from :ReviewStatus. For trusted code, use
   `git worktree add --detach /tmp/review-topic <reviewed-sha>` and build and test
   there. A worktree separates files but provides no security isolation.
2. Request a read-only agent review of the exact merge-base-to-head range. Triage
   findings yourself and check the project guidelines separately.
3. After a rewrite compare patch series with
   `git range-diff OLD_BASE..OLD_HEAD NEW_BASE..NEW_HEAD`. Save the old SHA pair
   before fetching. Keep a temporary local tag if you need the old commits long term.
4. Fetch again. Confirm both SHAs still match, all applicable checks pass and open notes
   are addressed. Test the proposed merge against the current target if it diverged.
   Merge the reviewed SHA using the project's agreed merge policy.
