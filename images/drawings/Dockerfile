# syntax=docker/dockerfile:1
# DRAWINGS amb prefix públic /drawings.
# El repositori font (APPS_DIR/DRAWINGS) no es modifica: aquesta imatge en
# construeix una còpia i adapta les rutes JS i l'historial del navegador al
# prefix públic /drawings. La resta d'enllaços (Thymeleaf, redirects i formularis)
# els genera Spring amb X-Forwarded-Prefix: /drawings, que posa Caddy.
# Els grep fan fallar el build si el projecte canvia les rutes i cal revisar-ho.
FROM maven:3.9-eclipse-temurin-25 AS build
WORKDIR /workspace
COPY pom.xml .
COPY src ./src
RUN set -eu; \
    cd src/main/resources/static/js; \
    grep -Fq '"/drawings/save"' editor-state.js; \
    grep -Fq '"/drawings/events"' editor-state.js; \
    grep -Fq '"/drawings/data"' editor-state.js; \
    grep -Fq '"/drawings/editor?id="' editor-persistence.js; \
    grep -Fq '`/drawings/editor?id=' editor-persistence.js; \
    grep -Fq '`/drawings/editor?id=${encodeURIComponent(drawing.id)}`' editor-realtime.js; \
    sed -i \
      -e 's|"/drawings/save"|"/drawings/drawings/save"|g' \
      -e 's|"/drawings/events"|"/drawings/drawings/events"|g' \
      -e 's|"/drawings/data"|"/drawings/drawings/data"|g' \
      editor-state.js; \
    sed -i \
      -e 's|"/drawings/editor?id="|"/drawings/drawings/editor?id="|g' \
      -e 's|`/drawings/editor?id=|`/drawings/drawings/editor?id=|g' \
      editor-persistence.js; \
    sed -i \
      -e 's|`/drawings/editor?id=|`/drawings/drawings/editor?id=|g' \
      editor-realtime.js; \
    grep -Fq '"/drawings/drawings/save"' editor-state.js; \
    grep -Fq '"/drawings/drawings/events"' editor-state.js; \
    grep -Fq '"/drawings/drawings/data"' editor-state.js; \
    grep -Fq '"/drawings/drawings/editor?id="' editor-persistence.js; \
    grep -Fq '`/drawings/drawings/editor?id=' editor-persistence.js; \
    grep -Fq '`/drawings/drawings/editor?id=${encodeURIComponent(drawing.id)}`' editor-realtime.js
RUN mvn -B verify

FROM eclipse-temurin:25-jre
WORKDIR /app
COPY --from=build --chown=10001:10001 /workspace/target/*.jar app.jar
USER 10001:10001
EXPOSE 8080
ENTRYPOINT ["java", "-jar", "app.jar"]
