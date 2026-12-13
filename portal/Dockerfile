# Multi-stage build for the Goffe-sur-Semois Citizen Portal
# Stage 1: Build the React app
FROM node:22-alpine AS builder

WORKDIR /app

# Copy package files
COPY package.json package-lock.json ./
RUN npm ci

# Copy source and build
COPY . .
RUN npm run build

# Stage 2: Serve with nginx
# Unprivileged variant: runs as uid 101 on 8080, no root, no privileged port.
FROM nginxinc/nginx-unprivileged:1.27-alpine

# Alpine point releases lag the CVE feed: this image shipped 80 HIGH/CRITICAL
# advisories in base packages (libssl3, libxml2, libexpat, curl) that all had
# fixes available upstream. Trivy image scan, 2026-12-13 — see
# security-review/sca/. Upgrading at build time keeps the pinned base tag while
# taking the patched packages. Re-scan after any base change.
# apk needs root; the image switches back to its uid-101 user immediately after.
USER root
RUN apk upgrade --no-cache
USER 101

# Copy built assets
COPY --from=builder /app/dist /usr/share/nginx/html

# Template nginx config so GATEKEEPER_API_KEY is injected at container start (not baked into the image)
ENV NGINX_ENVSUBST_FILTER="^(GATEKEEPER_API_KEY|PORTAL_SECRET)$"
COPY nginx.conf /etc/nginx/templates/default.conf.template

# Fail with a readable message (not nginx's "unknown variable" crash-loop)
# when a required runtime secret was not supplied.
# --chmod because the image's user is unprivileged and cannot chmod after COPY
COPY --chmod=0755 05-validate-env.sh /docker-entrypoint.d/05-validate-env.sh

EXPOSE 8080

HEALTHCHECK --interval=5s --timeout=3s --retries=10 \
  CMD wget -qO- http://127.0.0.1:8080/ || exit 1
