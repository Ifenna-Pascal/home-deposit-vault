import { config } from './config';
import { client } from './chain';
import { connectDb } from './db';
import { Indexer } from './indexer';
import { createApi, type IndexerState } from './api';

const log = (...a: unknown[]) => console.log(new Date().toISOString(), ...a);
const sleep = (ms: number) => new Promise((r) => setTimeout(r, ms));

async function main() {
  const db = await connectDb();
  const indexer = new Indexer(db);
  await indexer.init();

  const state: IndexerState = { head: 0n, cursor: await indexer.getCursor(), lastError: null, lastTickAt: null };

  const app = createApi(db, state);
  const server = app.listen(config.port, () => log(`API listening on :${config.port} (network ${config.network})`));

  let running = true;
  const stop = async () => {
    running = false;
    server.close();
    await db.client.close();
    process.exit(0);
  };
  process.on('SIGINT', stop);
  process.on('SIGTERM', stop);

  let batch = config.batchSize;

  while (running) {
    try {
      const head = await client.getBlockNumber();
      const safe = head - config.confirmations;
      let cursor = await indexer.getCursor();
      state.head = head;

      while (running && cursor < safe) {
        const from = cursor + 1n;
        const to = from + batch - 1n > safe ? safe : from + batch - 1n;
        try {
          await indexer.processRange(from, to);
          await indexer.setCursor(to);
          cursor = to;
          state.cursor = cursor;
          if (batch < config.batchSize) batch = batch * 2n > config.batchSize ? config.batchSize : batch * 2n;
          log(`indexed blocks ${from}-${to} (head ${head})`);
        } catch (err) {
          if (batch > 1n) {
            batch = batch / 2n;
            log(`range ${from}-${to} failed, retrying with batch ${batch}:`, (err as Error).message);
          } else {
            throw err;
          }
        }
      }
      state.cursor = cursor;
      state.lastError = null;
      state.lastTickAt = Date.now();
    } catch (err) {
      state.lastError = (err as Error).message;
      log('indexer error (will retry):', state.lastError);
    }
    await sleep(config.pollIntervalMs);
  }
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
