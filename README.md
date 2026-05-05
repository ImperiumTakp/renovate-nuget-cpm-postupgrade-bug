# 42729

Minimal reproduction for [renovatebot/renovate#42729](https://github.com/renovatebot/renovate/discussions/42729).

## Current behavior

When Renovate processes a .NET CPM (Central Package Management) monorepo with lock files enabled, `updateArtifacts()` is called multiple times for overlapping package files:

1. `nuget.updateArtifacts(Directory.Packages.props)` → regenerates all `packages.lock.json` files
2. `nuget.updateArtifacts(global.json)` → regenerates the **same** lock files again
3. `nuget.updateArtifacts(*.csproj)` → regenerates them yet again

This produces **duplicate entries** in the `updatedArtifacts` array for the same file paths.

In `execute-post-upgrade-commands.ts`, the code uses `.find()` to locate a matching artifact entry:

```ts
const existingUpdatedArtifacts = updatedArtifacts.find(
  (ua) => ua.path === relativePath
);
if (existingUpdatedArtifacts?.type === 'addition')
  existingUpdatedArtifacts.contents = existingContent; // only first match updated
```

Only the **first** duplicate gets the post-upgrade content. The second (stale) duplicate keeps the pre-script content. Then in `prepareCommit()`, all entries are written sequentially — **last write wins** — so the stale duplicate overwrites the correctly updated first entry on disk.

**Result:** `postUpgradeTasks` scripts run correctly and modify files on disk, Renovate logs "Post-upgrade file saved", but the committed branch contains the old (pre-script) content.

## Expected behavior

All duplicate entries for the same file path should be updated with the post-script content, so the committed branch contains the correct (post-script) content regardless of which duplicate is written last.

## Reproduction steps

### Prerequisites

- .NET SDK 8.0+ installed
- Self-hosted Renovate (the hosted GitHub app does not support `allowedPostUpgradeCommands`)

### 1. Generate lock files

```bash
dotnet restore
```

This creates `packages.lock.json` in each project folder.

### 2. Initialize git and commit

```bash
git init
git add -A
git commit -m "initial"
```

### 3. Push to GitHub

Push to a public GitHub repo so Renovate can access it.

### 4. Run self-hosted Renovate

The hosted Renovate GitHub app cannot run `postUpgradeTasks`
(`allowedPostUpgradeCommands` is disabled for security), so this bug must
be reproduced with self-hosted Renovate. The duplicate-`updatedArtifacts`
code path is identical between hosted and self-hosted; only the
`postUpgradeTasks` execution that surfaces it is gated.

Reproduce locally with the official Docker image:

```bash
docker run --rm \
  -e LOG_LEVEL=debug \
  -e RENOVATE_TOKEN=$GH_TOKEN \
  -e RENOVATE_ALLOWED_POST_UPGRADE_COMMANDS='["^bash scripts/mark-lockfiles\\.sh$"]' \
  -e RENOVATE_REPOSITORIES='["ImperiumTakp/renovate-nuget-cpm-postupgrade-bug"]' \
  ghcr.io/renovatebot/renovate:latest
```

### 5. Verify the bug

After Renovate creates a PR to update `Newtonsoft.Json` from 13.0.1 → 13.0.3:

```bash
git fetch origin
git show origin/renovate/newtonsoft.json-13.x:src/LibraryA/packages.lock.json | head -3
```

**With the bug:** No `"postUpgradeMarker"` field — the stale duplicate overwrote the marker.

**Without the bug (after fix):** The `"postUpgradeMarker": "applied"` field is present.

### How the marker script works

[scripts/mark-lockfiles.sh](scripts/mark-lockfiles.sh) injects `"postUpgradeMarker": "applied"` into every `packages.lock.json`. This is a harmless JSON field that proves whether the post-upgrade changes survived the commit pipeline.

## Repo structure

```
├── Directory.Build.props           # Enables lock files globally
├── Directory.Packages.props        # CPM: pins Newtonsoft.Json 13.0.1 (outdated)
├── global.json                     # SDK pin — triggers second updateArtifacts() call
├── renovate.json                   # Renovate config with postUpgradeTasks
├── scripts/
│   └── mark-lockfiles.sh          # Post-upgrade marker script
└── src/
    ├── LibraryA/
    │   └── LibraryA.csproj        # References Newtonsoft.Json via CPM
    └── LibraryB/
        └── LibraryB.csproj        # References Newtonsoft.Json via CPM
```

## Why duplicates arise

In this repo, Renovate will call `updateArtifacts()` for at least two package files (`Directory.Packages.props` and `global.json`). Each call regenerates the same 2 lock files, producing 4+ entries in `updatedArtifacts` for only 2 unique paths. The `.find()` bug means the post-upgrade marker is applied to the first entry but overwritten by the stale second entry at commit time.

## Suggested fix

Change `.find()` → `.filter()` in `execute-post-upgrade-commands.ts` and update **all** matching entries:

```ts
const matchingArtifacts = updatedArtifacts.filter(
  (ua) => ua.path === relativePath && ua.type === 'addition'
);
for (const art of matchingArtifacts) {
  art.contents = existingContent;
}
```

## Link to the Renovate issue or Discussion

- Discussion: [renovatebot/renovate#42729](https://github.com/renovatebot/renovate/discussions/42729)
- Original issue (auto-closed): [renovatebot/renovate#42710](https://github.com/renovatebot/renovate/issues/42710)
