# Nginx

Nginx 反向代理容器，支持静态站点、PHP 站点代理、HTTPS 自签证书，可自由扩展站点配置。

## 镜像

- **基础镜像**: `nginx:1.28.0`（通过 `NGINX_VERSION` 环境变量控制）
- **构建产物**: `docker-nginx:1.28.0`

## 端口

| 端口 | 用途  |
| ---- | ----- |
| 80   | HTTP  |
| 443  | HTTPS |

## 挂载

| 宿主机路径             | 容器路径                    | 说明                              |
| ---------------------- | --------------------------- | --------------------------------- |
| `nginx/nginx.conf`     | `/etc/nginx/nginx.conf`     | 主配置（worker、日志、gzip）      |
| `nginx/site-enabled/`  | `/etc/nginx/conf.d/`        | 站点配置（一个 `.conf` 一个站点） |
| `nginx/ssl/`           | `/etc/nginx/ssl/`           | SSL 证书目录                      |
| `nginx/log/`           | `/nginx/log/`               | 访问日志和错误日志                |
| `nginx/devportal.conf.template` | `/etc/nginx/templates/devportal.conf.template` | devportal envsubst 模板（只读，启动期渲染） |
| `nginx/devportal.htpasswd` | `/etc/nginx/devportal.htpasswd` | devportal Basic Auth 凭证（长语法 `create_host_path: false`，缺失即 `up` 失败） |
| `${HOST_PROJECT_PATH}` | `${HOST_PROJECT_PATH}`      | 项目代码（静态文件、PHP 代码，路径一致） |

## 主配置 (`nginx.conf`)

- worker_processes: 4
- gzip 已启用
- worker_connections: 1024
- 临时文件目录: `/tmp/nginx_*_temp`
- 日志格式: main（含 `$http_x_forwarded_for`）

## 站点配置

站点配置文件位于 `nginx/site-enabled/`，通过 `include /etc/nginx/conf.d/*.conf` 自动加载。

### 静态站点示例 (`child.conf`)

```nginx
server {
    charset utf-8;
    client_max_body_size 128M;
    listen 80;
    server_name www.example.localhost;

    root /home/xuqinqin/develop/path/to/static/site;
    index index.html index.htm;

    location / {
        try_files $uri $uri/ /index.html;
    }
}
```

### PHP 站点示例

```nginx
server {
    charset utf-8;
    client_max_body_size 128M;
    listen 80;
    server_name www.example.localhost;

    root /home/xuqinqin/develop/path/to/php/public;
    index index.php index.html;

    location / {
        try_files $uri $uri/ /index.php?$args;
    }

    location ~ \.php {
        include fastcgi_params;
        fastcgi_param SCRIPT_FILENAME $document_root$fastcgi_script_name;
        fastcgi_pass fpm:9000;
        try_files $uri = 404;
    }
}
```

### 资源代理 (`resource.conf`)

用于代理静态资源（如图片、文件），配置自定义端口和目录。

## HTTPS 配置

```bash
# 1. 编辑 ssl/ssl.conf，修改 DNS.1 为你的域名
# 2. 执行 ssl/generate-cert.sh 生成自签证书
#    注意：Common Name 必须填站点域名，可用 *.xxx.localhost
# 3. 在站点配置中增加：
#    listen 443 ssl;
#    ssl_certificate ssl/local.crt;
#    ssl_certificate_key ssl/local.key;
# 4. 重启 nginx
docker compose restart nginx
```

## 使用方式

```bash
# 启动
docker compose up -d nginx

# 重启（修改配置后）
docker compose restart nginx

# 重载配置（不中断服务）
docker exec nginx nginx -s reload

# 测试配置语法
docker exec nginx nginx -t

# 查看日志
docker exec nginx tail -f /nginx/log/access.log
docker exec nginx tail -f /nginx/log/error.log

# 宿主机查看日志
tail -f /home/xuqinqin/develop/docker/nginx/log/access.log
```

## FPM 联动

设置 `.env` 中 `LINK_FPM=true`，构建时自动生成 `upstream php-upstream { server fpm:9000; }` 到 `/etc/nginx/conf.d/upstream.conf`，PHP 站点可直接 `fastcgi_pass php-upstream`。

## devportal（通配子域端口映射）

`https://<端口>.xuqinqin.men/` 形式的公网入口：一级子域标签即宿主发布端口（白名单内），链路 CF 边缘 → cloudflared 隧道 → 本 nginx → 宿主 `DOCKER_HOST_IP:端口`，原样反代（零路径前缀改写），支持 WebSocket / SSE / HMR。

### 机制

- 配置源是 `devportal.conf.template`（envsubst 模板）：**容器启动期** entrypoint 跑 envsubst 渲染为 `/etc/nginx/conf-runtime/devportal.conf`，`nginx.conf` 精确 include 该产物。
- 模板里的 `${DOCKER_HOST_IP}` 在渲染时注入为 `proxy_pass` 的 IP 字面量（`.env` 既有键，每机不同，不写死）；`NGINX_ENVSUBST_FILTER=^DOCKER_HOST_IP$` 把替换集合限定为该变量，防止容器其他环境变量与 nginx 运行时变量（如 `$host`）同名被静默误替换。
- `map $host` 从子域提取端口，白名单正则 `~^(808\d|809\d|4224|9119)\.xuqinqin\.men$ $1`；键为归一化后的 `$host`（去端口、小写）且整串锚定，防 `8091.attacker.com` 之类 Host 伪造。
- 白名单外（未命中端口）在 server 级 rewrite 阶段直接 `return 404`，**先于认证**——无效子域不弹 Basic Auth 认证框。
- Basic Auth（realm `devportal`，凭证文件 `/etc/nginx/devportal.htpasswd`）作外门；转发前 `proxy_set_header Authorization "";` 置空，devportal 凭证不透传上游。
- WebSocket / 流式透传：`proxy_http_version 1.1` + `Upgrade`/`Connection` map + `proxy_buffering off` + 3600s 读写超时。

