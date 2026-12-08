# Гадны npm сан хэрэглээгүй тул build алхамгүй, жижиг image.
FROM node:22-alpine
WORKDIR /app
COPY . .
ENV NODE_ENV=production PORT=8080
USER node
EXPOSE 8080
CMD ["node", "server.js"]
