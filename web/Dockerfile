FROM node:24-alpine

WORKDIR /app/web
COPY web/package.json ./package.json
COPY web/server ./server
COPY web/public ./public
COPY Sources/TFTDomain/Resources/seed_snapshot.json /app/Sources/TFTDomain/Resources/seed_snapshot.json
COPY Sources/TFTDomain/Resources/curated_playbooks.json /app/Sources/TFTDomain/Resources/curated_playbooks.json
COPY Sources/TFTDomain/Resources/set19_extras.json /app/Sources/TFTDomain/Resources/set19_extras.json
COPY Sources/TFTDomain/Resources/tftacademy_seed.json /app/Sources/TFTDomain/Resources/tftacademy_seed.json
COPY docs/screenshots /app/docs/screenshots

ENV NODE_ENV=production
ENV HOST=0.0.0.0
ENV PORT=4310
ENV DATABASE_PATH=/data/tft_cloud.sqlite

VOLUME ["/data"]
EXPOSE 4310

CMD ["npm", "start"]
