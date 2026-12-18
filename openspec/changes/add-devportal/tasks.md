# Tasks

## 1. PHP vhost 基线采集（前置，改动任何文件前执行）

- [ ] 1.1 采集三个既有 PHP vhost 的响应基线（若 nginx 未运行，先 `docker compose up -d nginx` 以未改动形态启动后采集）；验证：`for h in www.web.localhost www.child.localhost www.resource.localhost; do curl -s -o /dev/null -w "$h %{http_code}\n" -H "Host: $h" http://127.0.0.1/; done > /tmp/php-vhost-before.txt` 后 `wc -l /tmp/php-vhost-before.txt` 输出 3 行

## 2. 镜像与配置接线（G1，组内任务互写不同文件、可并行）

- [ ] 2.1 Dockerfile 追加模板/输出目录 mkdir（触达面#1）：既有 `mkdir /nginx && mkdir /nginx/log` RUN 链追加 `mkdir -p /etc/nginx/templates /etc/nginx/conf-runtime`；验证：`grep -n 'mkdir -p /etc/nginx/templates /etc/nginx/conf-runtime' containers/services/nginx/Dockerfile` 命中且该行同含 `mkdir /nginx`
- [ ] 2.2 nginx.conf http 块加精确 include（触达面#2，1.72 修正 A3 fail-closed）：`include /etc/nginx/conf.d/*.conf;` 之后加 `    include /etc/nginx/conf-runtime/devportal.conf;`，不设 `default_server`；验证：`grep -Fx '    include /etc/nginx/conf-runtime/devportal.conf;' containers/services/nginx/nginx.conf` 退出 0，且 `grep -n 'include /etc/nginx/conf-runtime/devportal\.conf;' containers/services/nginx/nginx.conf` 行号落在 `http {`（14 行）与收尾 `}`（48 行）之间
- [ ] 2.3 新建 `containers/services/nginx/devportal.conf.template`（触达面#3，内容照变更目录 code-design.md ③ 3.1 含 1.72 修正：白名单 `~^(808\d|809\d|4224|9119)\.xuqinqin\.men$`、404 先于 auth、`proxy_set_header Authorization "";`）；验证：`grep -F 'proxy_pass http://${DOCKER_HOST_IP}:$devportal_port;' containers/services/nginx/devportal.conf.template` 与 `grep -F 'proxy_set_header Authorization "";'` 与 `grep -F '~^(808\d|809\d|4224|9119)'` 三者均命中
- [ ] 2.4 compose/services.yml nginx 服务增量（触达面#5）：`restart: unless-stopped`、environment 三键（`DOCKER_HOST_IP`/`NGINX_ENVSUBST_OUTPUT_DIR=/etc/nginx/conf-runtime`/`NGINX_ENVSUBST_FILTER=^DOCKER_HOST_IP$`）、template `:ro` 短语法挂载、htpasswd 长语法（`read_only: true` + `bind.create_host_path: false`）；验证：`docker compose config --no-path-resolution nginx > /tmp/nginx-compose-config.yml` 退出 0 后，`NGINX_ENVSUBST_OUTPUT_DIR: /etc/nginx/conf-runtime`、`create_host_path: false`、`restart: unless-stopped`、`devportal.conf.template`、`devportal.htpasswd` 五项 `grep -F` 全命中
- [ ] 2.5 .gitignore 加凭证忽略行（触达面#6）；验证：`grep -F '/containers/services/nginx/devportal.htpasswd' .gitignore` 命中
- [ ] 2.6 containers/services/nginx/README.md 新增 devportal 段（触达面#7）：机制、挂载两行、凭证生成（含交互式输入写法）与轮换、白名单改法（改模板 → `docker compose restart nginx`）、CF 面板步骤、本地 curl 验证、fail-closed 与 `nginx -s reload` 不重渲染的边界、自带 Authorization 认证上游不适用、X-Real-IP 恒为网关（真实客户端 IP 取 `CF-Connecting-IP`）；验证：`grep -c 'devportal' containers/services/nginx/README.md` ≥ 10 且 `grep -F 'CF-Connecting-IP'` 与 `grep -F 'restart nginx'` 命中
- [ ] 2.7 仓根 README.md 快速开始加凭证前置一行（触达面#9，1.72 修正 A5）；验证：`grep -n 'devportal.htpasswd' README.md` 命中且行号小于 `grep -n 'docker compose up -d mysql nginx' README.md` 的行号

## 3. Basic Auth 凭证准备（G2）

- [ ] 3.1 宿主生成 devportal.htpasswd（触达面#4）：`umask 077; printf 'devuser:%s\n' "$(openssl passwd -apr1 '<密码>')" > containers/services/nginx/devportal.htpasswd`（密码由用户自定；镜像内 openssl 兜底命令见 code-design.md ③ 3.3）；验证：`grep -qE '^devuser:\$apr1\$' containers/services/nginx/devportal.htpasswd` 退出 0、`wc -l` 输出 1、`git check-ignore containers/services/nginx/devportal.htpasswd` 退出 0、`git status --short | grep devportal.htpasswd` 无输出

