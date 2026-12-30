| Server | Method | wrk | Requests/sec | Avg latency | p99 latency | Errors | Server CPU | Peak RSS |
|---|---|---|---:|---:|---:|---:|---:|---:|
| blood-fast | GET | `-t4 -c100` | 455,505 | 204 µs | 762 µs | 0 | 447% | 4.0 MB |
| blood-fast | POST | `-t4 -c100` | 417,142 | 224 µs | 842 µs | 0 | 457% | 4.0 MB |
| blood-fast | GET | `-t8 -c400` | 542,835 | 724 µs | 3750 µs | 0 | 565% | 4.2 MB |
| blood-fast | POST | `-t8 -c400` | 545,925 | 716 µs | 3230 µs | 0 | 581% | 4.2 MB |
| blood-orig | GET | `-t4 -c100` | 232,791 | 438 µs | 1230 µs | 0 | 65% | 2.7 MB |
| blood-orig | POST | `-t4 -c100` | 229,839 | 443 µs | 1230 µs | 0 | 65% | 2.7 MB |
| blood-orig | GET | `-t8 -c400` | 225,201 | 1900 µs | 3840 µs | 0 | 65% | 2.9 MB |
| blood-orig | POST | `-t8 -c400` | 228,977 | 1860 µs | 3270 µs | 0 | 66% | 2.9 MB |
| go-orig | GET | `-t4 -c100` | 169,612 | 718 µs | 3140 µs | 0 | 664% | 18.5 MB |
| go-orig | POST | `-t4 -c100` | 140,734 | 890 µs | 4210 µs | 0 | 661% | 18.3 MB |
| go-orig | GET | `-t8 -c400` | 169,149 | 2640 µs | 10550 µs | 0 | 675% | 26.4 MB |
| go-orig | POST | `-t8 -c400` | 148,653 | 3060 µs | 13230 µs | 0 | 682% | 26.4 MB |
