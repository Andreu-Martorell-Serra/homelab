# syntax=docker/dockerfile:1
# Caddy 2.10.2 amb el mòdul de rate limit (github.com/mholt/caddy-ratelimit),
# que no ve inclòs a la imatge oficial. El commit està fixat per reproduïbilitat
# i el builder oficial té manifest multi-arquitectura (amd64/arm64).
FROM caddy:2.10.2-builder AS builder
RUN xcaddy build v2.10.2 \
    --with github.com/mholt/caddy-ratelimit@5625512f24f6f59d6f64fb3aafe5eecff0b286db

FROM caddy:2.10.2
COPY --from=builder /usr/bin/caddy /usr/bin/caddy
