#!/usr/bin/env bash
# Mount real MCP servers and exercise them. Never fail fast; log everything.
set -u
D=target/release/mcpfs-fusefs
pip install -q 'mcp<2'
python3 -c 'import mcp; print("mcp sdk", mcp.__version__ if hasattr(mcp,"__version__") else "?")'
npm view @modelcontextprotocol/server-everything version
work=$(mktemp -d)
cmd() { echo "+ $*"; timeout 30 "$@"; echo "[rc=$?]"; }

mount_and() { # name mountpoint args...
  local name=$1 m=$2; shift 2
  mkdir -p "$m"
  echo "===== $name ====="
  "$D" mount "$@" >"$work/$name.log" 2>&1 &
  local pid=$!
  for i in $(seq 1 300); do mountpoint -q "$m" && break; kill -0 $pid 2>/dev/null || break; sleep 0.2; done
  if ! mountpoint -q "$m"; then echo "MOUNT FAILED"; cat "$work/$name.log"; return 1; fi
  echo "mounted pid=$pid"
}
umount_it() { fusermount3 -u -- "$1"; sleep 1; echo "--- daemon log $2"; tail -50 "$work/$2.log"; }

exercise() {
  local m=$1
  cmd find "$m" -maxdepth 4
  cmd ls -la "$m" "$m/tools" 
  if [ -d "$m/resources" ]; then
    find "$m/resources" -type f | head -40 | while read -r f; do
      echo "## $f"; timeout 20 head -c 300 "$f" | od -c | head -5; echo "[rc=${PIPESTATUS[0]}]"
      getfattr -d -m '^user\.mcp\.' "$f" 2>&1 | head -6
    done
  fi
  for t in "$m"/tools/*; do echo "## help $t"; timeout 20 "$t" --help | head -40; done
}

# 5. FastMCP stdio
M=$work/fm
if mount_and fm "$M" stdio:// "$M" --resource 'data://items/42' -- python3 .ci/fastmcp_server.py; then
  exercise "$M"
  T=$M/tools
  cmd "$T/opt_int" --n 3
  cmd "$T/opt_int" --n null
  cmd "$T/opt_int" --s 007
  cmd "$T/opt_int" --s null
  cmd "$T/opt_int" --s 12
  cmd "$T/lists" --items '["a","b"]'
  cmd "$T/lists" --items a
  cmd "$T/enums" --color red
  cmd "$T/enums" --color red --mode b
  cmd "$T/nested" --p '{"x":1}'
  cmd "$T/floaty" --f 1.5 --b
  cmd "$T/floaty" --f 2 --b false
  cmd "$T/no_args" </dev/null
  cmd "$T/no_args"
  cmd "$T/unicode_out"
  cmd "$T/fails"
  echo "+ big"; timeout 60 "$T/big" --n 20000000 | wc -c; echo "[rc=${PIPESTATUS[0]}]"
  cmd cat "$M/resources/data/items/42"
  cmd cat "$M/resources/data/dir/~value"
  cmd cat "$M/resources/data/dir/child"
  cmd ls -la "$M/resources/file/~empty" "$M/resources/data/static"
  cmd find "$M/resources" -type f
  echo "+ bin"; timeout 20 cat "$M/resources/data/static/bin" | sha256sum; python3 -c 'import hashlib;print(hashlib.sha256(bytes(range(256))).hexdigest())'
  cmd stat -c '%s %n' "$M/resources/data/static/bin" "$M/resources/data/static/hello.txt"
  cmd getfattr -d -m - "$M/tools/opt_int"
  echo "+ big sizes"; for n in 1 4091 4092 4093 8192 1000000 16777000 16777300; do printf '%s ' $n; timeout 60 "$T/big" --n $n | wc -c; done
  echo "+ concurrent"; pids=(); for i in 1 2 3 4 5 6 7 8 9 10; do "$T/opt_int" --n $i & pids+=($!); done; wait "${pids[@]}"
  echo "+ pipe json"; echo '{"n":5}' | "$T/opt_int"; echo "[rc=$?]"
  echo "+ via bash"; bash "$T/opt_int" --n 9; echo "[rc=$?]"
  echo "+ via symlink"; ln -s "$T/opt_int" "$work/link"; "$work/link" --n 10; echo "[rc=$?]"
  echo "+ via PATH"; PATH="$T:$PATH" opt_int --n 11; echo "[rc=$?]"
  echo "+ relative"; (cd "$M" && ./tools/opt_int --n 12; echo "[rc=$?]"; cd tools && ./opt_int --n 13; echo "[rc=$?]")
  cmd "$M/search" --resources static
  umount_it "$M" fm
fi

# 6. FastMCP streamable http
python3 .ci/fastmcp_server.py http >"$work/fmh-srv.log" 2>&1 &
SPID=$!
for i in $(seq 1 100); do curl -s -o /dev/null localhost:8765/mcp && break; sleep 0.3; done
M=$work/fmh
if mount_and fmh "$M" http://127.0.0.1:8765/mcp "$M"; then
  exercise "$M"
  cmd "$M/tools/opt_int" --n 3
  cmd "$M/tools/fails"
  umount_it "$M" fmh
fi
kill $SPID; tail -20 "$work/fmh-srv.log"
echo PROBE DONE
