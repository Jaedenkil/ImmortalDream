import { defineConfig } from 'vite'
import vue from '@vitejs/plugin-vue'
import { fileURLToPath, URL } from 'node:url'

// 引擎在 ../core，这里只做只读引用；Godot 通过 tools/.gdignore 忽略整棵树。
export default defineConfig({
  plugins: [vue()],
  resolve: {
    alias: { '@core': fileURLToPath(new URL('../core', import.meta.url)) }
  },
  server: {
    port: 7790,
    host: '127.0.0.1',
    fs: { allow: ['..'] }
  }
})
