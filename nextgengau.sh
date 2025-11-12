#!/usr/bin/env bash
# Bittu Recon Engine v3 — Resumable, Parallel, Deep, Bug-hunter friendly
# Flags:
#   --deep        : enable deep sources (gau, waymore, otx)
#   --alive       : check alive URLs with httpx (if installed)
#   --params      : extract param URLs (contains '?')
#   --parallel N  : run N domains in parallel (uses GNU parallel if present)
#   --resume      : skip domains already done (per-run state)
#   --force       : ignore resume and re-run domains
#   --master      : append unique URLs to master_urls.txt (uses anew if installed)
#
set -euo pipefail
IFS=$'\n\t'

# ------------- Config -------------
OUTROOT="outputs"
CONCURRENT_DEFAULT=4
SLEEP_BETWEEN_STARTS=0.6
DEEP_MODE=0
CHECK_ALIVE=0
EXTRACT_PARAMS=0
PARALLEL_JOBS=$CONCURRENT_DEFAULT
USE_RESUME=0
FORCE=0
USE_MASTER=0
# ----------------------------------

# --- parse args ---
ARGS=()
while [[ $# -gt 0 ]]; do
  case "$1" in
    --deep) DEEP_MODE=1; shift ;;
    --alive) CHECK_ALIVE=1; shift ;;
    --params) EXTRACT_PARAMS=1; shift ;;
    --resume) USE_RESUME=1; shift ;;
    --force) FORCE=1; shift ;;
    --master) USE_MASTER=1; shift ;;
    --parallel) PARALLEL_JOBS="$2"; shift 2 ;;
    *) ARGS+=("$1"); shift ;;
  esac
done

# --- helpers ---
sanitize(){ printf '%s' "$1" | tr -c 'A-Za-z0-9._-' '_' | sed 's/^_//;s/_$//'; }
tool_warn(){ command -v "$1" >/dev/null 2>&1 || echo "[i] Optional tool not found: $1"; }
timestamp(){ date +"%F_%H-%M-%S"; }

