#!/bin/sh
# ============================================================================
# FILE: entrypoint.sh
# LOCATION: deployment/render/entrypoint.sh
# ============================================================================
# PURPOSE:
#    Container bootstrap for Render: nginx on Render's public $PORT, NestJS on
#    loopback 127.0.0.1:3000.
# ROLE IN PROJECT:
#    Render injects PORT for the public listener. The backend also reads PORT,
#    so it is started with its own fixed internal port instead; both binding
#    the same port would fail. FRONTEND_ORIGIN defaults to Render's public
#    https URL so CORS and secure cookies match the browser origin.
# ============================================================================

set -eu

PUBLIC_PORT="${PORT:-10000}"
BACKEND_PORT="${AURVIN_BACKEND_PORT:-3000}"

# Default the exact browser origin to the service's onrender.com URL. Set
# FRONTEND_ORIGIN explicitly when serving from a custom domain.
if [ -z "${FRONTEND_ORIGIN:-}" ] && [ -n "${RENDER_EXTERNAL_URL:-}" ]; then
  FRONTEND_ORIGIN="${RENDER_EXTERNAL_URL%/}"
  export FRONTEND_ORIGIN
fi

# Substitute only our two placeholders; nginx's own $variables stay intact.
export PUBLIC_PORT BACKEND_PORT
envsubst '${PUBLIC_PORT} ${BACKEND_PORT}' \
  < /app/deployment/render/nginx.conf.template > /tmp/nginx.conf
nginx -t -q -e /dev/stderr -c /tmp/nginx.conf
nginx -e /dev/stderr -c /tmp/nginx.conf

# node replaces the shell so Render's SIGTERM reaches Nest's drain hooks.
cd /app/backend
PORT="$BACKEND_PORT" exec node dist/main.js
