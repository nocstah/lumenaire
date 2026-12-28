import react from '@vitejs/plugin-react'
import { fileURLToPath } from 'node:url'
import { defineConfig } from 'vite'
import { qmlLibraries, shared } from '../app/web/qml.ts'

const at = (p: string) => fileURLToPath(new URL(p, import.meta.url))

/* The website (lumenaire.boraan.ai). It draws the case with the app's own code (../app/web/src/stage),
   so what is taken from there has to find its libraries here. */
export default defineConfig(({ isSsrBuild }) => ({
  plugins: [qmlLibraries(), react()],
  resolve: { alias: { '@js': shared.replace(/\/$/, ''), '@stage': at('../app/web/src/stage'), '@app': at('../app/web/src') }, dedupe: ['three', 'react', 'react-dom'] },
  build: { target: 'es2022', assetsInlineLimit: 0, chunkSizeWarningLimit: 800, copyPublicDir: !isSsrBuild },
  server: { host: '127.0.0.1', port: 5194, strictPort: true, open: false, fs: { allow: [at('..')] } },
  preview: { host: '127.0.0.1', port: 5194, strictPort: true, open: false },
}))
