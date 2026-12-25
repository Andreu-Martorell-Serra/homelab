# syntax=docker/dockerfile:1
# Barcodes amb prefix públic /barcodes.
# El repositori font (APPS_DIR/Barcodes) no es modifica: aquesta imatge en
# construeix una còpia i adapta els recursos estàtics perquè funcions sota
# https://<DOMAIN>/barcodes/ (Caddy en treu el prefix abans del reverse_proxy).
# Els grep fan fallar el build si el projecte canvia les rutes i cal revisar-ho.
FROM maven:3.9.15-eclipse-temurin-25 AS build
WORKDIR /workspace
COPY pom.xml .
COPY src ./src
RUN set -eu; \
    cd src/main/resources/static; \
    grep -Fq 'href="/styles.css"' index.html; \
    grep -Fq 'src="/i18n.js"' index.html; \
    grep -Fq 'src="/app.js"' index.html; \
    grep -Fq 'href="/"' index.html; \
    grep -Fq '"/api/encode"' app.js; \
    grep -Fq '"/api/decode"' app.js; \
    sed -i \
      -e 's|href="/styles.css"|href="/barcodes/styles.css"|g' \
      -e 's|src="/i18n.js"|src="/barcodes/i18n.js"|g' \
      -e 's|src="/app.js"|src="/barcodes/app.js"|g' \
      -e 's|href="/"|href="/barcodes/"|g' \
      index.html; \
    sed -i \
      -e 's|"/api/encode"|"/barcodes/api/encode"|g' \
      -e 's|"/api/decode"|"/barcodes/api/decode"|g' \
      app.js; \
    grep -Fq 'href="/barcodes/styles.css"' index.html; \
    grep -Fq 'src="/barcodes/i18n.js"' index.html; \
    grep -Fq 'src="/barcodes/app.js"' index.html; \
    grep -Fq 'href="/barcodes/"' index.html; \
    grep -Fq '"/barcodes/api/encode"' app.js; \
    grep -Fq '"/barcodes/api/decode"' app.js
RUN mvn --batch-mode --no-transfer-progress clean package

FROM eclipse-temurin:25-jre
WORKDIR /app
COPY --from=build /workspace/target/barcodes-1.0-SNAPSHOT.jar /app/app.jar
USER 10001:10001
EXPOSE 8080
ENV PORT=8080
ENTRYPOINT ["java", "-XX:MaxRAMPercentage=75.0", "-jar", "/app/app.jar"]
