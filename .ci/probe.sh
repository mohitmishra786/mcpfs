#!/usr/bin/env bash
# Mount real MCP servers and exercise them. Never fail fast; log everything.
set -u
D=target/release/mcpfs-fusefs
pip install -q 'mcp[cli]' >/dev/null 2>&1 || pip install -q mcp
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

# 1. server-everything stdio
M=$work/ev
if mount_and ev "$M" stdio:// "$M" -- npx -y @modelcontextprotocol/server-everything stdio; then
  exercise "$M"
  T=$M/tools
  for t in echo; do cmd "$T/$t" --message 'hi there'; done
  cmd "$T/get-sum" --a 1 --b 2
  cmd "$T/get-sum" --a 1.5 --b 2
  cmd "$T/get-tiny-image"
  cmd "$T/get-env"
  cmd "$T/get-structured-content" --location 'New York'
  cmd "$T/get-annotated-message" --messageType error
  cmd "$T/get-resource-links" --count 2
  cmd "$T/get-resource-reference" --resourceType Text --resourceId 3
  cmd "$T/trigger-long-running-operation" --duration 2 --steps 2
  cmd "$T/trigger-long-running-operation" --duration 8 --steps 2
  cmd "$T/gzip-file-as-resource" --name x
  cmd "$M/search" echo
  umount_it "$M" ev
fi

# 2. server-everything streamable http
npx -y @modelcontextprotocol/server-everything streamableHttp >"$work/evhttp-srv.log" 2>&1 &
SPID=$!
for i in $(seq 1 100); do curl -s -o /dev/null localhost:3001/mcp && break; sleep 0.3; done
M=$work/evh
if mount_and evh "$M" http://localhost:3001/mcp "$M"; then
  exercise "$M"
  cmd "$M/tools/echo" --message hi
  cmd "$M/tools/get-sum" --a 3 --b 4
  umount_it "$M" evh
fi
kill $SPID; tail -20 "$work/evhttp-srv.log"

# 3. filesystem server
mkdir -p "$work/fsroot/sub"; echo content > "$work/fsroot/sub/f.txt"
M=$work/fs
if mount_and fs "$M" stdio:// "$M" -- npx -y @modelcontextprotocol/server-filesystem "$work/fsroot"; then
  exercise "$M"
  cmd "$M/tools/read_text_file" --path "$work/fsroot/sub/f.txt"
  cmd "$M/tools/read_text_file" --path "$work/fsroot/sub/f.txt" --head 1
  cmd "$M/tools/list_directory" --path "$work/fsroot"
  cmd "$M/tools/read_multiple_files" --paths "[\"$work/fsroot/sub/f.txt\"]"
  cmd "$M/tools/directory_tree" --path "$work/fsroot"
  cmd "$M/tools/list_allowed_directories"
  umount_it "$M" fs
fi

# 4. memory
M=$work/mem
if mount_and mem "$M" stdio:// "$M" -- npx -y @modelcontextprotocol/server-memory; then
  exercise "$M"
  cmd "$M/tools/create_entities" --entities '[{"name":"a","entityType":"t","observations":["o"]}]'
  cmd "$M/tools/read_graph"
  umount_it "$M" mem
fi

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