### 凭证生成与轮换

宿主机执行（仓根；`umask 077` 保证文件仅属主可读）：

```bash
umask 077
printf 'remote:%s\n' "$(openssl passwd -apr1 '你的强密码')" \
  > containers/services/nginx/devportal.htpasswd
```

- 用 `printf '%s'` 拼行而非 `echo "..."`：apr1 哈希含 `$apr1$`，放进双引号会被 shell 展开成残行（之后全部请求 401）。
- **交互式写法**（密码不进 shell history）：不带参数执行 `openssl passwd -apr1`，按提示回车输入密码，得到哈希后手工拼一行 `remote:<哈希>` 写入 `devportal.htpasswd`（`$apr1$` 需原样保留，勿经双引号 echo）。
- 宿主没有 openssl 时可借镜像兜底：`docker run --rm --entrypoint openssl docker-nginx:1.28.0 passwd -apr1 '<密码>'`。
- **轮换**：重跑生成命令（新密码）覆盖文件 → `docker compose restart nginx`。无需重建镜像、无需改 compose。

### 白名单调整

默认白名单（`808x` / `809x` / `4224` / `9119`）内联在 `devportal.conf.template` 的 `map $host` 正则里。调整方法：编辑模板正则（放行或收紧端口段）→ `docker compose restart nginx`。注意：放行自带 Basic 认证的服务端口（如 RabbitMQ 管理 UI 15672）不可达——代理层已置空 `Authorization`，上游收不到凭证（双层 Basic 实测互斥 401）；放行含危险端点（如 Java management `/shutdown`）的端口等于扩大公网攻击面，自行评估。

### CF 面板步骤（人工，一次性）

1. Cloudflare Zero Trust → Networks → Tunnels → 隧道 `76778e82` → Public Hostname → Add：Subdomain `*` + Domain `xuqinqin.men` → Service `http://localhost:80`；Path 留空；不创建 Access application。
2. 确认 DNS：`*.xuqinqin.men` CNAME → `<tunnel-id>.cfargotunnel.com`（橙色云，CF 通常自动创建）。
3. 既有三条精确 public hostname 原样保留即可——精确规则优先于通配，行为不变。

### 本地验证（宿主机视角）

```bash
# 白名单端口：未带凭证 → 401；正确凭证且上游存活 → 200
curl -s -o /dev/null -w '%{http_code}\n' -H 'Host: 8091.xuqinqin.men' http://127.0.0.1/
curl -s -o /dev/null -w '%{http_code}\n' -u "remote:<密码>" -H 'Host: 8091.xuqinqin.men' http://127.0.0.1/
# 白名单外端口 → 404（先于认证，不弹认证框）
curl -s -o /dev/null -w '%{http_code}\n' -H 'Host: 9999.xuqinqin.men' http://127.0.0.1/
```

> 从 dsh 容器内验证须改走 `http://$DOCKER_HOST_IP/` 并加 `curl --noproxy '*'`（执行期规则 R1，见变更 tasks.md 附录——容器内 `127.0.0.1` 指向自身 netns，且 `http_proxy` 环境变量会把请求劫持到代理、拿到假 502）。

### 生效方式：restart 而非 reload

- **fail-closed**：`nginx.conf` 用精确 `include /etc/nginx/conf-runtime/devportal.conf;`（非通配）——模板未渲染出产物时 `nginx -t` 直接失败、容器拒绝启动，不会静默落到缺省 vhost 无认证放行。
- `docker exec nginx nginx -s reload` **不重渲染模板**：envsubst 只在容器启动 entrypoint 跑一次，reload 仅重读已生成的 conf。改模板后 reload，渲染产物不变，新白名单不生效。
- 因此**改模板 / 换凭证一律 `docker compose restart nginx`**（restart 重新走 entrypoint → envsubst）；`.env` 的 `DOCKER_HOST_IP` 变更后用 `docker compose up -d nginx` 让容器重读环境变量。
- 首次部署或拉取新镜像后须 `docker compose up -d --build nginx`（模板目录与渲染输出目录由镜像 mkdir 提供）。

### 边界说明

- **自带 Authorization 认证的上游不适用 devportal**：代理层把 `Authorization` 头置空后转发（防 devportal 凭证透传上游），上游自己的 Basic / Bearer 认证收不到凭证——双层 Basic 实测互斥 401。此类服务远程访问走 SSH 隧道。
- **X-Real-IP 恒为网关**：nginx 在 bridge 网络，看到的 `$remote_addr` 是 cloudflared 经宿主转发的桥接网关地址，上游收到的 `X-Real-IP` / `X-Forwarded-For` 末跳恒为网关而非真实用户。**真实客户端 IP 取 `CF-Connecting-IP` 头**（CF 边缘注入）。
- 凭证文件 `devportal.htpasswd` 已被 `.gitignore` 忽略、不入库；fresh clone 首次 `up -d nginx` 前必须先生成（见「挂载」表 fail-fast 行，否则启动失败）。
