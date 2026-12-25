# syntax=docker/dockerfile:1
# Build de producció del frontend de CaptionIt (Vite multi-pàgina) + Apache
# estàtic endurit. El context és ${APPS_DIR}/CaptionIt/frontend (no es modifica
# el repo font; el seu .dockerignore ja exclou node_modules, dist, .git i .env*).
#
# El frontend es publica sota /captionit/ (base fixada a vite.config.js) i
# totes les crides són de mateix origen a /captionit/api/*, que Caddy envia al
# backend captionit-api:8080.
FROM node:22.21.1-alpine AS build
WORKDIR /app

COPY package.json package-lock.json ./
RUN npm ci

COPY . .

RUN npm run build

FROM php:8.3-apache-bookworm

# No arrenca cap index.html per defecte: només el build de Vite.
RUN rm -rf /var/www/html/*
COPY --from=build /app/dist/ /var/www/html/
