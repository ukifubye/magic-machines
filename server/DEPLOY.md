# 部署到腾讯云轻量服务器

**magicmachines.kiidschool.cn**（已 ICP 备案）同域双服务：**根路径 `/` 直接打开游戏网页版**，`/ws` 走联机 WebSocket。
架构：nginx 监听 443 做 TLS 终止 → 静态文件直出（游戏网页）+ `/ws` 反代到本机 `ws-relay-server.js`（127.0.0.1:8080），pm2 守护。

```
浏览器打开 https://magicmachines.kiidschool.cn/  → 游戏网页版（index.html + .pck + .wasm）
游戏内「联机模式」→ wss://magicmachines.kiidschool.cn/ws → relay 建房/加入/匹配
```

## 0. 前置
- 腾讯云轻量服务器（Ubuntu / Debian 均可），已绑定 magicmachines.kiidschool.cn，已 ICP 备案。
- **DNS**：`magicmachines.kiidschool.cn` 已解析到服务器公网 IP（A 记录），否则 certbot 签发会报「DNS 未生效」。
- **安全组放行 80（HTTP）+ 443（HTTPS）TCP 入站**。8080 只监听本机、不必对外开。

## 1. 装环境
```bash
sudo apt update
sudo apt install -y nodejs npm nginx
sudo npm i -g pm2
```

## 2. 上传代码（在开发机执行）
```bash
# ① relay 服务端
rsync -av --exclude node_modules server/ root@<服务器公网IP>:/opt/magic-machines/server/
# ② 游戏网页版静态文件（排除 *.import 中间文件）
ssh root@<服务器公网IP> "mkdir -p /opt/magic-machines/web"
rsync -av --exclude '*.import' build/web/ root@<服务器公网IP>:/opt/magic-machines/web/
```

## 3. 装依赖 + pm2 守护（在服务器执行）
```bash
cd /opt/magic-machines/server
npm i --omit=dev
pm2 start ecosystem.config.js
pm2 save && pm2 startup   # 按提示再复制执行它打印的那一行，完成开机自启
pm2 status                # 确认 magic-machines-relay 是 online
```

## 4. SSL 证书 + nginx（在服务器执行）
```bash
sudo apt install -y certbot python3-certbot-nginx
sudo certbot --nginx -d magicmachines.kiidschool.cn   # 自动签发 + 写入 nginx
# 用本仓库的 nginx-relay.conf 覆盖（静态 / 与 /ws 分流都已写好）
sudo cp nginx-relay.conf /etc/nginx/conf.d/magic-machines-relay.conf
sudo nginx -t && sudo systemctl reload nginx
```

> 若 443 已被其它站点占用，别新建 server 块，把 `nginx-relay.conf` 里的 `location /` 和
> `location /ws` 两段合并进现有站点的 server 块（`root` 指向 `/opt/magic-machines/web`）。

## 5. 验证
```bash
# ① 游戏网页版：应返回 200 + index.html
curl -s -o /dev/null -w "%{http_code}\n" https://magicmachines.kiidschool.cn/
# ② WebSocket 握手：应返回 101 Switching Protocols
curl -i -N \
  -H "Connection: Upgrade" -H "Upgrade: websocket" \
  -H "Sec-WebSocket-Key: x" -H "Sec-WebSocket-Version: 13" \
  https://magicmachines.kiidschool.cn/ws
```
再用浏览器打开 `https://magicmachines.kiidschool.cn/` 双端实测：建房 / 大厅列表 / 快速匹配 / 对战 / 断线重连。

## 客户端地址（已内置，无需改代码）
`main.gd` 的 `_net_server_url()`：
- debug 构建（编辑器运行 / 本地测试）→ `ws://localhost:8080`
- release 导出（正式版）→ `wss://magicmachines.kiidschool.cn/ws`

## 运维速查
```bash
pm2 logs magic-machines-relay        # 看日志
pm2 restart magic-machines-relay     # 重启
pm2 reload magic-machines-relay      # 平滑重载
# 更新游戏网页版：rsync build/web/ 到 /opt/magic-machines/web/（覆盖）
# 更新 relay：rsync server/ → pm2 restart
```
