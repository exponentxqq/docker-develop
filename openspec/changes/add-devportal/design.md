# Design

## Context

- 现有公网通道：CF 边缘 → cloudflared（compose 容器、host 网络、隧道 76778e82 remote-managed，既有 3 条精确 public hostname）→ 固定回源 3081（dsh-pocket）；无「任意本机端口」的公网查看能力。
- 现有 nginx 容器：`docker-nginx:1.28.0`（官方 Debian 基础镜像，envsubst 模板机制完整可用——已实测 `/usr/bin/envsubst` + `/docker-entrypoint.d/20-envsubst-on-templates.sh` + `NGINX_ENVSUBST_OUTPUT_DIR/FILTER` 支持）；配置全部外挂（`nginx.conf`、`site-enabled/`）；backend bridge 网络 + `extra_hosts dockerhost`；发布宿主 80/443；本地既有镜像为旧构建（实现须 `--build`）。
- 网络事实：语言/工具容器把 dev 端口 identity 发布到宿主（node 8090-8099、java 8080-8089 等）；bridge 容器经 `DOCKER_HOST_IP`（每机 `.env`）可达宿主发布端口（与 OPC devProxy→dockerhost 同一条已验证链路）；nginx 变量 `proxy_pass` 走运行时 DNS、不读 /etc/hosts（extra_hosts 别名不可用）。
- TLS 事实：CF Universal SSL 免费覆盖一级子域（已实测本 zone 证书 SAN 含 `*.xuqinqin.men`）；mihomo `DOMAIN-SUFFIX,xuqinqin.men` 分流自动覆盖新子域。

## Goals / Non-Goals

**Goals:**

- 每端口一个独立公网 origin（`https://<port>.xuqinqin.men/` ≡ 宿主该端口），零路径前缀改写。
- 独立 origin 语义完整：同源 HttpOnly cookie、WebSocket（HMR）、原样路径与查询串。
- 安全边界收敛：Basic Auth 外门 + 端口白名单 + 未匹配 404（先于认证）+ Authorization 置空 + fail-closed。
- 零新增容器/服务/`.env` 变量；既有 PHP vhost、公网三条精确入口行为不变。

**Non-Goals:**

- 自带 Authorization 认证（Basic/Bearer）上游的远程访问（走 SSH 隧道；将来如需按 CF Access 路径另立变更）。
- 非 HTTP/WS 的远程 TCP（MySQL 等客户端访问继续走 SSH/dbx）。
- Vite `allowedHosts` 等应用仓配置适配（G5 实测 403 时在应用仓另立变更）。
- dsh-plugins QoL 插件、看门狗扩展、portal devProxy 适配（各自仓将来另立变更）。

## Decisions

> **栈识别结论**：writer skill = **豁免**（仅本次有效）。证据：触达面为 nginx conf 模板 / `compose/services.yml` / Dockerfile / README / `.gitignore` 的聚合配置层，聚合层无对应 writer skill（nuxt-writer=Vue/Nuxt、spring-writer=Java、dsh-plugin-writer=dsh-plugins 仓、writing-skills=纯文档/技能均不匹配），用户已拍板豁免。
>
> **阶段 1.72 质疑结论**：**部分修正**（γ 路径幸存；10 攻击点 = 翻案 0 / 修正 5 / 记录 5，覆盖 23/23）。关键证据：代理层/上游双层 Basic 互斥 401 矩阵实测（A1）、`compose/languages.yml:118-120` management 含 `/shutdown`（A2）、旧镜像忘 `--build` 时无凭证 200 落缺省 vhost 实测（A3）、`-p 8091` already allocated 实测（A4）、仓根 `README.md:15` 快速开始含 nginx 首启（A5）。处置：修正级 A1–A5 已并入本设计与 tasks（模板去 15672/6666、`Authorization ""`、include 改精确路径、夹具改 `--network container:node`、仓根 README 一行）；记录级 A6–A10 见 Risks。全文见变更目录 `code-design.md` 附录。
>
> **阶段 1.75 界面演示**：未触发——C1 不成立（纯配置与文档改动，命中排除表首行）。

