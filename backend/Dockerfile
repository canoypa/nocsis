FROM node:26.15.1-slim@sha256:a74d637856659a6f5bb7e8e815a0c9c0be1901711ae0d0279c1e8a53e8d0c27e AS base
WORKDIR /app

ENV NODE_ENV=production

FROM base AS builder-base

# renovate: datasource=npm depName=pnpm
ENV PNPM_VERSION=12.30.1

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
