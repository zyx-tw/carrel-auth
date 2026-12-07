# The sign-in pages are a Keycloakify theme: Vite builds the pages, Maven packs
# them into a jar Keycloak loads as a provider.
FROM node:24-bookworm-slim AS theme
RUN apt-get update && apt-get install -y --no-install-recommends maven && rm -rf /var/lib/apt/lists/*
WORKDIR /theme
COPY theme/package.json theme/package-lock.json ./
RUN npm ci
COPY theme/ ./
RUN npm run build-keycloak-theme

# Keycloak is built once with its database and the theme, so a start skips the build.
FROM quay.io/keycloak/keycloak:26.8.2 AS build
ENV KC_DB=postgres \
    KC_HEALTH_ENABLED=true
COPY --from=theme /theme/dist_keycloak/keycloak-theme-for-kc-all-other-versions.jar /opt/keycloak/providers/carrel-theme.jar
RUN /opt/keycloak/bin/kc.sh build

FROM quay.io/keycloak/keycloak:26.8.2
COPY --from=build /opt/keycloak/ /opt/keycloak/
COPY realm/ /opt/carrel/realm/
ENTRYPOINT ["/opt/keycloak/bin/kc.sh"]
CMD ["start", "--optimized"]