- **DD1 宿主 IP 注入**：envsubst 模板启动期把 `${DOCKER_HOST_IP}` 注为 `proxy_pass` 的 IP 字面量（`NGINX_ENVSUBST_FILTER=^DOCKER_HOST_IP$` 限定替换集）。被否：变量 proxy_pass+dockerhost（运行时 DNS 不读 /etc/hosts）、写死 IP（每机不同，`.env` vs `.env-example` 实证）、构建期渲染（IP 变更须重建镜像）。反例：宿主换网改 IP 时 envsubst 方案仅改 `.env` + `up -d` 即恢复。
- **DD2 模板挂载而非 COPY/入 site-enabled**：template 只读挂载到 `/etc/nginx/templates/`，输出 `/etc/nginx/conf-runtime/devportal.conf`。被否：COPY 进镜像（改白名单须 build）；放 site-enabled（该目录 gitignore 且模板未经 envsubst 会被 nginx 语法拒绝）。
- **DD3 FILTER 限定替换集**：防未来容器环境变量与 nginx 运行时变量同名（如 `host`）导致 `$host` 被静默替换。反例：无 filter 时注入 `host=foo` 会把 `map $host` 变 `map foo`。
- **DD4 白名单内联模板**（D3 承接）：`~^(808\d|809\d|4224|9119)\.xuqinqin\.men$ $1`，键 `$host`（归一化）整串锚定。**1.72 修正**：去 `15672`（RabbitMQ 管理 UI 自带 Basic，与代理层 Basic 实测互斥）、去 `6666`（management 含 `/shutdown`，公网暴露无收益）。被否：`$http_host` 键+宽松正则（放行 `8091.attacker.com` 伪造）；`.env` 参数化（D3 已否）。
- **DD5 白名单外 404 先于认证**：server 级 `if ($devportal_port = "") { return 404; }`（rewrite 阶段，早于 auth_basic）。被否：location 内判断（无效子域先弹 401 认证框）。
- **DD6 WS/流式透传**：`proxy_http_version 1.1` + Upgrade/Connection map + `proxy_buffering off` + 3600s 读写超时。被否：缺省 HTTP/1.0 到上游（HMR 握手失败）。
- **DD7 X-Forwarded-Proto 保留**：map `$http_x_forwarded_proto`（有则保留、缺则 `$scheme`）。被否：无条件 `$scheme`（把 CF 的 https 覆盖成 http，应用生成 http 绝对链接/重定向循环）。
- **DD8 凭证挂载 fail-fast**：htpasswd 长语法 `bind.create_host_path: false`（缺失即 up 失败）。被否：短语法（缺失时 Docker 建目录、请求 500、排障隐蔽）；**1.72 修正 A5**：仓根 README 快速开始补一行凭证前置，补齐 fresh clone 路径。
- **DD9 凭证哈希 apr1**：`openssl passwd -apr1`（镜像内 openssl 实测可用）。被否：明文、bcrypt（依赖宿主 apache2-utils）、其它 openssl 格式（非 nginx 点名格式）。README 命令用 `printf 'devuser:%s\n' "$(openssl passwd -apr1 ...)"` 防 `$apr1` 展开。
- **DD10 常驻**：`restart: unless-stopped`（D1 承接，与 cloudflared 同语义）。被否：按需启停（远程可用性绑定 PHP 开发在场）。
- **DD11 生效方式**：改模板/换凭证须 `docker compose restart nginx`（entrypoint 只在启动期跑 envsubst；`nginx -s reload` 不重渲染——README 划清两者）。
- **A1 修正（Authorization 置空）**：location 内 `proxy_set_header Authorization "";`——防代理层凭证透传上游（实测 base64 凭证会出现在上游 Authorization 头）；由此自带 Basic/Bearer 认证的上游不适用 devportal（边界写入 README 与 spec）。
- **A3 修正（fail-closed include）**：`nginx.conf` 用精确 `include /etc/nginx/conf-runtime/devportal.conf;`（非通配 `*.conf`）——模板未渲染时 `nginx -t` 失败拒绝启动，杜绝通配 include 的静默落缺省 vhost 无认证放行。
- 执行环境：直用主工作区。布局：/home/xuqinqin/develop/docker @ master（单仓：根仓即代码仓，落档提交 20e5c41a 已在 master）；装配：无需装配（纯配置变更，docker compose 运行环境即验证环境）；创建于 2026-12-18（衔接段用户拍板：隔离判据零命中——工作区干净、master 主分支、无并行 worktree，且容器与宿主端口无法被 worktree 隔离）

## 触达面清单（①，全部 docker 根仓）

