// A tiny web server. No libraries needed - Node.js has "http" built in.
const http = require("http");
const os = require("os");

// The port the server listens on. In Docker and Kubernetes we pass PORT in as
// an environment variable so we can change it without changing the code.
const PORT = process.env.PORT || 3000;
const GREETING = process.env.GREETING || "Hello World";

const server = http.createServer((req, res) => {
  // /healthz is the "are you alive?" page that Kubernetes checks.
  if (req.url === "/healthz") {
    res.writeHead(200, { "Content-Type": "text/plain" });
    return res.end("ok");
  }

  res.writeHead(200, { "Content-Type": "text/html; charset=utf-8" });
  res.end(`<!doctype html>
<html>
  <head><title>${GREETING}</title></head>
  <body style="font-family: system-ui, sans-serif; background:#0C121A; color:#E9EEF3; padding:3rem">
    <h1>${GREETING} </h1>
    <p>Served by container/pod: <b>${os.hostname()}</b></p>
    <p>Time: ${new Date().toISOString()}</p>
  </body>
</html>`);
});

server.listen(PORT, () => console.log(`listening on port ${PORT}`));
