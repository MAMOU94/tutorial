        // my-finance-desktop-app/react-app/vite.config.js
        import { defineConfig } from 'vite'
        import react from '@vitejs/plugin-react'

        export default defineConfig({
          plugins: [react()],
          base: './', 
          build: {
            outDir: 'dist', 
            // Electron 28 runs Chromium 120. Shipping the default ES2020 build
            // target makes esbuild lower logical assignment in xterm.js 6's
            // pre-minified ESM, which corrupts its DECRQM handler and throws
            // "ReferenceError: r is not defined" on terminal mode queries.
            target: 'chrome120',
          }
        })
        
