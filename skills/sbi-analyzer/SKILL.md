---
name: sbi-analyzer
description: Analyze an already-captured 5G SBI (Service Based Interface) HTTP/2 pcap with the sbi-analyzer tool (cloned from its repo at use time). Prints per-interface call counts and NF-pair volume, saves response bodies, and optionally emits replayable curl scripts. Use when the user asks to analyze/inspect/summarize/replay SBI traffic, Nnrf/Namf/Nsmf/Nudm/Nausf calls, or an existing core-network pcap. Capturing is ue-test's job, not this skill's.
---

# SBI Traffic Analysis (existing pcaps)

Analyzes an **already-captured** pcap. Capturing belongs to `ue-test` (`capture.sh` → `pcaps/`,
its filter includes SBI 7777/8000); this skill never runs tcpdump. Tooling = the sbi-analyzer repo,
cloned at use time into gitignored `sbi-analyzer/`; nothing vendored.

## Prerequisites

- Python 3.8+ (`scapy hpack tqdm`); clone once:
  ```bash
  git clone https://github.com/NextCoreAI-Lab/sbi-analyzer.git sbi-analyzer \
    || git clone https://gh-proxy.com/https://github.com/NextCoreAI-Lab/sbi-analyzer.git sbi-analyzer
  python3 -c 'import scapy, hpack, tqdm' 2>/dev/null || pip3 install scapy hpack tqdm
  ```
- Only cleartext HTTP/2 prior-knowledge SBI is decodable (TLS and HTTP/1.1 are not); one port per run.

## Workflow

1. **Input = an existing pcap path**, typically the ue-test capture `pcaps/cap-*.pcap`. Nothing to
   capture or detect here.
2. **Config** `sbi-analyzer/config.json`: `{"port": <7777 open5gs | 8000 free5gc | 80 OAI>,
   "pcap_path": "<abs pcap>"}`. Optional `"ip2nf": {"<ip>": "<NF>"}` only if NF names are wanted;
   without it pairs show raw IPs. No container inspection needed.
3. **Run**, tee-ing stdout (statistics live on stdout, not in summary.txt):
   `(cd sbi-analyzer && python3 analyze.py -c "$PWD/config.json" [--curl-scripts]) | tee sbi-analyzer/stats.txt`
   A positional pcap arg overrides `pcap_path`; port is config-only (no `--port` flag).
4. **Print the interface call counts**:
   ```bash
   awk '/5G SBI Interface Call Counts/{f=1} f{print} f&&/^Total/{exit}' sbi-analyzer/stats.txt
   ```
   (per-SBI-service calls + total; `Traffic Volume per NF Pair` is the next block).
   `sbi-analyzer/output/<pcap-stem>/summary.txt` is the per-request index, not the statistics.
5. **Responses / replay.** `responses/NNN_*.json` always; `requests/NNN_*.sh` only with
   `--curl-scripts` (`[NOT-REPLAYABLE]` = multipart/binary/corrupt, e.g. NAS/NGAP). Replay:
   `bash requests/NNN_*.sh -s -o /dev/null -w '%{http_code}\n'`; `TARGET_HOST`/`TARGET_PORT` override
   the original dst; scripts end `"$@"`. 404/400 on replay are semantic (stale IDs/transactions), not
   tool defects. Stale `responses/`+`requests/` are cleared each run.