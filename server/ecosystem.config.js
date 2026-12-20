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
      },
    },
  ],
};
