# Stage 1: install production dependencies from the lock file and check the code
FROM node:22-alpine AS build
WORKDIR /app
COPY package.json package-lock.json ./
RUN npm ci --omit=dev
COPY telemetry.js server.js ./
RUN node --check telemetry.js && node --check server.js

# Stage 2: the image that runs. Distroless: no shell, no package manager, non-root user
FROM gcr.io/distroless/nodejs22-debian12:nonroot
ARG APP_VERSION=v3
ENV APP_VERSION=$APP_VERSION NODE_ENV=production
WORKDIR /app
COPY --from=build /app/node_modules ./node_modules
COPY --from=build /app/package.json /app/telemetry.js /app/server.js ./
EXPOSE 8080
USER nonroot
# Distroless starts node itself, so these are node's arguments: telemetry first, then the app
CMD ["--require", "./telemetry.js", "server.js"]
