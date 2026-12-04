import { defineConfig } from 'vite';
import { fileURLToPath } from 'node:url';

// Plays from the kit's source, so the example needs no build of the kit first. A plugin of your
// own installs `@ouo11y/kit` from npm instead and needs none of this.
export default defineConfig({
  root: fileURLToPath(new URL('.', import.meta.url)),
  resolve: {
    alias: { '@ouo11y/kit': fileURLToPath(new URL('../../libs/ouo-kit/src/index.ts', import.meta.url)) },
  },
  esbuild: { jsx: 'transform' },
  server: { port: 5180, host: 'localhost' },
});
