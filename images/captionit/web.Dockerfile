# syntax=docker/dockerfile:1
# Build de producció del frontend de CaptionIt (Vite multi-pàgina) + Apache
# estàtic endurit. El context és ${APPS_DIR}/CaptionIt/frontend (no es modifica
# el repo font; el seu .dockerignore ja exclou node_modules, dist, .git i .env*).
#
# URLs de mateix origen: Caddy publica /api/* -> PostgREST i /sse/* -> SSE.
FROM node:22.21.1-alpine AS build
WORKDIR /app

COPY package.json package-lock.json ./
RUN npm ci

COPY . .

ARG VITE_API_URL=/api
ARG VITE_SSE_URL=/sse/events
ARG VITE_BROADCAST_URL=/sse
ENV VITE_API_URL=${VITE_API_URL} \
    VITE_SSE_URL=${VITE_SSE_URL} \
    VITE_BROADCAST_URL=${VITE_BROADCAST_URL}

RUN npm run build

FROM php:8.3-apache-bookworm

# No arrenca cap index.html per defecte: només el build de Vite.
RUN rm -rf /var/www/html/*
COPY --from=build /app/dist/ /var/www/html/
