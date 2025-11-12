# 1NOnlygau 🔥  
**Advanced Parameter Recon & Crawling Engine**  
_By [Karan Vaniya (Bittu)](https://github.com/b1t3x0p

---

## 🚀 Overview
`1NOnlygau` is a powerful **parameter-focused recon framework** built for bug hunters and web security researchers.  
It discovers URLs and parameters from any target (single domain, wildcard, or domain list) using a combination of high-signal tools like:

- **ParamSpider**
- **GAU (GetAllUrls)**
- **WaybackURLs**
- **Hakrawler**
- **GoSpider**
- **Waymore**
- **Subfinder / Amass (for wildcard enumeration)**
- **HTTPX** *(optional, for alive checking)*

The script merges all sources, extracts hidden parameters, builds `FUZZ`-ready payload lists, and outputs clean deduplicated results — ideal for `dalfox`, `sqlmap`, `ffuf`, and `nuclei` automation.

---

## ⚙️ Features
✅ Accepts **single domain**, **wildcard** (`*.target.com`), or **target list** (`targets.txt`)  
✅ Performs **subdomain enumeration** automatically (if wildcard used)  
✅ Collects URLs from **archives, crawlers, and param tools**  
✅ Extracts **parameters** and produces:
- `*_params_raw.txt` → all param URLs  
- `*_params_play.txt` → FUZZ-ready  
- `*_params_alive.txt` → alive endpoints (if `--alive` used)
✅ Creates one **combined list**: `all_params_combined.txt`  
✅ **Fast & safe** (parallel jobs, no root writes)  
✅ Runs on any **Linux / Kali / Termux / VPS**  
✅ Fully **open-source & scriptable**

---

## 🧠 Installation

### 1️⃣ Clone the repo
```bash
git clone https://github.com/b1t3x0p/1NOnlygau.git
cd 1nOnlyGau
chmod +x nextgengau.sh
