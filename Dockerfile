# Static console for the MyNFT contract: no dependencies, no build step.
FROM node:26-alpine

RUN echo "os-refresh 2026-12-11" && apk upgrade --no-cache

ENV NODE_ENV=production \
    PORT=3000

WORKDIR /app

COPY --chown=node:node package.json server.js ./
COPY --chown=node:node web ./web

USER node

EXPOSE 3000

CMD ["node", "server.js"]
