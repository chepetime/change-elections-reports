# change-elections-reports

Reporting and analytics scripts for the [change-elections/elections](https://github.com/change-elections/elections) monorepo.

## Scripts

### `scripts/ci-timing-report.sh`

Reports CI duration and PR lifecycle timing for merged PRs.

**Requires:** `gh` (GitHub CLI, authenticated), `jq`

**Run from inside the `change-elections/elections` repo:**

```bash
# Last 30 PRs (default)
bash scripts/ci-timing-report.sh

# Custom count
bash scripts/ci-timing-report.sh --count=50

# CSV output
bash scripts/ci-timing-report.sh --count=50 --csv > timings.csv
```

**Columns:**

| Column | Meaning |
|--------|---------|
| Open→CI | PR opened → first CI check started |
| CI dur | First CI check started → last CI check completed (pre-merge only) |
| CI→Merge | Last CI check done → PR merged (review + approval wait) |
| Total | PR opened → merged |

`0s` in Open→CI means CI was already running from a push before the PR was formally opened.
