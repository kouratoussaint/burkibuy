/// <reference types="vitest/config" />
import { copyFileSync, mkdirSync } from 'node:fs'
import { join } from 'node:path'
import react from '@vitejs/plugin-react'
import { defineConfig, type Plugin } from 'vite'

/**
 * Pages publiques ouvertes depuis un lien d'e-mail (D96 : « Ne plus recevoir ces e-mails ») : une copie de
 * index.html dans leur dossier, pour qu'elles s'ouvrent même si l'hébergeur ne renvoie pas les adresses inconnues vers
 * la console.
 */
function publicPages(pages: string[]): Plugin {
  let outDir = 'dist'
  return {
    name: 'burkibuy-public-pages',
    apply: 'build',
    configResolved(c) {
      outDir = c.build.outDir
    },
    closeBundle() {
      for (const p of pages) {
        mkdirSync(join(outDir, p), { recursive: true })
        copyFileSync(join(outDir, 'index.html'), join(outDir, p, 'index.html'))
      }
    },
  }
}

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
  plugins: [react(), publicPages(['desabonnement'])],
  build: { sourcemap: false },
  // Développement et tests : les textes juridiques sont lus dans docs/legal, à la racine du dépôt.
  server: { fs: { allow: ['../..'] } },
  test: {
    environment: 'jsdom',
    globals: true,
    setupFiles: ['./src/test/setup.ts'],
  },
})
