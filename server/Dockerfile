# syntax=docker/dockerfile:1.7
# Multi-arch: docker buildx build --platform linux/amd64,linux/arm64 -t readr-server .
# CI puts a Flutter web build into web-dist/ first; without it the image serves only the API.

ARG NODE_VERSION=24

FROM node:${NODE_VERSION}-bookworm-slim AS build
WORKDIR /app
COPY package.json package-lock.json ./
RUN npm ci --no-audit --no-fund
COPY tsconfig.json tsconfig.build.json ./
COPY src ./src
RUN npm run build && npm prune --omit=dev --no-audit --no-fund

FROM node:${NODE_VERSION}-bookworm-slim AS runtime
# Calibre adds ~400 MB; build with --build-arg WITH_CALIBRE=false if MOBI/AZW3 conversion is not needed.
ARG WITH_CALIBRE=true
ENV NODE_ENV=production \
    PORT=8080 \
    HOST=0.0.0.0 \
    DATA_DIR=/data \
    OCR_LANGS=deu+eng \
    STATIC_DIR=/app/web \
    QT_QPA_PLATFORM=offscreen

RUN apt-get update \
 && apt-get install -y --no-install-recommends \
      ca-certificates tini unar poppler-utils \
      tesseract-ocr tesseract-ocr-deu tesseract-ocr-eng \
 && if [ "$WITH_CALIBRE" = "true" ]; then apt-get install -y --no-install-recommends calibre; fi \
 && rm -rf /var/lib/apt/lists/*

WORKDIR /app
COPY --from=build /app/package.json ./
COPY --from=build /app/node_modules ./node_modules
COPY --from=build /app/dist ./dist
COPY web-dist/ ./web/
COPY --chmod=755 docker-entrypoint.sh /usr/local/bin/readr-entrypoint
# `docker compose exec readr readr-admin user add alice --admin` manages accounts offline.
# It goes through the entrypoint too, so files it creates belong to the server user.
RUN printf '#!/bin/sh\nexec readr-entrypoint node /app/dist/cli.js "$@"\n' > /usr/local/bin/readr-admin \
 && chmod 755 /usr/local/bin/readr-admin \
 && rm -f ./web/.gitkeep \
 && mkdir -p /data && chown node:node /data

# No USER: the entrypoint starts as root only to give /data to READR_UID:READR_GID
# (default 1000, "node"), then drops to that user before anything else runs.
VOLUME ["/data"]
EXPOSE 8080
HEALTHCHECK --interval=30s --timeout=5s --start-period=30s --retries=3 \
  CMD node -e "fetch('http://127.0.0.1:'+(process.env.PORT||8080)+'/api/health').then(r=>process.exit(r.ok?0:1)).catch(()=>process.exit(1))"

# Last, so a new release number does not rebuild the layers above.
ARG READR_VERSION=dev
ENV READR_VERSION=${READR_VERSION}

# tini reaps the worker processes Calibre and tesseract leave behind.
ENTRYPOINT ["/usr/bin/tini", "--", "readr-entrypoint"]
CMD ["node", "dist/index.js"]