| # | 文件 | 改动意图 | 关键改动点 |
| --- | --- | --- | --- |
| 1 | `containers/services/nginx/Dockerfile` | 构建期补齐模板/输出目录 | 既有 RUN 链追加 `mkdir -p /etc/nginx/templates /etc/nginx/conf-runtime` |
| 2 | `containers/services/nginx/nginx.conf` | http 块接线运行时生成配置 | `include /etc/nginx/conf.d/*.conf;` 后加**精确** `include /etc/nginx/conf-runtime/devportal.conf;`；不设 `default_server` |
| 3 | `containers/services/nginx/devportal.conf.template`（新建，入库） | 通配子域反代定义 | 3 个 map（端口白名单提取/Connection/X-Forwarded-Proto）+ 1 个 server（`server_name *.xuqinqin.men`、404 先于 auth、Basic Auth、`proxy_pass http://${DOCKER_HOST_IP}:$devportal_port`、Authorization 置空、WS/SSE/超时） |
| 4 | `containers/services/nginx/devportal.htpasswd`（新建，**不入库**） | Basic Auth 凭证 | 单行 `devuser:$apr1$...`；宿主 openssl 生成；gitignore |
| 5 | `compose/services.yml`（nginx 服务） | 服务接线 | `restart: unless-stopped`；environment 3 键（`DOCKER_HOST_IP`/`NGINX_ENVSUBST_OUTPUT_DIR`/`NGINX_ENVSUBST_FILTER`）；volumes +2（template 短语法 `:ro`、htpasswd 长语法 `create_host_path: false`） |
| 6 | `.gitignore` | 忽略凭证文件 | nginx 忽略段加 `/containers/services/nginx/devportal.htpasswd` |
| 7 | `containers/services/nginx/README.md` | devportal 使用与维护文档 | 机制/挂载表/凭证生成与轮换/白名单改法/CF 面板步骤/本地验证/fail-closed 与 reload 边界/Authorization 边界/X-Real-IP 说明 |
| 8 | `openspec/specs/devportal/spec.md`（落档产物） | 规范锚点 | 本变更落档生成 |
| 9 | `README.md`（仓根） | 快速开始补凭证前置 | `up -d mysql nginx` 前加一行首次启动提示（A5） |

**明确不改**：`.env`/`.env-example`（零新增变量）、`site-enabled/*`（本机不入库）、`ssl/`、`log/`、cloudflared 与其他服务。

## 接口与数据形状（③）

- **模板**（`devportal.conf.template`，最终内容以变更目录 `code-design.md` ③ 3.1 为准）：
  - `map $host $devportal_port { default ""; ~^(808\d|809\d|4224|9119)\.xuqinqin\.men$ $1; }`
  - `map $http_upgrade $devportal_connection_upgrade { default upgrade; "" close; }`
  - `map $http_x_forwarded_proto $devportal_proto { default $http_x_forwarded_proto; "" $scheme; }`
  - `server { listen 80; server_name *.xuqinqin.men; if ($devportal_port = "") { return 404; } auth_basic "devportal"; auth_basic_user_file /etc/nginx/devportal.htpasswd; location / { proxy_pass http://${DOCKER_HOST_IP}:$devportal_port; proxy_http_version 1.1; proxy_set_header Host $host; proxy_set_header Upgrade $http_upgrade; proxy_set_header Connection $devportal_connection_upgrade; proxy_set_header X-Real-IP $remote_addr; proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for; proxy_set_header X-Forwarded-Proto $devportal_proto; proxy_set_header Authorization ""; proxy_buffering off; proxy_read_timeout 3600s; proxy_send_timeout 3600s; } }`
  - 语义契约（实测矩阵）：正确凭证+存活上游 → 原样透传；缺失/错误凭证 → 401；白名单外/垃圾/多级子域 → 404（先于认证）；上游不可用 → 502；非本域 Host → 既有缺省 server。
- **compose 键**：`DOCKER_HOST_IP`（透传 `.env` 既有键）、`NGINX_ENVSUBST_OUTPUT_DIR=/etc/nginx/conf-runtime`、`NGINX_ENVSUBST_FILTER=^DOCKER_HOST_IP$`、`restart: unless-stopped`、两个挂载（template `:ro` 短语法；htpasswd 长语法 `read_only: true` + `bind.create_host_path: false`）。
- **凭证文件**：单行 `devuser:$apr1$<盐>$<哈希>`；生成 `umask 077; printf 'devuser:%s\n' "$(openssl passwd -apr1 '<密码>')" > containers/services/nginx/devportal.htpasswd`（镜像内 openssl 兜底命令见 code-design.md ③ 3.3）；轮换 = 重跑 + `restart nginx`。
- **CF 侧（人工）**：隧道 76778e82 加 Public Hostname：Subdomain `*` + Domain `xuqinqin.men` → Service `http://localhost:80`；确认 `*` CNAME → `<tunnel-id>.cfargotunnel.com`；三条精确规则不动。

## 证据锚（②，每触达模块 ≥1 条）

