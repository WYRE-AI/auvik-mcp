FROM node:26-alpine AS builder
ARG GITHUB_TOKEN
WORKDIR /app
COPY package*.json ./
COPY .npmrc ./.npmrc
RUN if [ -n "$GITHUB_TOKEN" ]; then \
      echo "//npm.pkg.github.com/:_authToken=$GITHUB_TOKEN" >> .npmrc; \
    fi \
 && npm ci --ignore-scripts \
 && rm -f .npmrc
COPY . .
RUN npm run build

FROM node:26-alpine AS production

# Pull patched busybox (1.38.0-r13+) for CVE-2026-124747, CVE-2026-38753,
# CVE-2026-38755 and CVE-2025-60876; the node:26-alpine base still ships 1.38.0-r9
RUN apk upgrade --no-cache busybox busybox-binsh
# OCI label links the GHCR package to this repository,
# enabling GITHUB_TOKEN write access from Actions workflows.
LABEL org.opencontainers.image.source="https://github.com/WYRE-AI/auvik-mcp"
LABEL io.modelcontextprotocol.server.name="io.github.WYRE-AI/auvik-mcp"
RUN addgroup -g 1001 -S appuser && adduser -S appuser -u 1001 -G appuser
WORKDIR /app
COPY --from=builder /app/dist ./dist
COPY --from=builder /app/node_modules ./node_modules
COPY package*.json ./
RUN npm prune --omit=dev && npm cache clean --force
USER appuser
EXPOSE 8080
HEALTHCHECK --interval=30s --timeout=10s --start-period=5s --retries=3 \
  CMD wget --no-verbose --tries=1 --spider http://localhost:8080/health || exit 1
# 0.0.0.0 is safe here only because startup refuses to listen without
# CONDUIT_S2S_SECRET. AUTH_MODE=gateway never falls back to image env credentials.
ENV NODE_ENV=production MCP_TRANSPORT=http MCP_HTTP_PORT=8080 MCP_HTTP_HOST=0.0.0.0 AUTH_MODE=gateway LOG_LEVEL=info
CMD ["node", "dist/index.js"]