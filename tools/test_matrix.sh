#!/usr/bin/env bash
# Phase 2 keyboard-driven test matrix. Creates a fixture in /tmp, drives the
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
printf 'd%.0s' $(seq 1 100) > "$fix/delta.md"   # biggest file (size sort)
echo e > "$fix/existing.txt"
echo h > "$fix/.hidden.txt"
echo i > "$fix/subdir/inner.txt"
touch -d '2026-01-01' "$fix/alpha.txt"
touch -d '2026-01-02' "$fix/beta file (final).png"
touch -d '2026-01-03' "$fix/delta.md"
touch -d '2026-01-04' "$fix/existing.txt"
touch -d '2026-01-05' "$fix/gamma.png"          # newest file (date sort)
# deterministic picker state; restored to home/name at the end so the
# matrix never leaves Balraj's next real dialog opening in the fixture
state_dir="${XDG_STATE_HOME:-$HOME/.local/state}/ryopick"
mkdir -p "$state_dir"
reset_state() {
    python3 -c "import json,os; json.dump({'sort':'name','last_folder':os.path.expanduser('~')}, open('$state_dir/state.json','w'))"
}
reset_state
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
run_nofolder() {
    local name="$1" expect="$2" steps="$3"; shift 3
    local out
    out=$(python3 tools/drive_test.py --timeout 15 --steps "$steps" -- "$route" --title "RyoPick Phase 2 test" "$@" 2>&1)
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
# recents: inject a future-dated bookmark for alpha.txt, Ctrl+R, Enter
xbel="${XDG_DATA_HOME:-$HOME/.local/share}/recently-used.xbel"
cp -p "$xbel" "$xbel.ryopick-bak" 2>/dev/null || true
python3 - "$xbel" <<'PYEOF'
import sys
path = sys.argv[1]
try:
    text = open(path).read()
except OSError:
    text = '<?xml version="1.0" encoding="UTF-8"?>\n<xbel version="1.0">\n</xbel>\n'
bm = ('<bookmark href="file:///tmp/ryopick-fixture/alpha.txt" '
      'added="2027-01-01T00:00:00Z" modified="2027-01-01T00:00:00Z" '
      'visited="2027-01-01T00:00:00Z"></bookmark>\n')
open(path, "w").write(text.replace("</xbel>", bm + "</xbel>"))
PYEOF
run "recents-open"       "file:///tmp/ryopick-fixture/alpha.txt" \
    "$S;key:ctrl+r;sleep:0.8;key:Return"
[ -f "$xbel.ryopick-bak" ] && mv "$xbel.ryopick-bak" "$xbel"
# last-folder: previous successes were in the fixture, so a request with
# no current_folder must reopen there (subdir first, Down -> alpha)
run_nofolder "last-folder" "file:///tmp/ryopick-fixture/alpha.txt" \
    "$S;key:Down;key:Return"
reset_state
run "sort-date"          "file:///tmp/ryopick-fixture/gamma.png" \
    "$S;key:ctrl+s;sleep:0.5;key:Down;key:Return"
reset_state
run "sort-size"          "file:///tmp/ryopick-fixture/delta.md" \
    "$S;key:ctrl+s;sleep:0.3;key:ctrl+s;sleep:0.5;key:Down;key:Return"
reset_state
run "save-hidden-clash"  "file:///tmp/ryopick-fixture/.hidden.txt" \
    "$S;key:Return;sleep:0.5;key:Escape;sleep:0.5;key:Return;sleep:0.5;key:Return" \
    --method SaveFile --current-name .hidden.txt
run "cancel-esc"         "response=1" "$S;key:Escape"
reset_state
echo "== $pass passed, $fail failed (route=$route)"
[ "$fail" -eq 0 ]
