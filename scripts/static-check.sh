#!/usr/bin/env bash
# Runs the static gates: Prettier, apex-ls semantic check, PMD, and the worker script tests.
# Needs Java 17+, Node 18+, and Maven (one time, to get the jars).
set -euo pipefail
cd "$(dirname "$0")/.."

if [ ! -d tools/lib ]; then
    mvn -q -f tools/pom.xml dependency:copy-dependencies
fi

echo "== Prettier"
npx --no-install prettier --check "force-app/**/*.{cls,trigger,xml}"

echo "== apex-ls (semantic check)"
APEXLS_OUT=$(java -cp "tools/lib/*" io.github.apexdevtools.apexls.CheckForIssues -n -d warnings -w . 2>&1 | grep -v '^Picked up' || true)
if [ -n "$APEXLS_OUT" ]; then
    echo "$APEXLS_OUT"
    echo "apex-ls: issues found"
    exit 1
fi
echo "apex-ls: no issues"

echo "== PMD"
java -cp "tools/lib/*" net.sourceforge.pmd.cli.PmdCli check \
    -d force-app -R tools/pmd-ruleset.xml -f text --no-cache --minimum-priority 3 \
    2>&1 | { grep -v '^Picked up' || true; }
echo "PMD: no issues at priority 1-3"

echo "== Worker script tests (Python)"
python3 -m unittest discover -s tests/worker