## 4. 重建与启动断言（G3a，前置：组 2、组 3 完成）

- [ ] 4.1 `docker compose up -d --build nginx` 重建（本地镜像为旧构建，必须带 `--build`；国内网络失败走仓 CLAUDE.md「Build with Proxy」）；验证：`docker exec nginx nginx -t` 退出 0、`docker inspect nginx --format '{{.HostConfig.RestartPolicy.Name}}'` 输出 `unless-stopped`、`docker exec nginx grep -F "proxy_pass http://$(sed -n 's/^DOCKER_HOST_IP=//p' .env):" /etc/nginx/conf-runtime/devportal.conf` 命中、且 `server_name *.xuqinqin.men;`、`proxy_http_version 1.1;`、`proxy_set_header Upgrade $http_upgrade;`、`proxy_set_header X-Forwarded-Proto $devportal_proto;` 四项 `grep -F` 全命中（渲染产物 = IP 字面量注入且 nginx 运行时变量未被替换）

## 5. 本地代理矩阵预验（G3b，单任务成组：fixture→矩阵→回归→清理为串行链）

- [ ] 5.1 白名单内假上游全矩阵验证（前置 `docker compose up -d node`；夹具 `docker run -d --rm --name devportal-fixture --network container:node --entrypoint sh docker-nginx:1.28.0 -c '...listen 8091...'`，命令全文见 code-design.md ⑤ G3——1.72 修正 A4：宿主端口段已被容器占满，勿用 `-p`）；验证：矩阵断言全过——无凭证与错凭证各 401、正确凭证 200 且 body 含 `fixture uri=/ host=8091.xuqinqin.men`、带 `X-Forwarded-Proto: https` 时上游收到 `proto=https`、`Host: 8091.xuqinqin.men` 请求 `'http://127.0.0.1/a/b?x=1'` body 含 `fixture uri=/a/b?x=1`、`9999/garbage/3306.xuqinqin.men` 三 Host 均 404 且无 401、PHP vhost after 与 `/tmp/php-vhost-before.txt` `diff` 退出 0 无输出、`docker rm -f devportal-fixture` 后 `docker ps --filter name=devportal-fixture -q` 为空

## 6. 宿主 CF 人工操作（G4，用户手动执行，agent 不代劳）

- [ ] 6.1 CF Zero Trust 面板：Networks → Tunnels → 隧道 `76778e82` → Public Hostname 新增 Subdomain `*` + Domain `xuqinqin.men` → Service `http://localhost:80`；确认既有三条精确规则未动、`*.xuqinqin.men` CNAME（→ `<tunnel-id>.cfargotunnel.com`，橙色云）存在（未自动建则手动补）；验证：在外部网络执行 `dig +short 8091.xuqinqin.men | head -1` 非空、`curl -sI https://8091.xuqinqin.men/ | head -1` 为 `401`、`curl -sI https://9999.xuqinqin.men/ | head -1` 为 `404`、`curl -sI https://company-dsh.xuqinqin.men/ | head -1` 与改动前一致、`echo | openssl s_client -servername 8091.xuqinqin.men -connect 8091.xuqinqin.men:443 2>/dev/null | openssl x509 -noout -text | grep -A1 'Subject Alternative Name'` 含 `DNS:*.xuqinqin.men`

## 7. 远程验收回归（G5，组内三任务独立可并行；手机 4G / 外部网络）

- [ ] 7.1 console dev 远程真机验收（`https://8091.xuqinqin.men/`）：Basic Auth（realm `devportal`）→ 登录 → 一条数据流；验证：DevTools Application 面板存在 origin `8091.xuqinqin.men` 的 HttpOnly 会话 Cookie、Network 面板 `/api/...` 同源请求非 401/404、改一处源码后 Network 的 WS 存在 `wss://8091.xuqinqin.men/...` 连接（状态 101）且页面无刷新出现 HMR 更新（若首轮 403 → 记录并按 Q1 结论在应用仓另立变更配 `allowedHosts`）
- [ ] 7.2 console-app 单域托管远程验收（`https://8081.xuqinqin.men/`）：Basic Auth → 登录 → 一条业务数据流；验证：同源 `/api` 请求成功且会话 Cookie 域为 `8081.xuqinqin.men`（坑 #31 同源回环天然满足）
- [ ] 7.3 反例与回归收口：验证：手机/外部网络 `https://9999.xuqinqin.men/`、`https://garbage.xuqinqin.men/`、`https://3306.xuqinqin.men/` 均为 404 且不弹认证；`company-dsh`（PIN 流程 + dsh GUI 流式）、`company-dbx`、`company-arch-ssh` 与 G4 记录基线一致；凭证轮换冒烟（重跑 3.1 → `docker compose restart nginx` → 旧密码 401 新密码 200）；常驻复验（`docker restart nginx` → 2s 后 `curl -sI https://8091.xuqinqin.men/ | head -1` 恢复 401/200）
