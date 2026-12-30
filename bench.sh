#!/usr/bin/env bash
# Builds every server, then runs wrk against each one's /ping (GET, and POST with a JSON body).
#
#   ./bench.sh                 # all servers, 30 s per run
#   D=10 ./bench.sh blood-fast # one server, 10 s per run
#
# The server runs on SERVER_CPUS and wrk on CLIENT_CPUS (by default 4 physical cores each, with
# their hyperthread siblings, on an 8-core machine), so the two don't compete for a core.
# Results go to results/<server>.tsv and a Markdown table to results/results.md.
# Needs clang, lld, go, wrk and taskset on the PATH (on NixOS: nix-shell -p clang lld go wrk util-linux).
set -euo pipefail
cd "$(dirname "$0")"

D=${D:-30}
WARMUP=${WARMUP:-3}
SERVER_CPUS=${SERVER_CPUS:-0-3,8-11}
CLIENT_CPUS=${CLIENT_CPUS:-4-7,12-15}
LOADS=("-t4 -c100" "-t8 -c400")
ulimit -n 65536 2>/dev/null || ulimit -n 16384

# name | build dir | build command | run command | port
SERVERS=(
  "blood-orig|blood|blood build bench.main --release -o bin/orig|./bin/orig|8081"
  "blood-fast|blood|blood build fast.main --release -o bin/fast|env BENCH_REACTORS=${BENCH_REACTORS:-8} ./bin/fast|8081"
  "go-orig|go/orig|go build -o bin/orig .|./bin/orig|8080"
)

POST_LUA=$(mktemp --suffix=.lua)
trap 'rm -f "$POST_LUA"' EXIT
cat > "$POST_LUA" <<'EOF'
wrk.method = "POST"
wrk.body = '{"message":"hello"}'
wrk.headers["Content-Type"] = "application/json"
EOF

# CPU seconds (user + system) a process has used so far.
cpu_s() { awk -v hz="$(getconf CLK_TCK)" '{ printf "%.2f", ($14 + $15) / hz }' "/proc/$1/stat"; }

# wrk's latency to microseconds ("512.30us", "1.20ms", "1.01s").
to_us() { awk '{ v = $1; if (v ~ /us$/) { sub(/us$/, "", v); print v } else if (v ~ /ms$/) { sub(/ms$/, "", v); print v * 1000 } else { sub(/s$/, "", v); print v * 1000000 } }' <<< "$1"; }

wanted() { [ $# -eq 1 ] && return 0; local n=$1; shift; for w in "$@"; do [ "$w" = "$n" ] && return 0; done; return 1; }

mkdir -p results
for entry in "${SERVERS[@]}"; do
  IFS='|' read -r name dir build run port <<< "$entry"
  wanted "$name" "$@" || continue
  echo "== $name: building"
  (cd "$dir" && eval "$build")

  out="results/$name.tsv"
  printf 'server\tmethod\tload\trps\tavg_us\tp99_us\terrors\tserver_cpu_pct\trss_mb\n' > "$out"
  for load in "${LOADS[@]}"; do
    for method in GET POST; do
      (cd "$dir" && exec taskset -c "$SERVER_CPUS" $run > /dev/null 2>&1) &
      sleep 1
      pid=$(pgrep -n -f "${run##* }$")
      url="http://127.0.0.1:$port/ping"
      script=(); [ "$method" = POST ] && script=(-s "$POST_LUA")
      if [ "$method" = POST ]; then
        curl -fsS -H 'Content-Type: application/json' -d '{"message":"hello"}' "$url" > /dev/null
      else
        curl -fsS "$url" > /dev/null
      fi
      taskset -c "$CLIENT_CPUS" wrk $load -d"${WARMUP}s" "${script[@]}" "$url" > /dev/null
      c0=$(cpu_s "$pid"); t0=$(date +%s.%N)
      res=$(taskset -c "$CLIENT_CPUS" wrk $load -d"${D}s" --latency "${script[@]}" "$url")
      c1=$(cpu_s "$pid"); t1=$(date +%s.%N)
      rss=$(awk '/VmHWM/ { printf "%.1f", $2 / 1024 }' "/proc/$pid/status")
      kill "$pid"; wait "$pid" 2> /dev/null || true

      rps=$(awk '/Requests\/sec/ { printf "%d", $2 }' <<< "$res")
      avg=$(to_us "$(awk '$1 == "Latency" && $2 ~ /^[0-9]/ { print $2; exit }' <<< "$res")")
      p99=$(to_us "$(awk '$1 == "99%" { print $2 }' <<< "$res")")
      errs=$(awk '/Socket errors|Non-2xx/ { for (i = 1; i <= NF; i++) if ($i ~ /^[0-9]+,?$/) { gsub(",", "", $i); s += $i } } END { print s + 0 }' <<< "$res")
      cpu=$(awk -v a="$c0" -v b="$c1" -v s="$t0" -v e="$t1" 'BEGIN { printf "%d", (b - a) / (e - s) * 100 }')
      printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$name" "$method" "$load" "$rps" "$avg" "$p99" "$errs" "$cpu" "$rss" | tee -a "$out"
      sleep 1
    done
  done
done

{
  echo "| Server | Method | wrk | Requests/sec | Avg latency | p99 latency | Errors | Server CPU | Peak RSS |"
  echo "|---|---|---|---:|---:|---:|---:|---:|---:|"
  for f in results/*.tsv; do
    tail -n +2 "$f" | awk -F'\t' '{ printf "| %s | %s | `%s` | %\047d | %.0f µs | %.0f µs | %s | %s%% | %s MB |\n", $1, $2, $3, $4, $5, $6, $7, $8, $9 }'
  done
} > results/results.md
echo "== wrote results/results.md"
