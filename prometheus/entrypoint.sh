#!/bin/sh
# Render prometheus.yml from the template using the container environment.
#
# Prometheus itself does not support ${VAR} expansion in its configuration
# file (it would parse the literal text), so do the substitution here and
# point Prometheus at the rendered copy in /tmp (a tmpfs in compose).
set -eu

: "${DEVICE_TARGET:?DEVICE_TARGET must be set, e.g. 192.168.1.133:80}"
: "${SCRAPE_INTERVAL:?SCRAPE_INTERVAL must be set, e.g. 60s}"

template=/etc/prometheus/prometheus.yml.tmpl
rendered=/tmp/prometheus.yml

sed \
  -e "s|__DEVICE_TARGET__|${DEVICE_TARGET}|g" \
  -e "s|__SCRAPE_INTERVAL__|${SCRAPE_INTERVAL}|g" \
  "$template" > "$rendered"

exec /bin/prometheus --config.file="$rendered" "$@"
