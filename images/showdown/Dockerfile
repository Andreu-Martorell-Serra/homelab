FROM node:22.24.0-bookworm-slim AS build

ARG SHOWDOWN_COMMIT=73e1f782bf3a5f161d729377a605f820a30c9514

RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates git \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /opt/pokemon-showdown

RUN git init \
    && git remote add origin https://github.com/smogon/pokemon-showdown.git \
    && git fetch --depth 1 origin "${SHOWDOWN_COMMIT}" \
    && git checkout --detach FETCH_HEAD \
    && npm ci --omit=dev \
    && npm run build \
    && rm -rf .git

FROM node:22.24.0-bookworm-slim

WORKDIR /app

COPY --from=build --chown=node:node /opt/pokemon-showdown/ /app/
COPY --chown=node:node config.js /app/config/config.js

USER node

EXPOSE 8000

CMD ["node", "pokemon-showdown", "start", "--skip-build"]
