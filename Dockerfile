# Container image for the JobConnect API.
#
# Build and run locally (requires Docker):
#   docker build -t jobconnect-api .
#   docker run -p 5000:5000 --env-file .env jobconnect-api

# Small official Node.js image (Debian, so bcrypt's prebuilt binary works).
FROM node:24-slim

ENV NODE_ENV=production
WORKDIR /app

# Install dependencies first, in their own layer: Docker reuses this layer on
# later builds as long as package*.json don't change, which makes rebuilds fast.
# --omit=dev skips test tools (Jest etc.), keeping the image small.
COPY package.json package-lock.json ./
RUN npm ci --omit=dev && npm cache clean --force

# Then the application code (tests, docs and git history are excluded by .dockerignore).
COPY src ./src
COPY scripts ./scripts

# Don't run as root: if the app were ever compromised, the attacker would
# have fewer permissions inside the container.
USER node

# The server reads PORT from the environment (hosting platforms set it).
EXPOSE 5000

# Lets Docker (and some platforms) know whether the app is actually responding.
HEALTHCHECK --interval=30s --timeout=5s --start-period=20s --retries=3 \
  CMD node -e "fetch('http://127.0.0.1:' + (process.env.PORT || 5000) + '/health').then((r) => process.exit(r.ok ? 0 : 1)).catch(() => process.exit(1))"

# Start node directly (not via npm) so it receives stop signals and can shut down gracefully.
CMD ["node", "src/server.js"]
