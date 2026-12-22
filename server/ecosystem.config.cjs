// pm2 进程守护配置：崩溃自启 + 开机自启，监听本机 8080。
// 用法（服务器上，在 server/ 目录）：
//   pm2 start ecosystem.config.js
//   pm2 save && pm2 startup
module.exports = {
  apps: [
    {
      name: "magic-machines-relay",
      script: "ws-relay-server.js",
      cwd: __dirname,
      instances: 1,
      autorestart: true,
      max_restarts: 10,
      restart_delay: 3000,
      max_memory_restart: "200M",
      env: {
        NODE_ENV: "production",
        PORT: 8080,
        // 浏览器 Origin 白名单（逗号分隔）。主域名 + GitHub Pages 回退入口都要放行，
        // 否则配了白名单后 GitHub Pages 版的联机会被误拒。原生桌面客户端无 Origin 头、自动放行。
        ALLOWED_ORIGINS: "https://magicmachines.kiidschool.cn,https://ukifubye.github.io",
      },
    },
  ],
};
