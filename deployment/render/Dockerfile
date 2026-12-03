# ============================================================================
# FILE: Dockerfile
# LOCATION: deployment/render/Dockerfile
# PURPOSE: One-container image for a Render web service (build context = repo root).
# ROLE IN PROJECT: nginx listens on Render's $PORT, serves the built SPA and
#   proxies /api to the NestJS backend, which binds 127.0.0.1:3000 by design.
#   The backend therefore still sees a loopback peer with X-Forwarded-Proto
#   https, which its auth/admin ingress checks require.
# KEY COMPONENTS: frontend build, backend build + prune, Debian runtime with
#   nginx and the Node binary, entrypoint that wires $PORT and keeps node
#   as the main process.
# ============================================================================

# ---- Frontend (Vite SPA) ---------------------------------------------------
FROM node:24-bookworm-slim AS frontend
WORKDIR /app/frontend
COPY frontend/package.json frontend/package-lock.json ./
RUN npm ci
COPY frontend/ ./
# Only browser setting allowed; never put credentials or identity in VITE_*.
ENV VITE_API_BASE=/api
RUN npm run build

# ---- Backend (NestJS) ------------------------------------------------------
# Debian, not Alpine: @livekit/rtc-node ships glibc prebuilt binaries.
FROM node:24-bookworm-slim AS backend
WORKDIR /app/backend
COPY backend/package.json backend/package-lock.json ./
RUN npm ci
COPY backend/ ./
RUN npm run build && npm prune --omit=dev

# ---- Runtime ---------------------------------------------------------------
# Debian nginx image (ships envsubst) plus the Node binary from the same
# Debian release, so no package manager runs at build time.
FROM nginx:1.27-bookworm
COPY --from=backend /usr/local/bin/node /usr/local/bin/node
ENV NODE_ENV=production
# Keep the checkout layout the backend resolves from its working directory:
# src/instructions/system.md and ../product_knowledge.md.
WORKDIR /app/backend
COPY --from=backend /app/backend/node_modules ./node_modules
COPY --from=backend /app/backend/dist ./dist
COPY backend/package.json ./
COPY backend/src/instructions/system.md ./src/instructions/system.md
COPY product_knowledge.md /app/product_knowledge.md
COPY --from=frontend /app/frontend/dist /app/frontend/dist
COPY deployment/render/nginx.conf.template /app/deployment/render/nginx.conf.template
COPY --chmod=755 deployment/render/entrypoint.sh /app/deployment/render/entrypoint.sh
# Unprivileged: nginx keeps its pid/temp files under /tmp.
USER nginx
EXPOSE 10000
ENTRYPOINT ["/app/deployment/render/entrypoint.sh"]
CMD []
