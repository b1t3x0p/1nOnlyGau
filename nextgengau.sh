#!/usr/bin/env bash
# bittu_paramhunter.sh — Final working version (wildcards + target list + param discovery)
set -euo pipefail
IFS=$'\n\t'

OUTROOT="outputs_params"
CHECK_ALIVE=0
DEEP_MODE=0
PARALLEL_JOBS=3
SLEEP_BETWEEN=0.5

ARGS=()
while [[ $# -gt 0 ]]; do
  case "$1" in
    --alive) CHECK_ALIVE=1; shift ;;
    --deep) DEEP_MODE=1; shift ;;
    *) ARGS+=("$1"); shift ;;
  esac
done

[[ ${#ARGS[@]} -eq 0 ]] && { echo "Usage: $0 target.com | *.target.com | targets.txt [--alive] [--deep]"; exit 1; }

sanitize(){ printf '%s' "$1" | tr -c 'A-Za-z0-9._-' '_' | sed 's/^_//;s/_$//'; }
timestamp(){ date +"%F_%H-%M-%S"; }

targets=()
input="${ARGS[0]}"
if [[ -f "$input" ]]; then
  mapfile -t targets < <(grep -v '^\s*#' "$input" | sed '/^\s*$/d')
else
  targets=("${ARGS[@]}")
fi

runid="$(timestamp)"
outroot="$(pwd)/${OUTROOT}/run_${runid}"
mkdir -p "$outroot"
echo "[+] Output: $outroot"

resolve_wildcards() {
  local dom="$1"
  local subs_file="$2"
  echo "[*] Resolving wildcards for $dom"
  local base="${dom#*.}"
  >"$subs_file"
  if command -v subfinder >/dev/null 2>&1; then
    subfinder -d "$base" -silent >> "$subs_file" 2>/dev/null || true
  fi
  if command -v amass >/dev/null 2>&1; then
    amass enum -passive -d "$base" -o - >> "$subs_file" 2>/dev/null || true
  fi
  curl -s "https://crt.sh/?q=%25.${base}&output=json" | jq -r '.[].name_value' 2>/dev/null | sed 's/\*\.//' >> "$subs_file" || true
  sort -u -o "$subs_file" "$subs_file"
}

worker() {
  local domain="$1"
  local clean
  clean=$(sanitize "$domain")
  local ddir="${outroot}/${clean}"
  mkdir -p "$ddir"
  local tmp="${ddir}/tmp"
  mkdir -p "$tmp"

  echo "[*] Collecting params from $domain"

  local proto="$domain"
  [[ "$proto" != http* ]] && proto="https://$proto"

  if command -v waybackurls >/dev/null 2>&1; then
    printf '%s\n' "$domain" | waybackurls > "${tmp}/wayback.txt" 2>/dev/null || true
  fi
  if command -v gau >/dev/null 2>&1; then
    gau --subs "$domain" > "${tmp}/gau.txt" 2>/dev/null || true
  fi
  if [[ $DEEP_MODE -eq 1 && $(command -v waymore >/dev/null 2>&1) ]]; then
    waymore -i "$domain" -mode U -o "${tmp}/waymore.txt" >/dev/null 2>&1 || true
  fi
  if command -v paramspider >/dev/null 2>&1; then
    paramspider -d "$domain" -o "${tmp}/paramspider_raw.txt" >/dev/null 2>&1 || true
  fi
  if command -v hakrawler >/dev/null 2>&1; then
    printf '%s\n' "$proto" | hakrawler -depth 2 -plain > "${tmp}/hakrawler.txt" 2>/dev/null || true
  fi
  if command -v gospider >/dev/null 2>&1; then
    gospider -s "$proto" -d 2 -t 6 -o "${tmp}/gospider" >/dev/null 2>&1 || true
    if [[ -d "${tmp}/gospider" ]]; then
      grep -Eo 'https?://[^ ]+' "${tmp}/gospider"/* > "${tmp}/gospider.txt" 2>/dev/null || true
    fi
  fi

  find "$tmp" -type f -name "*.txt" -print0 2>/dev/null | xargs -0 cat 2>/dev/null | sort -u > "${tmp}/all_urls.txt" || true
  grep -Eo 'https?://[^ ]+\?[^ ]*' "${tmp}/all_urls.txt" | sort -u > "${ddir}/${clean}_params_raw.txt" || true
  grep -Eo 'https?://[^ ]+\?[^ ]*' "${tmp}/paramspider_raw.txt" 2>/dev/null | sort -u >> "${ddir}/${clean}_params_raw.txt" || true
  sort -u -o "${ddir}/${clean}_params_raw.txt" "${ddir}/${clean}_params_raw.txt"

  sed -E 's/=[^&]*/=FUZZ/g' "${ddir}/${clean}_params_raw.txt" | sort -u > "${ddir}/${clean}_params_play.txt" || true

  if [[ $CHECK_ALIVE -eq 1 && -s "${ddir}/${clean}_params_raw.txt" && $(command -v httpx >/dev/null 2>&1; echo $?) -eq 0 ]]; then
    httpx -l "${ddir}/${clean}_params_raw.txt" -silent -status-code -title -o "${ddir}/${clean}_params_alive.txt" 2>/dev/null || true
  fi

  echo "[+] Done: $domain ($(wc -l < "${ddir}/${clean}_params_raw.txt" || echo 0) params)"
}

export -f worker resolve_wildcards sanitize

final_targets=()
for t in "${targets[@]}"; do
  if [[ "$t" == \** ]]; then
    subs_file="${outroot}/$(sanitize "$t")_subs.txt"
    resolve_wildcards "$t" "$subs_file"
    if [[ -s "$subs_file" ]]; then
      while IFS= read -r s; do final_targets+=("$s"); done < "$subs_file"
    fi
  else
    final_targets+=("$t")
  fi
done
final_targets=( $(printf "%s\n" "${final_targets[@]}" | sort -u) )

pids=()
for d in "${final_targets[@]}"; do
  worker "$d" &
  pids+=("$!")
  sleep "$SLEEP_BETWEEN"
  while [[ ${#pids[@]} -ge $PARALLEL_JOBS ]]; do
    wait -n 2>/dev/null || wait "${pids[0]}" 2>/dev/null || true
    new=()
    for pid in "${pids[@]}"; do
      if kill -0 "$pid" 2>/dev/null; then new+=("$pid"); fi
    done
    pids=("${new[@]}")
  done
done
wait

cat "${outroot}"/*/*_params_raw.txt 2>/dev/null | sort -u > "${outroot}/all_params_combined.txt" || true
echo "[✓] Completed. All params -> ${outroot}/all_params_combined.txt"
