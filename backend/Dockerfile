FROM node:24.24.0-slim@sha256:57701ab7c5e907b8a28c043c4ae5dad66156fc2016bc05602f07d688cf2c0202 AS base
WORKDIR /app

ENV NODE_ENV=production

FROM base AS builder-base

# renovate: datasource=npm depName=pnpm
ENV PNPM_VERSION=12.28.0

RUN npm install --global pnpm@${PNPM_VERSION}


FROM builder-base AS builder

COPY . .
RUN pnpm install --frozen-lockfile && \
    pnpm run build && \
    pnpm prune --prod


FROM base AS runner

COPY --from=builder /app/node_modules /app/node_modules
COPY --from=builder /app/dist /app/dist

EXPOSE 8080
CMD [ "node", "--enable-source-maps", "dist/main.js" ]
