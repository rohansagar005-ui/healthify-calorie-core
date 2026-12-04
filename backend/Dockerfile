FROM node:24-alpine
WORKDIR /app
COPY package*.json ./
RUN npm ci --omit=dev
COPY src ./src
COPY public ./public
COPY data/healthify_foods.db ./data/healthify_foods.db
COPY data/yoga_guidelines.json ./data/yoga_guidelines.json
COPY data/brand_foods.json ./data/brand_foods.json
ENV NODE_ENV=production
ENV PORT=10000
EXPOSE 10000
CMD ["node", "src/server.js"]
