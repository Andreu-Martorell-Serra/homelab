FROM node:22.24.0-bookworm-slim AS build

ARG SHOWDOWN_COMMIT=73e1f782bf3a5f161d729377a605f820a30c9514

RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates git \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /opt/pokemon-showdown

COPY package-lock.json /tmp/showdown-package-lock.json

RUN git init \
    && git remote add origin https://github.com/smogon/pokemon-showdown.git \
    && git fetch --depth 1 origin "${SHOWDOWN_COMMIT}" \
    && git checkout --detach FETCH_HEAD \
    && npm pkg set \
        'optionalDependencies.probe-image-size=7.6.0' \
        'optionalDependencies.nodemailer=11.4.1' \
        'dependencies.mysql2=3.27.0' \
        'overrides.websocket-driver=0.8.3' \
        'overrides.tar=8.2.4' \
        'overrides.brace-expansion=1.1.22' \
        'overrides.mocha.brace-expansion=2.1.8' \
        'overrides.cross-spawn=7.1.2' \
        'overrides.http-cache-semantics=4.3.0' \
        'overrides.ip-address=10.7.8' \
        'overrides.socks=2.8.11' \
        'overrides.minimatch=3.1.5' \
        'overrides.mocha.minimatch=9.0.9' \
        'overrides.tar-fs=2.1.6' \
        'overrides.@tootallnate/once=2.0.1' \
        'overrides.uuid=11.1.1' \
    && cp /tmp/showdown-package-lock.json package-lock.json \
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
