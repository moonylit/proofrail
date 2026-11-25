import tailwindcss from '@tailwindcss/vite'
import react from '@vitejs/plugin-react'
import { defineConfig } from 'vite'

export default defineConfig({
  plugins: [react(), tailwindcss()],
  server: {
    proxy: {
      '/cases': { target: 'http://127.0.0.1:4000', changeOrigin: true },
      '/api': { target: 'http://127.0.0.1:4000', changeOrigin: true },
      '/.well-known': { target: 'http://127.0.0.1:4000', changeOrigin: true },
      '/health': { target: 'http://127.0.0.1:4000', changeOrigin: true },
      '/download': { target: 'http://127.0.0.1:4000', changeOrigin: true },
      '/static': { target: 'http://127.0.0.1:4000', changeOrigin: true },
      '/uploads': { target: 'http://127.0.0.1:4000', changeOrigin: true },
      '/ws': { target: 'http://127.0.0.1:4000', ws: true, changeOrigin: true },
    },
  },
})
