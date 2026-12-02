FROM node:22-alpine AS runtime
WORKDIR /app

RUN addgroup -S komico && adduser -S komico -G komico

COPY service/package.json ./service/package.json
COPY service/src ./service/src
COPY app/assets/config/clips_channels.json ./app/assets/config/clips_channels.json

RUN mkdir -p /app/service/data && chown -R komico:komico /app/service/data

USER komico
WORKDIR /app/service
ENV PORT=8787
ENV HOST=0.0.0.0
EXPOSE 8787

HEALTHCHECK --interval=30s --timeout=5s --start-period=10s --retries=3 \
  CMD node -e "fetch('http://127.0.0.1:8787/health').then(r => process.exit(r.ok ? 0 : 1)).catch(() => process.exit(1))"

CMD ["node", "src/server.mjs"]
