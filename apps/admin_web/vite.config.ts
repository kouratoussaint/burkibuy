/// <reference types="vitest/config" />
import react from '@vitejs/plugin-react'
import { defineConfig } from 'vite'

/**
 * Chemin public de la console (ex. `/admin/` si elle est servie dans un sous-dossier du site).
 * Fourni au build par la variable GitHub `ADMIN_WEB_BASE_PATH` ; `/` par défaut.
 */
function basePath(raw: string | undefined): string {
  const trimmed = (raw ?? '').trim().replace(/^\/+|\/+$/g, '')
  return trimmed ? `/${trimmed}/` : '/'
}

export default defineConfig({
  base: basePath(process.env.VITE_BASE_PATH),
  plugins: [react()],
  build: { sourcemap: false },
  test: {
    environment: 'jsdom',
    globals: true,
    setupFiles: ['./src/test/setup.ts'],
  },
})
