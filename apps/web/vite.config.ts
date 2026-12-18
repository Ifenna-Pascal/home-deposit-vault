import react from '@vitejs/plugin-react';
import { defineConfig } from 'vite';
import { resolve } from 'node:path';

// deployments/*.json live at the repository root, outside apps/web.
export default defineConfig({
  plugins: [react()],
  server: { port: 5173, fs: { allow: [resolve(__dirname, '../..')] } },
});
