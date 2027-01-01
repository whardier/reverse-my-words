#!/bin/bash
# Watch the macOS clipboard. When it holds a share.google link, replace it with
# the original URL. Universal Clipboard then offers that URL to your phone.
#
#   ./unshare-clipboard.sh                 watch until Ctrl-C
#   ./unshare-clipboard.sh <share-url>     expand one link, print it, and exit
#
# INTERVAL=0.5 ./unshare-clipboard.sh      poll faster (default: 1 second)
#
# Uses only tools that ship with macOS, and works with its bash 3.2.

INTERVAL="${INTERVAL:-1}"
UA='Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15'
export LC_ALL=en_US.UTF-8 # keep non-ASCII text intact through pbpaste/pbcopy

log() { printf '%s  %s\n' "$(date +%H:%M:%S)" "$*" >&2; }

is_share_url() {
  [[ "$1" =~ ^https?://share\.google/[A-Za-z0-9_-]+/?([?#][^[:space:]]*)?$ ]]
}

# Pages on the way to the original URL, as opposed to the original URL itself.
is_google_hop() {
  is_share_url "$1" || [[ "$1" =~ ^https?://(www\.)?google\.[a-z.]+/share\.google\? ]]
}

# Drop the "shem" tracking parameter that Google appends to the original URL.
strip_tracking() {
  case "$1" in
    *[?\&]shem=*)
      printf '%s' "$1" | sed -E 's/([?&])shem=[^&#]*&?/\1/; s/[?&](#|$)/\1/' ;;
    *) printf '%s' "$1" ;;
  esac
}

# Print the original URL. Follows redirects one at a time and stops at the first
# one that leaves Google's share pages, so the destination is never contacted.
expand() {
  local url="$1" next hop
  for hop in 1 2 3 4 5; do
    next=$(curl -sS --max-time 10 --retry 2 -A "$UA" -o /dev/null \
      -w '%{redirect_url}' "$url") || return 1
    case "$next" in
      '') log "No redirect from $url"; return 1 ;;
      https://consent.google.*|*://*google.*/sorry/*)
        log "Google asked for consent or a captcha: $next"; return 1 ;;
      http://*|https://*) ;;
      *) log "Unexpected redirect: $next"; return 1 ;;
    esac
    if ! is_google_hop "$next"; then
      strip_tracking "$next"
      return 0
    fi
    url="$next"
  done
  log "Too many redirects"
  return 1
}

trim() {
  local s="$1"
  s="${s#"${s%%[![:space:]]*}"}"
  printf '%s' "${s%"${s##*[![:space:]]}"}"
}

if [ $# -gt 0 ]; then
  is_share_url "$1" || { log "Not a share.google link: $1"; exit 2; }
  expand "$1" && echo
  exit
fi

command -v pbpaste >/dev/null || { log "pbpaste not found: run this on macOS"; exit 1; }
trap 'echo; exit 0' INT TERM
log "Watching the clipboard for share.google links (Ctrl-C to stop)"

last=''
while true; do
  clip=$(pbpaste 2>/dev/null)
  if [ "$clip" != "$last" ]; then
    last="$clip"
    link=$(trim "$clip")
    if is_share_url "$link"; then
      if original=$(expand "$link"); then
        # Don't overwrite something copied while the lookup was running.
        if [ "$(pbpaste 2>/dev/null)" = "$clip" ]; then
          printf '%s' "$original" | pbcopy
          last="$original"
          log "$link -> $original"
        fi
      else
        log "Could not expand $link (clipboard left alone; copy it again after something else to retry)"
      fi
    fi
  fi
  sleep "$INTERVAL"
done
