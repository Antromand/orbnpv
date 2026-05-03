import { createHttpServer } from "./lib/rules-admin.mjs";

const port = Number(process.env.PORT || 8877);
const host = process.env.HOST || "127.0.0.1";

const server = createHttpServer();

server.listen(port, host, () => {
  console.log(`Rules admin is running at http://${host}:${port}`);
});
