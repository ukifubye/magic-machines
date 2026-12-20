# 部署到腾讯云轻量服务器

把 `ws-relay-server.js` 部署到 **magicmachines.kiidschool.cn**（已 ICP 备案），客户端经 `wss://magicmachines.kiidschool.cn` 连接。
架构：nginx 监听 443 做 TLS 终止 → 反代到本机 `ws-relay-server.js`（127.0.0.1:8080），pm2 守护进程。

## 0. 前置
- 腾讯云轻量服务器（Ubuntu / Debian 均可），已绑定 magicmachines.kiidschool.cn，已 ICP 备案。
- **安全组放行 80（HTTP）+ 443（HTTPS）TCP 入站**。8080 只监听本机、不必对外开。

## 1. 装环境
```bash
sudo apt update
sudo apt install -y nodejs npm nginx
sudo npm i -g pm2
```

## 2. 上传代码（在开发机执行）
```bash
# rsync（排除本地 node_modules）
rsync -av --exclude node_modules server/ root@<服务器公网IP>:/opt/magic-machines/server/
```

## 3. 装依赖 + pm2 守护（在服务器执行）
```bash
cd /opt/magic-machines/server
npm i --omit=dev
pm2 start ecosystem.config.js
pm2 save && pm2 startup   # 按提示再复制执行它打印的那一行，完成开机自启
pm2 status                # 确认 magic-machines-relay 是 online
```

## 4. SSL 证书 + nginx 反代（在服务器执行）
```bash
sudo apt install -y certbot python3-certbot-nginx
sudo certbot --nginx -d magicmachines.kiidschool.cn   # 自动签发 + 写入 nginx
# 把本仓库的 nginx-relay.conf 覆盖/合并进 nginx（补 WebSocket 升级头）
sudo cp nginx-relay.conf /etc/nginx/conf.d/magic-machines-relay.conf
sudo nginx -t && sudo systemctl reload nginx
```

> 若 magicmachines.kiidschool.cn 上已有站点（443 已被占用），别新建 server 块，把 `nginx-relay.conf` 里的
> `location / { … }` 合并进现有站点的 server 块。

## 5. 验证
```bash
# 探测 wss 握手（应返回 101 Switching Protocols）
curl -i -N \
  -H "Connection: Upgrade" -H "Upgrade: websocket" \
  -H "Sec-WebSocket-Key: x" -H "Sec-WebSocket-Version: 13" \
  https://magicmachines.kiidschool.cn/
```
再用游戏 **release 导出** 双端实测：建房 / 大厅列表 / 快速匹配 / 对战 / 断线重连。

## 客户端地址（已内置，无需改代码）
`main.gd` 的 `_net_server_url()`：
- debug 构建（编辑器运行 / 本地测试）→ `ws://localhost:8080`
- release 导出（正式版）→ `wss://magicmachines.kiidschool.cn`

## 运维速查
```bash
pm2 logs magic-machines-relay        # 看日志
pm2 restart magic-machines-relay     # 重启
pm2 reload magic-machines-relay      # 平滑重载
# 更新代码后：rsync 上传 → pm2 restart
```
