# http_benchmarks

The same small JSON HTTP server (`GET /ping` and `POST /ping`) in Blood and Go, with a script that benchmarks them with `wrk` and a [README.md](README.md) that reports the results and why they differ.

- `blood/`: a Blood workspace. `orig/` (package `bench`) is the server as first written, on `http.serve` (one io_uring reactor). `fast/` (package `fast`, `fast.blood`) serves the same `bench.Bench` routes on `BENCH_REACTORS` `http.serve_on` reactors that share one listener. Port 8081.
- `go/orig/`: the Go server as first written, `net/http` and `encoding/json/v2`. Port 8080.
- `bench.sh`: builds each server and runs `wrk` against it, pinned to separate cores; writes `results/`.

## Skills

Follow the `zen-of-projects` Skill (its "Blood Projects" section for `blood/`). For the Blood language, follow the `blood` Skill; for design, domain modeling, effects and testing strategy, follow `zen-of-james`. They come from the `skills` and `blood-skill` MCP servers; read the relevant ones before working.

## MCP

`skills` and `blood-skill`, in `.mcp.json` (enabled in `.claude/settings.json`) and `.kiro/settings/mcp.json`. In Claude Code their tools may be deferred: load them with ToolSearch.

## Build, Test & Dev Workflow

```bash
(cd blood && blood pkg fetch && blood check && blood lint && blood test && blood build bench.main --release -o bin/orig && blood build fast.main --release -o bin/fast)
(cd go/orig && go vet ./... && go build -o bin/orig .)
./bench.sh            # all servers, 30 s per run; D=10 ./bench.sh blood-fast for one
```

- On NixOS: `nix-shell -p clang lld go wrk util-linux curl --run '...'`.
- `bench.sh` pins the server to `SERVER_CPUS` (default `0-3,8-11`) and `wrk` to `CLIENT_CPUS` (default `4-7,12-15`): 4 physical cores each on an 8-core, hyperthreaded machine. Change both on other machines.
- Rerun `bench.sh` before changing the numbers in README.md, and keep the machine otherwise idle.

## Maintenance routine

`.factory/MAINTENANCE.md`, run by a scheduled routine.

## Exceptions

- `fast.reactor_count` defaults to 4 rather than the CPU count: `std.os.cpu_count` needs `std.os.Libc`, which needs the package to declare `ffi`.
- The Blood workspace is in `blood/`, not the repository root, so CI's Blood job runs there, with `workdir: blood` for setup-blood and `working-directory: blood` for better-cache-action.
- `go/orig` has no tests: it's kept as first written, for comparison.
