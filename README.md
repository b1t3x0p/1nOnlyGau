# 1NOnlyGau 🔥  
**Advanced Parameter Recon & Crawling Engine**  
*Author: Karan Vaniya (Bitex)*

---

> Single-file install & usage guide — everything you need to run, extend, and integrate **1NOnlyGau**.  
> Copy this file as `README.md` (or `TOOLS_INSTALL.md`) into your repo.

---

## What is 1NOnlyGau?
`1NOnlyGau` is a recon-first, **parameter-focused** automation toolkit built for bug hunters.  
It collects URLs from archives and crawlers, discovers parameters (including hidden/JS-driven ones), produces FUZZ-ready lists, and optionally checks liveness so you can feed results into `dalfox`, `sqlmap`, `ffuf`, `nuclei`, etc.

Main goals:
- Maximum parameter coverage (archives + passive + active + JS)
- Clean, deduped outputs ready for scanners
- Wildcard support (`*.target.com`) with automatic subdomain resolution
- Safe, throttled, resumable runs

---

## Quick facts / meta
- Repo name: **1NOnlyGau**
- Primary script: `nextgengau.sh` (param discovery)
- Output dir (example): `outputs_params/run_YYYY-MM-DD_HH-MM-SS/`
- Author: **Karan Vaniya** (Bitex)
- License: **MIT** (suggested)

---

## Features
- Accepts single domain, wildcard (`*.example.com`) or list file (`targets.txt`)
- Subdomain enumeration for wildcards (uses `subfinder` / `amass` / crt.sh fallback)
- Collectors: `gau`, `waybackurls`, `waymore`, `ParamSpider`, `Arjun`, `hakrawler`, `gospider`
- Extracts:
  - `*_params_raw.txt` — all raw parameterized URLs found
  - `*_params_play.txt` — FUZZ-ready (`=FUZZ`)
  - `*_params_alive.txt` — alive endpoints (if `--alive`)
  - `all_params_combined.txt` — deduped union across run
- Safe outputs (no root writes), throttled concurrency, optional resume

---

## One-file quick usage
Make script executable and run with options:

```bash
# single domain
bash nextgengau.sh example.com

# wildcard subdomain discovery then param hunt
bash nextgengau.sh '*.example.com'

# list from file + deep collectors + alive check
bash nextgengau.sh targets.txt --deep --alive
