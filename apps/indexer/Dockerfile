# Build from the repository root:  docker build -f apps/indexer/Dockerfile -t hdv-indexer .
FROM node:22-slim
WORKDIR /app
COPY package.json package-lock.json* ./
COPY packages ./packages
COPY apps/indexer ./apps/indexer
COPY deployments ./deployments
RUN npm install --workspace @hdv/indexer --include-workspace-root
ENV NODE_ENV=production
WORKDIR /app/apps/indexer
EXPOSE 4000
CMD ["npx", "tsx", "src/main.ts"]
