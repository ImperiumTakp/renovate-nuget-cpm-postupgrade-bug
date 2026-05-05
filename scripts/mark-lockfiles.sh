#!/bin/bash
# Post-upgrade marker script: injects a known field into every packages.lock.json.
# If Renovate's .find() bug is present, this marker will be overwritten by the
# stale duplicate updatedArtifacts entry (last-write-wins in prepareCommit).

echo "=== mark-lockfiles.sh: adding marker to lock files ==="
for f in $(find . -name "packages.lock.json"); do
  echo "  Marking: $f"
  sed -i '1s/{/{\n  "postUpgradeMarker": "applied",/' "$f"
done
echo "=== mark-lockfiles.sh: done ==="