- Dockerfile：`containers/services/nginx/Dockerfile:2`（FROM 官方 nginx）、`:13-16`（既有 mkdir RUN 链）、`:18-20`（HOST_UID 建用户）；镜像实测 `/etc/nginx/templates` **不存在**（故须 mkdir）、`/usr/bin/envsubst` 与 `/usr/bin/openssl` 存在。
- nginx.conf：`:14` `http {`、`:47` 现有唯一站点 include、`:43-45` 既有 map 先例、`:33` `client_max_body_size 100m`。
- 模板机制：镜像内 `20-envsubst-on-templates.sh:32-34`（目录/后缀/OUTPUT_DIR）、`:40`（FILTER 按变量名过滤）、`:42-45`（输出目录缺失静默 return 0——A3 修正即为此兜底）、`:46-53`（envsubst 渲染）。
- compose：`compose/services.yml:142-155`（nginx 定义/端口）、`:156-162`（volumes）、`:163-164`（extra_hosts dockerhost——DOCKER_HOST_IP 既有依赖）、`:169-170`（backend 网络）。
- 外围：`.env:9` vs `.env-example:9`（IP 每机不同）；`compose/tools.yml:246`（cloudflared restart 同款）、`:256-257`（host 网络）；`compose/languages.yml:78,119-120`（端口整段占用——A4 夹具依据）；仓根 `README.md:15`（A5）；CF 证书 SAN 实测含 `*.xuqinqin.men`。

## 逐任务组实现要点（⑤，与 tasks.md 一一对齐）

- **G1 镜像与配置接线**：六处文件改动（触达面 #1/#2/#3/#5/#6/#7/#9）；断言：`docker compose config` 六项 grep 命中、nginx.conf 精确 include 行存在且在 http 块内、`git diff --check` 干净且 htpasswd 不进 git 可见面。
- **G2 凭证准备**：宿主生成 htpasswd；断言：文件存在、`^devuser:\$apr1\$` 匹配、`git check-ignore` 命中、无同名目录残留。
- **G3 重建与本地预验**：采 PHP vhost 基线 → `up -d --build nginx` → node netns 起 fixture → 矩阵断言（nginx -t、restart 策略、渲染产物 grep 六项、401×2/200/proto= https/404×3、路径与查询串透传、PHP vhost diff 为空、清理 fixture）。
- **G4 宿主 CF 人工**：面板加通配规则 + 确认 CNAME；外部断言：dig 非空、`https://8091` 401/200、9999 404、company-dsh 基线一致、证书 SAN。
- **G5 远程验收回归**：手机 4G 过 8091（登录+数据流+HMR WS 101）与 8081（console-app 单域）、反例 404×3、三公网入口回归、凭证轮换冒烟、常驻复验。（执行期注：8081 console-app 单域验收改判 N/A——用户确认生产形态也是前后端分开部署，见 tasks.md 附录 R4；7.1 用户 2026-12-18 回执通过，7.3 反例/回归/轮换/常驻复验 lead 实测全过，终态见 code-design G5）

## Risks / Trade-offs

- [A6 workstation 项目 18xxx 五位宿主端口超出默认白名单] → 记录级不修；需要时改模板正则自行加回（README 有改法）。
- [A7 `--build` 因 Dockerfile COPY 顺序重跑 apt，国内网络可能卡构建] → 走仓 CLAUDE.md「Build with Proxy」既有对策；勿为绕过而省 `--build`（会落入 A3 fail-closed 拒绝启动，属预期）。
- [A8 凭证命令明文密码进 shell history] → README 提供交互式输入写法（`openssl passwd -apr1` 无参）。
- [A9 `.gitignore` 仅忽略精确文件名，编辑器 swap/备份可入] → 记录级；apr1 哈希文件泄露成本可控，需要时把忽略行放宽为 `devportal.htpasswd*`。
- [A10 `X-Real-IP` 恒为桥接网关] → README 写明真实客户端 IP 取 `CF-Connecting-IP`。
- [CF 通配/精确共存、`*` CNAME 自动创建、通配 DNS 解析] → 文档与社区实践支持；G4 断言可证伪，失败回退逐端口精确规则或 SSH 隧道（Q2 兜底）。
- [Vite ≥6 `allowedHosts` 首轮 403] → G5 实测确认；属应用仓一行配置，届时另立变更（Q1）。
- [HMR wss 经 CF+nginx] → CF 隧道支持 WS（dsh GUI 流式在用）；G5 断言兜底。
- [设计假设 A1–A13] → 见变更目录 `code-design.md` ⑥（CF 面板人工、DOCKER_HOST_IP 可达、dev server 0.0.0.0 绑定、旧镜像须 --build、devuser 默认用户名等）。

## Migration Plan

1. 部署顺序 = tasks 组序：G1 改文件 → G2 生成凭证 → G3 `up -d --build nginx` + 本地矩阵 → G4 CF 面板 → G5 远程验收。
2. 回滚：`git checkout` 触达文件 + 删除 htpasswd + `docker compose up -d --build nginx` 重建（回到无 devportal 形态）；CF 面板删除 `*` 通配规则即可撤公网入口（三条精确规则全程未动）。
3. 落地后运维：白名单/模板改动 → `docker compose restart nginx`；凭证轮换 → 重跑生成命令 + `restart nginx`。

## Open Questions

（无——落档分歧点提问已收敛 Q1–Q5，结论见 tasks/design 对应条目；G4/G5 的实测型未知均带可证伪断言与兜底路径。）
