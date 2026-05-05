.PHONY: restore commit push verify clean

# Generate packages.lock.json files
restore:
	dotnet restore

# Stage everything and create initial commit
commit:
	git add -A
	git commit -m "initial: .NET CPM monorepo with lock files for renovate repro #42729"

# Push to GitHub (set remote first: git remote add origin <url>)
push:
	git push -u origin main

# After Renovate creates a PR, verify if the marker survived
# Usage: make verify BRANCH=renovate/newtonsoft.json-13.x
verify:
	@echo "--- Fetching latest ---"
	git fetch origin
	@echo ""
	@echo "--- Checking for postUpgradeMarker in lock files on branch: $(BRANCH) ---"
	@echo "LibraryA:"
	@git show origin/$(BRANCH):src/LibraryA/packages.lock.json | head -3
	@echo ""
	@echo "LibraryB:"
	@git show origin/$(BRANCH):src/LibraryB/packages.lock.json | head -3
	@echo ""
	@echo "If 'postUpgradeMarker' is missing, the .find() bug is confirmed."

# Run the marker script locally to test it works
test-marker:
	bash scripts/mark-lockfiles.sh
	@echo ""
	@echo "--- Verifying marker was injected ---"
	@head -3 src/LibraryA/packages.lock.json
	@head -3 src/LibraryB/packages.lock.json

# Undo local marker test (re-generate clean lock files)
clean:
	dotnet restore
