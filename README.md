# http_benchmarks

The same small JSON server written in [Blood](https://github.com/anomalyco/blood) and Go, measured with [wrk](https://github.com/wg/wrk):

- `GET /ping` answers `{"message":"hello","status":"ok"}`.
- `POST /ping` with `{"message":"..."}` answers the message back with `"status":"ok"`.

Both send the same 141 bytes per response: 108 bytes of headers (`Date`, `Content-Type`, `Content-Length`) and a 33-byte body.

| Directory | What | Port |
|---|---|---|
| [`blood/orig`](blood/orig/main.blood) | The Blood server as first written: `@derive(http.Api)` routes on `http.serve(8081)` | 8081 |
| [`blood/fast`](blood/fast/fast.blood) | The same routes (it depends on `orig`) on 8 `http.serve_on` reactors sharing one listener | 8081 |
| [`go/orig`](go/orig/main.go) | The Go server as first written: `net/http` and `encoding/json/v2` | 8080 |

## Results

`./bench.sh`, 30 seconds per run after a 3-second warm-up. Each server ran on 4 physical cores (CPUs 0–3 and their hyperthreads 8–11) and wrk ran on the other 4 (4–7 and 12–15), so client and server never shared a core.

| Server | Method | wrk | Requests/sec | Avg latency | p99 latency | Server CPU | Peak RSS |
|---|---|---|---:|---:|---:|---:|---:|
| blood-fast | GET | `-t4 -c100` | 455,505 | 204 µs | 762 µs | 447% | 4.0 MB |
| blood-fast | POST | `-t4 -c100` | 417,142 | 224 µs | 842 µs | 457% | 4.0 MB |
| blood-fast | GET | `-t8 -c400` | 542,835 | 724 µs | 3,750 µs | 565% | 4.2 MB |
| blood-fast | POST | `-t8 -c400` | 545,925 | 716 µs | 3,230 µs | 581% | 4.2 MB |
| blood-orig | GET | `-t4 -c100` | 232,791 | 438 µs | 1,230 µs | 65% | 2.7 MB |
| blood-orig | POST | `-t4 -c100` | 229,839 | 443 µs | 1,230 µs | 65% | 2.7 MB |
| blood-orig | GET | `-t8 -c400` | 225,201 | 1,900 µs | 3,840 µs | 65% | 2.9 MB |
| blood-orig | POST | `-t8 -c400` | 228,977 | 1,860 µs | 3,270 µs | 66% | 2.9 MB |
| go-orig | GET | `-t4 -c100` | 169,612 | 718 µs | 3,140 µs | 664% | 18.5 MB |
| go-orig | POST | `-t4 -c100` | 140,734 | 890 µs | 4,210 µs | 661% | 18.3 MB |
| go-orig | GET | `-t8 -c400` | 169,149 | 2,640 µs | 10,550 µs | 675% | 26.4 MB |
| go-orig | POST | `-t8 -c400` | 148,653 | 3,060 µs | 13,230 µs | 682% | 26.4 MB |

No run had socket errors or non-2xx responses. "Server CPU" is the process's user plus system time during the run, where 100% is one CPU and 800% is all eight it was pinned to. Peak RSS is the process's high-water mark (`VmHWM`).

In short:

- **blood-orig** has 1.4–1.6 times Go's throughput on one thread, with a seventh to a ninth of Go's memory.
- **blood-fast** has 2.7–3.7 times Go's throughput, a quarter to a third of its average and p99 latency, and a fifth to a sixth of its memory.
- **Go** used the most CPU: nearly all 8 CPUs, against about 4.5–5.8 for blood-fast.

Machine: Intel Core i9-10885H (8 cores, 16 threads, a laptop CPU with turbo boost), Linux 7.4.0, Blood 0.0.28, Go 1.27.5, wrk 4.2.0. On a laptop, turbo and heat make repeated runs differ by about 5–10%, so treat smaller differences as noise.

## Why the numbers differ

These measurements come from `strace -f -c` while wrk ran (`-t2 -c50`, 5 s; strace slows every server, so only the ratios count) and from Go's `GODEBUG=gctrace=1`.

| System calls per request | blood-orig | blood-fast | go-orig |
|---|---:|---:|---:|
| Read the request | 1.0 `recvfrom` | 1.1 `recvfrom` | 1.0 `read` |
| Write the response | (in the ring) | (in the ring) | 1.0 `write` |
| Wait for events | 0.02 `io_uring_enter` | 0.17 `io_uring_enter` | 0.05 `epoll_pwait` |
| Threads waking each other | none | none | 0.25 `futex`, 0.09 `nanosleep`, 0.08 `sched_yield` |
| Other | | 0.06 `fcntl` | |

### Blood (orig) against Go: io_uring and no runtime

1. **Writes go through io_uring.** Blood's `http.serve` runs pkg/http's io_uring reactor on Linux. It reads with a direct `recvfrom` and queues each response as a send in the ring. One `io_uring_enter` call then submits about 50 of them and collects their results, about 0.02 calls per request. Go's `net/http` makes a `write` system call for every response, and a `read` for every request, so it crosses into the kernel twice per request where Blood crosses about once. On loopback, most of the CPU time is kernel time, so this difference matters most.
2. **No scheduler or garbage collector.** Go runs a goroutine per connection, multiplexed by its runtime over 8 OS threads (`GOMAXPROCS` follows the 8 pinned CPUs). When the netpoller finds a ready connection on one thread and the goroutine runs on another, the threads wake each other with `futex`, and idle threads spin (`sched_yield`, `nanosleep`) looking for work. That's about 0.4 extra system calls per request. Blood's reactor is a loop on one thread that owns its connections, so no thread hands work to another.
3. **Fewer allocations.** Go allocates per request: the `http.Request`, a header map, the response writer, a goroutine stack when the connection is new, and the JSON values. `gctrace` counted 2,338 collections in 10 seconds at 170k rps, about one every 4 ms, using 5% of the CPU. That's roughly 2.8 KB allocated per request against a 4 MB heap goal. Blood has no garbage collector: `@derive(http.Api)` and `@derive(std.Json)` generate the routing and the JSON code at compile time, and the reactor reuses its receive buffers between requests.
4. **Memory.** Blood's resident memory is the binary plus the connection buffers (2.7–4.2 MB). Go's (18–26 MB) adds goroutine stacks for 100–400 connections, the heap the GC lets grow before collecting, and the runtime itself.

The `POST` runs show the same gap. Go's `POST` is 12–17% slower than its `GET` because it decodes the body with reflection (`json.UnmarshalRead`). Blood's derived decoder costs too little to show up.

### Blood (fast) against Blood (orig): more cores, same io_uring path

`orig` runs one reactor on one thread, so however many CPUs it's given, it peaks at about 230k rps. Its process CPU time shows only 65% of one core. Some of the kernel's loopback work for its sockets is likely charged to wrk's threads instead, so that figure probably undercounts.

`fast` serves the same `bench.Bench` routes, which it imports from `orig`, on 8 threads (`BENCH_REACTORS`). Each thread calls `http.serve_on` on one shared listening socket, and the kernel hands each new connection to one of them. Every reactor is the same io_uring loop as `orig`'s, so it keeps the batching above and spreads it over 8 cores: 1.8–2.0 times `orig` at `-c100` and 2.4 times at `-c400`.

It doesn't reach 8 times:

- **wrk is the limit.** blood-fast used 447–581% of its 800%, so it had idle CPU while wrk's 4 cores were saturated. A larger client machine would likely show more.
- **Fewer requests share each `io_uring_enter`.** Spread over 8 rings, each has fewer ready connections at once, so there are 0.17 calls per request against `orig`'s 0.02.
- **Some overhead `orig` doesn't have.** blood-fast made 0.06 `fcntl` calls per request (41,652 in the profile, with only 50 connections open), so they aren't per-connection setup. I didn't track down what makes them.

### What was tried and not kept

- **`http.serve_sharded_until`**, pkg/http's built-in sharding, runs epoll reactors, not io_uring. It also takes the low-level `http.Handler`, so the derived `App` needs an adapter. It reached about 340k rps (unpinned, `-t4 -c100`).
- **One `SO_REUSEPORT` listener per reactor** (`http.listen_shards`), as Blood's own `bench/io-uring` does, instead of one shared listener. Its numbers were the same within noise (±4% across 4 and 8 reactors and both wrk loads), so `fast` keeps the simpler shared listener.
- **4 reactors instead of 8.** 4 matched or beat 8 at `-c100` (465k against 392k), but 8 won at `-c400` (525k against 490k). `bench.sh` uses 8, one per pinned CPU.

## Running it

```bash
./bench.sh                    # every server, 30 s per run; writes results/
D=10 ./bench.sh blood-fast    # one server, 10 s per run
```

It needs `clang`, `lld`, `blood`, `go`, `wrk`, `taskset` and `curl` (on NixOS: `nix-shell -p clang lld go wrk util-linux curl --run ./bench.sh`). The script pins the server to `SERVER_CPUS` (default `0-3,8-11`) and wrk to `CLIENT_CPUS` (default `4-7,12-15`). Set both to fit other machines, and set `BENCH_REACTORS` for blood-fast's thread count.

To run a server by hand:

```bash
cd blood && blood build fast.main --release -o bin/fast && BENCH_REACTORS=8 bin/fast
cd go/orig && go build -o bin/orig . && bin/orig
```

## Caveats

- Everything runs over loopback on one machine. There's no network or TLS, and the client and server share one memory bus and L3 cache.
- wrk reuses keep-alive connections, so the cost of opening connections hardly shows.
- This handler does almost nothing. With real work in a handler (a database, templates), the server's own overhead matters much less.
- Heroku blocks io_uring, so pkg/http falls back to epoll there (see ghskills' notes). Blood's advantage there would be smaller than here.
- `go/orig` is the code as first written, not tuned. Go could close part of the gap: `GOGC` or `GOMEMLIMIT` to collect less often, a pre-encoded `GET` response, or a non-`net/http` server such as fasthttp or gnet.
