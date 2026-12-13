#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
test_dir=$(mktemp -d)
trap 'rm -rf "$test_dir"' EXIT
web=Packages/NookWeb/Sources/NookWeb
compile_history() {
  xcrun swiftc -parse-as-library -module-name HistoryRegression "$1" \
    "$web/HistoryManager.swift" "$web/HistoryTextIndex.swift" "$web/AutofillRanking.swift" \
    "$web/BrowserPerformance.swift" "$web/AlborSiteSearchLearner.swift" "$web/AlborQueryMemory.swift" \
    scripts/tests/history-regression.swift -o "$test_dir/$2"
}
# Compile the same model without the new indexes to seed an actual old store.
sed '/#Index<HistoryEntity>/d' "$web/HistoryEntity.swift" > "$test_dir/HistoryEntity.swift"
compile_history "$test_dir/HistoryEntity.swift" old
"$test_dir/old" "$test_dir/history.store" seed
compile_history "$web/HistoryEntity.swift" new
"$test_dir/new" "$test_dir/history.store"
