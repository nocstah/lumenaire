import react from '@vitejs/plugin-react'
import { readFileSync } from 'node:fs'
import { fileURLToPath } from 'node:url'
import { defineConfig, type Plugin } from 'vite'

const shared = fileURLToPath(new URL('../../js/', import.meta.url))

/** js/*.js are QML libraries. As modules they need their two dots of QML turned round, and every top-level name exported. */
function qmlLibraries(): Plugin {
  return {
    name: 'qml-libraries',
    enforce: 'pre',
    transform(code, id) {
      if (!id.startsWith(shared)) return null
      const names = [...code.matchAll(/^(?:function|const|let|var)\s+([A-Za-z_$][\w$]*)/gm)].map((m) => m[1])
      return {
        code: code.replace(/^\.pragma .*$/gm, '').replace(/^\.import "(.+?)" as (\w+)$/gm, 'import * as $2 from "./$1"')
          + `\nexport { ${names.join(', ')} }\n`,
        map: null,
      }
    },
  }
}

/** The font comes in through CSS, where Vite's own list of licences doesn't look. */
function fontLicence(): Plugin {
  return { name: 'font-licence', apply: 'build', generateBundle() { this.emitFile({ type: 'asset', fileName: 'licenses-font.txt', source: readFileSync(new URL('./node_modules/@fontsource-variable/hanken-grotesk/LICENSE', import.meta.url), 'utf8') }) } }
}

const server = `http://127.0.0.1:${process.env.LUMENAIRE_APP_PORT ?? 5192}`

export default defineConfig({
  plugins: [qmlLibraries(), react(), fontLicence()],
  resolve: { alias: { '@js': shared.replace(/\/$/, '') } },
  build: { outDir: '../dist', emptyOutDir: true, target: 'chrome130', assetsInlineLimit: 0, chunkSizeWarningLimit: 1000, license: { fileName: 'licenses.md' } },
  server: {
    host: '127.0.0.1',
    port: 5191,
    strictPort: true,
    open: false,
    fs: { allow: [fileURLToPath(new URL('.', import.meta.url)), shared] },
    // The server only answers its own page: behind the proxy, that is what this one is.
    proxy: { '/api': { target: server, changeOrigin: true, headers: { origin: server } } },
  },
  test: { sequence: { concurrent: true }, environment: 'node', include: ['src/**/*.test.ts'] },
} as import('vite').UserConfig)
