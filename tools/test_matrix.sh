#!/usr/bin/env bash
# Phase 1 keyboard-driven test matrix. Creates a fixture in /tmp, drives the
# picker with wtype via drive_test.py, checks portal responses.
# Usage: tools/test_matrix.sh [backend|frontend]
set -u
route="${1:-backend}"
cd "$(dirname "$0")/.."
fix=/tmp/ryopick-fixture
rm -rf "$fix"; mkdir -p "$fix/subdir"
echo a > "$fix/alpha.txt"
echo b > "$fix/beta file (final).png"
echo g > "$fix/gamma.png"
echo d > "$fix/delta.md"
echo e > "$fix/existing.txt"
echo h > "$fix/.hidden.txt"
echo i > "$fix/subdir/inner.txt"
# sorted view: subdir, alpha.txt, beta file (final).png, delta.md,
# existing.txt, gamma.png   (hidden excluded)
pass=0; fail=0
run() {
    local name="$1" expect="$2" steps="$3"; shift 3
    local out
    out=$(python3 tools/drive_test.py --timeout 15 --steps "$steps" -- "$route" --folder "$fix" --title "RyoPick Phase 1 test" "$@" 2>&1)
    if grep -qF "$expect" <<<"$out"; then
        echo "PASS $name"; pass=$((pass+1))
    else
        echo "FAIL $name"; echo "  expect: $expect"; echo "  got: $out"; fail=$((fail+1))
    fi
    sleep 0.6
}
S="sleep:2.2"
run "open-single"        "response=0 results={'uris': ['file:///tmp/ryopick-fixture/alpha.txt']}" \
    "$S;key:Down;key:Return"
run "open-spaced-uri"    "file:///tmp/ryopick-fixture/beta%20file%20%28final%29.png" \
    "$S;key:Down;key:Down;key:Return"
run "open-multi"         "'file:///tmp/ryopick-fixture/alpha.txt', 'file:///tmp/ryopick-fixture/beta%20file%20%28final%29.png'" \
    "$S;key:Down;key:space;key:Down;key:space;key:ctrl+Return" --multiple
run "directory-mode"     "response=0 results={'uris': ['file:///tmp/ryopick-fixture/subdir']}" \
    "$S;key:Return;sleep:0.8;key:ctrl+Return" --directory
run "navigate-into"      "file:///tmp/ryopick-fixture/subdir/inner.txt" \
    "$S;key:Return;sleep:0.8;key:Return"
run "search-filter"      "file:///tmp/ryopick-fixture/gamma.png" \
    "$S;text:gamma;sleep:0.5;key:Return"
run "filter-dims"        "file:///tmp/ryopick-fixture/beta%20file%20%28final%29.png" \
    "$S;shot:/tmp/ryopick-phase1-filter.png;key:Down;key:Return;sleep:0.5;key:Down;key:Return" \
    --filter "Images:*.png"
run "save-new"           "file:///tmp/ryopick-fixture/newfile.txt" \
    "$S;key:Return" --method SaveFile --current-name newfile.txt
run "save-overwrite"     "file:///tmp/ryopick-fixture/existing.txt" \
    "$S;key:Return;sleep:0.5;key:Escape;sleep:0.5;key:Return;sleep:0.5;key:Return" \
    --method SaveFile --current-name existing.txt
run "savefiles"          "'file:///tmp/ryopick-fixture/one.txt', 'file:///tmp/ryopick-fixture/existing.txt'" \
    "$S;key:ctrl+Return;sleep:0.5;key:Return" \
    --method SaveFiles --files one.txt,existing.txt
run "choices"            "'choices': [('readonly', 'true'), ('fmt', 'a')]" \
    "$S;key:Down;key:Return" \
    --choice "readonly:Read-only:true" --choice "fmt:Format:a=Text,b=Binary:a"
run "hidden-toggle"      "file:///tmp/ryopick-fixture/.hidden.txt" \
    "$S;key:ctrl+h;sleep:0.8;key:Down;key:Return"
run "current-file-save"  "file:///tmp/ryopick-fixture/existing.txt" \
    "$S;key:Return;sleep:0.5;key:Return" --method SaveFile --current-file "$fix/existing.txt"
run "cancel-esc"         "response=1" "$S;key:Escape"
echo "== $pass passed, $fail failed (route=$route)"
[ "$fail" -eq 0 ]
