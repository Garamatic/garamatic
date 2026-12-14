# ═══════════════════════════════════════════════════════════════════════════
# Demo Seeder Image
#
# Waits for all services to be healthy, then seeds them via APIs.
# Based on node:20-alpine for a small footprint.
# ═══════════════════════════════════════════════════════════════════════════

FROM node:20-alpine@sha256:fb4cd12c85ee03686f6af5362a0b0d56d50c58a04632e6c0fb8363f609372293

# Install curl and wait-for-it
RUN apk add --no-cache curl bash netcat-openbsd

WORKDIR /seeder

# Copy seeding data and scripts
COPY data/ ./data/
COPY data-desgoffe/ ./data-desgoffe/
COPY lib/ ./lib/
COPY scripts/ ./scripts/
COPY seed.js ./

# Make scripts executable
RUN chmod +x scripts/*.sh

# Run as the image's existing unprivileged user. It only calls HTTP APIs, so it
# needs no root.
RUN chown -R node:node /seeder
USER node

# Default: run the seed orchestrator
CMD ["node", "seed.js"]
