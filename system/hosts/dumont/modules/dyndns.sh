# Body of the `dumont-dyndns` script; packaged by dyndns.nix with
# writeShellApplication, which adds the shebang, `set -euo pipefail`, the PATH
# and a shellcheck run at build time.
#
#   dumont-dyndns                 one check, as run by dyndns.service
#   dumont-dyndns check-ip ADDR   exit 0 if ADDR would be published, else 1
#
# Zone, record and token come from systemd credentials and never from the
# command line or the environment. Design: openspec change add-dumont-dyndns.

api="https://api.hetzner.cloud/v1"
# Tried in this order; the second only when the first gives no usable answer
echo_urls=("https://ipv4.nsupdate.info/myip" "https://ip.anysrc.net/plain")
ttl=60

log() { echo "$*" >&2; }
die() {
  log "error: $*"
  exit 1
}

# A single well-formed IPv4 address that can be a home connection's public
# address: not private, CGNAT, loopback, link-local, multicast or reserved.
plausible() {
  local octet='(0|[1-9][0-9]{0,2})' a b c d
  # No leading zeros: bash arithmetic would read them as octal
  [[ $1 =~ ^$octet\.$octet\.$octet\.$octet$ ]] || return 1
  a=${BASH_REMATCH[1]} b=${BASH_REMATCH[2]} c=${BASH_REMATCH[3]} d=${BASH_REMATCH[4]}
  if ((a > 255 || b > 255 || c > 255 || d > 255)); then return 1; fi
  # 0/8 "this network", 10/8 private, 127/8 loopback, 224/4 multicast, 240/4 reserved
  if ((a == 0 || a == 10 || a == 127 || a >= 224)); then return 1; fi
  if ((a == 100 && b >= 64 && b <= 127)); then return 1; fi # 100.64/10 CGNAT
  if ((a == 169 && b == 254)); then return 1; fi # link-local
  if ((a == 172 && b >= 16 && b <= 31)); then return 1; fi # private
  if ((a == 192 && b == 168)); then return 1; fi # private
  if ((a == 192 && b == 0 && (c == 0 || c == 2))); then return 1; fi # IETF, TEST-NET-1
  if ((a == 192 && b == 88 && c == 99)); then return 1; fi # 6to4 relay
  if ((a == 198 && (b == 18 || b == 19))); then return 1; fi # benchmarking
  if ((a == 198 && b == 51 && c == 100)); then return 1; fi # TEST-NET-2
  if ((a == 203 && b == 0 && c == 113)); then return 1; fi # TEST-NET-3
  return 0
}

if [[ ${1-} == check-ip ]]; then
  if plausible "${2-}"; then exit 0; else exit 1; fi
fi

# Prints the address an echo service reports, or fails
echo_ip() {
  local body
  body=$(curl -4 -sS --proto '=https' --max-time 10 --max-filesize 256 "$1") || return 1
  body=${body//$'\r'/}
  # $(…) already dropped trailing newlines; any left means more than one line
  [[ $body != *$'\n'* ]] || return 1
  plausible "$body" || return 1
  printf '%s' "$body"
}

creds=${CREDENTIALS_DIRECTORY:?not started by systemd with credentials}
zone=$(<"$creds/zone")
record=$(<"$creds/record")
token=$(<"$creds/token")
# These end up in URLs, JSON and a curl config; refuse anything unexpected
[[ $zone =~ ^[a-z0-9]([a-z0-9.-]*[a-z0-9])?$ ]] || die "zone name has unexpected characters"
[[ $record =~ ^[a-z0-9]([a-z0-9.-]*[a-z0-9])?$ ]] || die "record name has unexpected characters"
# The record is the label below the zone. A full name would be created as
# <name>.<zone>.<zone> and then even look healthy ("unchanged") from here.
[[ $record != "$zone" && $record != *".$zone" ]] || die "record name must be the label only, without the zone"
[[ $token =~ ^[A-Za-z0-9_-]+$ ]] || die "token has unexpected characters"

# --- 1. current public address -----------------------------------------------
ip=""
for url in "${echo_urls[@]}"; do
  if ip=$(echo_ip "$url"); then break; fi
  ip=""
  log "no usable answer from $url"
done
[[ -n $ip ]] || die "no echo service returned a plausible public address; record left untouched"

# --- 2. published address, asked from the authoritative servers ---------------
mapfile -t servers < <(dig +short +time=3 +tries=2 NS "$zone." | grep -E '^[A-Za-z0-9.-]+\.$' || true)
((${#servers[@]} > 0)) || die "no name servers found for the zone; record left untouched"

definite=""
published=()
for ns in "${servers[@]}"; do
  answer=$(dig +norecurse +noall +comments +answer +time=3 +tries=1 "@$ns" "$record.$zone." A 2>&1) || continue
  rcode=$(sed -n 's/.*status: \([A-Z]*\),.*/\1/p' <<<"$answer" | head -n 1)
  # Only an authoritative NOERROR or NXDOMAIN says what is published. A timeout,
  # SERVFAIL or REFUSED must not look like a missing record.
  [[ $rcode == NOERROR || $rcode == NXDOMAIN ]] || continue
  grep -qE '^;; flags:[^;]* aa[ ;]' <<<"$answer" || continue
  mapfile -t published < <(awk '!/^;/ && $4 == "A" { print $5 }' <<<"$answer")
  definite=$rcode
  break
done
[[ -n $definite ]] || die "no authoritative name server gave a definite answer; record left untouched"

if ((${#published[@]} == 1)) && [[ ${published[0]} == "$ip" ]]; then
  log "unchanged: $ip is published"
  exit 0
fi

# --- 3. write through the API -------------------------------------------------
resp=$(mktemp)
trap 'rm -f "$resp"' EXIT

# api METHOD PATH [JSON]: body goes to $resp, the HTTP status to stdout. The
# token reaches curl in a config on stdin, so it is in no command line.
api() {
  local args=(-4 -sS --proto '=https' --max-time 20 -K - -o "$resp" -w '%{http_code}' -X "$1" "$api$2")
  if [[ -n ${3-} ]]; then args+=(-H 'Content-Type: application/json' --data "$3"); fi
  printf 'header = "Authorization: Bearer %s"\n' "$token" | curl "${args[@]}"
}
api_error() { jq -r '.error.code // empty' "$resp" 2>/dev/null || true; }

status=$(api GET "/zones/$zone/rrsets/$record/A") || die "API read failed (no HTTP answer); record left untouched"
case $status in
  2??)
    action="updated"
    body=$(jq -nc --arg ip "$ip" '{records: [{value: $ip}]}')
    status=$(api POST "/zones/$zone/rrsets/$record/A/actions/set_records" "$body") || die "API update failed (no HTTP answer)"
    ;;
  404)
    [[ $(api_error) == not_found ]] || die "API read failed: HTTP 404 $(api_error); record left untouched"
    action="created"
    body=$(jq -nc --arg name "$record" --arg ip "$ip" --argjson ttl "$ttl" \
      '{name: $name, type: "A", ttl: $ttl, records: [{value: $ip}]}')
    status=$(api POST "/zones/$zone/rrsets" "$body") || die "API create failed (no HTTP answer)"
    ;;
  *)
    die "API read failed: HTTP $status $(api_error); record left untouched"
    ;;
esac
[[ $status == 2?? ]] || die "API write failed: HTTP $status $(api_error)"

log "$action: record now points to $ip (was: ${published[*]:-none}, HTTP $status)"
