import { buildApp } from './app.js';
import { ensureAdmin } from './auth/bootstrap.js';
import { loadConfig, RELEASE_VERSION } from './config.js';
import { converterFlags } from './tools/detect.js';

const SHUTDOWN_TIMEOUT_MS = 15_000;

async function main(): Promise<void> {
  const config = loadConfig();
  const { app, services } = await buildApp({ config });

  let closing = false;
  const shutdown = (signal: string): void => {
    if (closing) {
      return;
    }
    closing = true;
    app.log.info({ signal }, 'Shutting down');
    // Hard stop if a hung upload or tool keeps close() from finishing.
    setTimeout(() => process.exit(1), SHUTDOWN_TIMEOUT_MS).unref();
    app.close().then(
      () => process.exit(0),
      (error: unknown) => {
        app.log.error({ err: error }, 'Error during shutdown');
        process.exit(1);
      },
    );
  };
  process.on('SIGINT', () => shutdown('SIGINT'));
  process.on('SIGTERM', () => shutdown('SIGTERM'));

  // Before listening: a fresh server must never accept a stranger as its first admin.
  const created = await ensureAdmin(services.users, services.admin, {
    username: config.adminUsername,
    password: config.adminPassword,
  });
  if (created?.generatedPassword) {
    app.log.warn(
      { username: created.username },
      `First start: created the admin account "${created.username}" with the password ${created.generatedPassword} ` +
        '- sign in with it in the app or the browser and change the password under Profile.',
    );
  } else if (created) {
    app.log.info({ username: created.username }, 'First start: created the admin account with the password from ADMIN_PASSWORD');
  }

  await app.listen({ port: config.port, host: config.host });
  app.log.info(
    {
      dataDir: config.dataDir,
      release: RELEASE_VERSION,
      registrationOpen: services.settings.registrationOpen(),
      converters: converterFlags(services.tools),
      staticDir: config.staticDir,
    },
    'readr server ready',
  );
}

main().catch((error: unknown) => {
  console.error(error);
  process.exit(1);
});
