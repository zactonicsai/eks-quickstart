# ---- Base image -------------------------------------------------------------
# "node:22-alpine" is an official, basic Docker image: Linux + Node.js already
# installed. Alpine is a very small Linux, so the image downloads fast.
FROM node:22-alpine

# Where our files will live inside the container.
WORKDIR /usr/src/app

# Copy package.json first. Docker caches this step, so if only server.js
# changes later, the (slow) install step does not have to run again.
COPY package.json ./
RUN npm install --omit=dev

# Now copy the rest of the app.
COPY server.js ./

# Run as a non-root user. The node image already has a user called "node".
# Running as root inside a container is a security bad habit.
USER 1000:1000

# Documentation for humans and tools: this app talks on port 3000.
EXPOSE 3000

# The command that runs when the container starts.
CMD ["node", "server.js"]
