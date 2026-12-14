# Multi-stage build for the Goffe-sur-Semois Citizen Portal
# Stage 1: Build the React app
FROM node:22-alpine@sha256:2dcba0c1231f6aeb65339ab6c76a46f4c1e5f697de5a48243abdcbf50edbc498 AS builder

WORKDIR /app

# Copy package files
COPY package.json package-lock.json ./
RUN npm ci

# Copy source and build
COPY . .
RUN npm run build

# Stage 2: Serve with nginx
# Unprivileged variant: runs as uid 101 on 8080, no root, no privileged port.
FROM nginxinc/nginx-unprivileged:1.27-alpine@sha256:65e3e85dbaed8ba248841d9d58a899b6197106c23cb0ff1a132b7bfe0547e4c0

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

# Template nginx config so PORTAL_SECRET is injected at container start (not baked into the image).
# Only this one variable: the portal no longer holds the gatekeeper key (VULN-73),
# and a wider filter lets any stray environment variable rewrite nginx directives.
ENV NGINX_ENVSUBST_FILTER="^PORTAL_SECRET$"
COPY nginx.conf /etc/nginx/templates/default.conf.template

# Fail with a readable message (not nginx's "unknown variable" crash-loop)
# when a required runtime secret was not supplied.
# --chmod because the image's user is unprivileged and cannot chmod after COPY
COPY --chmod=0755 05-validate-env.sh /docker-entrypoint.d/05-validate-env.sh

EXPOSE 8080

HEALTHCHECK --interval=5s --timeout=3s --retries=10 \
  CMD wget -qO- http://127.0.0.1:8080/ || exit 1
