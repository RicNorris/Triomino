#!/usr/bin/env bash
# Runs every test at the same time and prints one line for each.
#   GODOT=/path/to/godot tests/run_all.sh
cd "$(dirname "$0")/.." || exit 1
GODOT="${GODOT:-godot}"
logs="$(mktemp -d)"
run() { # name, then arguments for Godot
	local name="$1"; shift
	timeout 90 "$GODOT" --headless --path . "$@" >"$logs/$name" 2>&1 &
	local pid=$!
	# A script error can leave Godot running forever, so stop at the first one.
	while kill -0 $pid 2>/dev/null; do
		grep -q "SCRIPT ERROR" "$logs/$name" && kill $pid 2>/dev/null
		sleep 0.3
	done
	if wait $pid && ! grep -q "SCRIPT ERROR" "$logs/$name"; then
		echo "ok    $name"
	else
		echo "FAIL  $name"; cat "$logs/$name"; touch "$logs/failed"
	fi
}
"$GODOT" --headless --path . --import >/dev/null 2>&1
for file in tests/test_*.gd; do
	name="$(basename "$file" .gd)"
	if [ "$name" = test_bot_matches ]; then
		for part in 2 3 4 levels; do run "${name}_$part" --script "res://$file" -- "$part" & done
	else
		run "$name" --script "res://$file" &
	fi
done
wait
[ ! -e "$logs/failed" ]; status=$?
rm -r "$logs"
exit $status
