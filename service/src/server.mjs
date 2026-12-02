import { createKomicoServiceApp } from './app.mjs';
import { loadConfig } from './config.mjs';
import { ServiceDatabase } from './db.mjs';

const config = loadConfig();
const db = new ServiceDatabase(config.dbPath);
const server = createKomicoServiceApp({ config, db });

server.listen(config.port, config.host, () => {
  console.log(`[komico-service] listening on http://${config.host}:${config.port}`);
});

function shutdown() {
  server.close(() => {
    db.close();
    process.exit(0);
  });
}

process.on('SIGINT', shutdown);
process.on('SIGTERM', shutdown);
