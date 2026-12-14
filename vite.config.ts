import react from '@vitejs/plugin-react'
import tailwindcss from '@tailwindcss/vite'
import { defineConfig } from 'vite'
import { viteSingleFile } from 'vite-plugin-singlefile'

// `npm run build`        -> normal static site in dist/ (deploy to GitHub Pages / Netlify / Cloudflare Pages)
// `npm run build:single` -> one self-contained dist/index.html (handy for sharing a demo-mode preview)
export default defineConfig(({ mode }) => ({
  base: './',
  plugins: [react(), tailwindcss(), ...(mode === 'single' ? [viteSingleFile()] : [])],
}))