# --- get targets ---
targets=()
if [[ ${#ARGS[@]} -eq 0 ]]; then
  read -rp "Enter domain or file path: " input
  if [[ -f "$input" ]]; then
    mapfile -t targets < <(grep -v '^\s*#' "$input" | sed '/^\s*$/d')
  else
    IFS=', ' read -r -a parts <<< "$input"
    targets=("${parts[@]}")
  fi
else
  if [[ ${#ARGS[@]} -eq 1 && -f "${ARGS[0]}" ]]; then
    mapfile -t targets < <(grep -v '^\s*#' "${ARGS[0]}" | sed '/^\s*$/d')
  else
    targets=("${ARGS[@]}")
  fi
fi

[[ ${#targets[@]} -eq 0 ]] && echo "No targets found. Exiting." && exit 1

# --- prepare run dir and state ---
runid=$(timestamp)
outdir="${OUTROOT}/run_${runid}"
mkdir -p "$outdir"
state_dir="${outdir}/state"
mkdir -p "$state_dir"
summary_file="${outdir}/summary.json"
echo "[+] Output: $outdir"

# --- warn about optional tools ---
for t in curl jq waybackurls hakrawler katana gospider gau waymore httpx anew parallel; do tool_warn "$t"; done

# --- domain worker (idempotent) ---
worker() {
  domain="$1"
  clean=$(sanitize "$domain")
  domain_out="${outdir}/${clean}"
  mkdir -p "$domain_out"
  done_flag="${state_dir}/${clean}.done"

  if [[ $USE_RESUME -eq 1 && -f "$done_flag" && $FORCE -eq 0 ]]; then
    echo "[SKIP] $domain (already done)"
    return 0
  fi

  echo "[*] START $domain"
  tmp="${domain_out}/tmp"; mkdir -p "$tmp"

  proto="$domain"
  [[ "$proto" != http* ]] && proto="https://$proto"

  # --- base collectors ---
  if command -v waybackurls >/dev/null 2>&1; then
    printf '%s\n' "$domain" | waybackurls > "${tmp}/wayback.txt" 2>/dev/null || true
  else
    host="${domain#*://}"; host="${host%%/*}"
    curl -s "http://web.archive.org/cdx/search/cdx?url=${host}/*&output=json&fl=original&collapse=urlkey&limit=2000" \
      | jq -r '.[1:][]?[0] // empty' > "${tmp}/wayback_cdx.txt" 2>/dev/null || true
  fi

  command -v hakrawler >/dev/null 2>&1 && { printf '%s\n' "$proto" | hakrawler -depth 2 -plain > "${tmp}/hakrawler.txt" 2>/dev/null || true; }
  command -v katana >/dev/null 2>&1 && { katana -u "$proto" -depth 2 -silent > "${tmp}/katana.txt" 2>/dev/null || true; }
  command -v gospider >/dev/null 2>&1 && { gospider -s "$proto" -d 2 -t 8 -o "${tmp}/gospider" >/dev/null 2>&1 || true; \
    [[ -d "${tmp}/gospider" ]] && grep -Eo 'https?://[^ ]+' "${tmp}/gospider"/* 2>/dev/null | sort -u > "${tmp}/gospider.txt" || true; }

  # --- deep mode extras ---
  if [[ $DEEP_MODE -eq 1 ]]; then
    command -v gau >/dev/null 2>&1 && { gau --subs "$domain" > "${tmp}/gau.txt" 2>/dev/null || true; }
    command -v waymore >/dev/null 2>&1 && { waymore -i "$domain" -mode U -o "${tmp}/waymore.txt" >/dev/null 2>&1 || true; }
    # OTX
    host="${domain#*://}"; host="${host%%/*}"
    curl -s "https://otx.alienvault.com/api/v1/indicators/domain/${host}/url_list?limit=500" \
      | jq -r '.url_list[]?.url // empty' > "${tmp}/otx.txt" 2>/dev/null || true
  fi

  # --- merge/dedupe ---
  find "$tmp" -type f -name "*.txt" -print0 2>/dev/null | xargs -0 cat 2>/dev/null | sed 's/\r$//' | sort -u > "${domain_out}/${clean}_merged.txt" || true

  # --- extract params if asked ---
  if [[ $EXTRACT_PARAMS -eq 1 ]]; then
    grep -Eo 'https?://[^ ]+\?[^ ]*' "${domain_out}/${clean}_merged.txt" | sort -u > "${domain_out}/${clean}_params.txt" || true
  fi

  # --- httpx alive check ---
  if [[ $CHECK_ALIVE -eq 1 && -s "${domain_out}/${clean}_merged.txt" && $(command -v httpx >/dev/null 2>&1; echo $?) -eq 0 ]]; then
    httpx -l "${domain_out}/${clean}_merged.txt" -silent -status-code -title -o "${domain_out}/${clean}_alive.txt" 2>/dev/null || true
  fi

  # --- append to master if asked ---
  if [[ $USE_MASTER -eq 1 && -s "${domain_out}/${clean}_merged.txt" ]]; then
    if command -v anew >/dev/null 2>&1; then
      cat "${domain_out}/${clean}_merged.txt" | anew master_urls.txt >/dev/null 2>&1 || true
    else
      # safe append (dedupe later)
      cat "${domain_out}/${clean}_merged.txt" >> master_urls_raw.txt || true
    fi
  fi

  # --- optional post-scan hooks (comment/uncomment as you like) ---
  # Example: nuclei quick run (requires nuclei installed and templates)
  # if command -v nuclei >/dev/null 2>&1; then
  #   nuclei -l "${domain_out}/${clean}_alive.txt" -t ~/nuclei-templates/ -o "${domain_out}/${clean}_nuclei.txt" || true
  # fi

  # Example: dalfox for XSS auto-scan on param URLs
  # if command -v dalfox >/dev/null 2>&1 && [[ -s "${domain_out}/${clean}_params.txt" ]]; then
  #   dalfox file "${domain_out}/${clean}_params.txt" -o "${domain_out}/${clean}_dalfox.txt" || true
  # fi

  # mark done (resume)
  date -u +"%Y-%m-%dT%H:%M:%SZ" > "$done_flag"
  echo "[+] DONE $domain"
}

export -f worker sanitize

# --- run faster: GNU parallel or background fallback ---
if command -v parallel >/dev/null 2>&1; then
  echo "[*] Running with GNU parallel (jobs=$PARALLEL_JOBS)"
  printf '%s\n' "${targets[@]}" | parallel -j "$PARALLEL_JOBS" --delay 0.5 worker {}
else
  echo "[*] GNU parallel not found; using background jobs (jobs=$PARALLEL_JOBS)"
  pids=()
  for t in "${targets[@]}"; do
    # spawn
    worker "$t" &
    pids+=("$!")
    sleep "$SLEEP_BETWEEN_STARTS"
    # throttle
    while [[ ${#pids[@]} -ge $PARALLEL_JOBS ]]; do
      wait -n 2>/dev/null || wait "${pids[0]}" 2>/dev/null || true
      new=()
      for pid in "${pids[@]}"; do kill -0 "$pid" 2>/dev/null && new+=("$pid"); done
      pids=("${new[@]}")
    done
  done
  wait
fi

# --- final master consolidation if no anew ---
if [[ $USE_MASTER -eq 1 && ! command -v anew >/dev/null 2>&1 && -f master_urls_raw.txt ]]; then
  sort -u master_urls_raw.txt -o master_urls.txt || true
  rm -f master_urls_raw.txt || true
fi

# --- build JSON summary ---
echo "[*] Generating summary.json"
jq -n '{run: "'"$runid"'", generated: "'$(date -u +%Y-%m-%dT%H:%M:%SZ)'"}' > "$summary_file"
# append per-domain counts
for d in "${targets[@]}"; do
  c=$(sanitize "$d")
  merged="${outdir}/${c}/${c}_merged.txt"
  alive="${outdir}/${c}/${c}_alive.txt"
  paramsf="${outdir}/${c}/${c}_params.txt"
  merged_count=0; alive_count=0; params_count=0
  [[ -f "$merged" ]] && merged_count=$(wc -l < "$merged" || echo 0)
  [[ -f "$alive" ]] && alive_count=$(wc -l < "$alive" || echo 0)
  [[ -f "$paramsf" ]] && params_count=$(wc -l < "$paramsf" || echo 0)
  jq --arg dom "$d" --argjson m $merged_count --argjson a $alive_count --argjson p $params_count \
     '. + {($dom): {merged: $m, alive: $a, params: $p}}' "$summary_file" > "${summary_file}.tmp" && mv "${summary_file}.tmp" "$summary_file"
done

echo "[✓] Run complete. Summary: $summary_file"
echo "Outputs: $outdir"
