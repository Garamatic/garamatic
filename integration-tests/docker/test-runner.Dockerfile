# ═══════════════════════════════════════════════════════════════════════════
# Integration Test Runner
# ═══════════════════════════════════════════════════════════════════════════

FROM node:20-alpine

# Install required packages
RUN apk add --no-cache \
    curl \
    jq \
    bash \
    docker-cli \
    docker-compose \
    wait4ports

WORKDIR /runner

# Copy package files
COPY package.json package-lock.json* ./

# Install dependencies
RUN npm install

# Copy test files
COPY tests/ ./tests/
COPY scripts/ ./scripts/

# Make scripts executable
RUN chmod +x scripts/*.sh

# The contract validator lives under /integration-contracts, so its `require('ajv')`
# resolves from /integration-contracts/node_modules and /node_modules — not from
# /runner/node_modules. NODE_PATH closes that gap, which removes the runtime
# `npm install` into the (read-only) contracts mount.
ENV NODE_PATH=/runner/node_modules

# Run as the image's built-in unprivileged user (uid 1000) instead of root.
# The mounted result directories are writable because this uid matches the
# usual first account on Linux hosts; on a host whose uid differs, pass
# `--user <uid>:<gid>` to `docker compose run`.
RUN chown -R node:node /runner
USER node

# Default command: wait for services and run tests
CMD ["./scripts/run-integration-tests.sh"]
