# add-devportal · 代码级蓝图（阶段 1.7）

> 仓：`/home/xuqinqin/develop/docker`（本变更全部落根仓 `docker`）
> 输入：`explore.md`（阶段 1 事实与取舍）、`decisions.md`（D1–D4 已收敛，本蓝图不推翻）
> 路由自证：系统提示 powered by 模型 = `deepseek-flash`；派发行路由值 = `deepseek-official/deepseek-flash` → 一致，无路由漂移。
> 蓝图预验：已在临时镜像/临时容器内实测本文模板（`nginx -t` 通过；状态矩阵 401/404/200、路径与查询串透传、Host/X-Forwarded-Proto/Upgrade 头透传均符合预期），详见 ② 末与 ⑤ G3。

## ① 触达面清单

| # | 仓 | 文件路径 | 改动意图 | 关键改动点 |
| --- | --- | --- | --- | --- |
| 1 | docker | `containers/services/nginx/Dockerfile` | 构建期补齐 envsubst 的模板目录与输出目录 | 第 16 行 RUN 链追加 `mkdir -p /etc/nginx/templates /etc/nginx/conf-runtime`（与既有 `mkdir /nginx && mkdir /nginx/log` 同一 RUN） |
| 2 | docker | `containers/services/nginx/nginx.conf` | http 块接线运行时生成的 devportal 配置 | 第 47 行 `include /etc/nginx/conf.d/*.conf;` **之后**加一行 `include /etc/nginx/conf-runtime/devportal.conf;`（**1.72 修正 A3：精确路径**——模板未渲染时 `nginx -t` 直接失败、fail-closed，而非通配 include 的静默落缺省 vhost）；不设 `default_server`，保持既有站点仍是缺省 server |
| 3 | docker | `containers/services/nginx/devportal.conf.template`（**新建**，入库） | 通配子域 → 宿主发布端口的映射反代定义 | 3 个 `map`（端口白名单提取 / Connection / X-Forwarded-Proto）+ 1 个 `server`（`server_name *.xuqinqin.men`、Basic Auth、白名单外 404、`proxy_pass http://${DOCKER_HOST_IP}:$devportal_port`） |
| 4 | docker | `containers/services/nginx/devportal.htpasswd`（**新建**，不入库） | Basic Auth 凭证文件 | 单行 `remote:$apr1$<salt>$<hash>`；宿主 `openssl passwd -apr1` 生成；`.gitignore` 忽略；compose 只读挂载到 `/etc/nginx/devportal.htpasswd` |
| 5 | docker | `compose/services.yml` | nginx 服务接线（环境变量 / 挂载 / 常驻策略） | nginx 块（142–170）：加 `restart: unless-stopped`（D1）；加 `environment` 3 键（`DOCKER_HOST_IP`、`NGINX_ENVSUBST_OUTPUT_DIR`、`NGINX_ENVSUBST_FILTER`）；加 2 个挂载（template 短语法 `:ro`；htpasswd 长语法 `read_only: true` + `bind.create_host_path: false`） |
| 6 | docker | `.gitignore` | 忽略宿主生成的凭证 | 在 nginx 忽略段（22–24 行后）加一行 `/containers/services/nginx/devportal.htpasswd` |
| 7 | docker | `containers/services/nginx/README.md` | 文档化 devportal 的使用与维护 | 新增「devportal（通配子域端口映射）」段：机制、挂载表补充、凭证生成/轮换命令、白名单改法、CF 面板步骤、本地验证命令、`restart` vs `reload` 注意点 |
| 8 | docker | `openspec/specs/devportal/spec.md`（**新建**，落档产物，非实现任务） | 规范落档锚点（D4 能力名 `devportal`） | 由规划落档阶段写入，不属实现触达；本设计不写 `openspec/` |
| 9 | docker | `README.md`（仓根） | 快速开始补 devportal 凭证前置（**1.72 修正 A5**：DD8 fail-fast 使 `up -d nginx` 硬依赖凭证存在） | 「快速开始」`docker compose up -d mysql nginx`（README.md:15）前加一行提示：首次启动 nginx 需先生成 `devportal.htpasswd`（指向 containers/services/nginx/README.md） |

**明确不改**：`.env` / `.env-example`（本变更不新增变量，复用既有 `DOCKER_HOST_IP`、`NGINX_VERSION`、`HOST_UID`、`HOST_GID`）；`containers/services/nginx/site-enabled/*`（本机不入库）；`ssl/*`；`log/`；`compose/tools.yml` 的 `cloudflared`（仅 CF 面板人工操作）；其他 compose 服务 / 语言容器 / dsh。

## ② 证据锚

**模块 1 · `containers/services/nginx/Dockerfile`（改）**
- `containers/services/nginx/Dockerfile:2` `FROM nginx:${NGINX_VERSION}`（基础镜像即官方 nginx，继承 envsubst 机制）。
- `containers/services/nginx/Dockerfile:4` `COPY nginx.conf /etc/nginx/`（主配置另有 compose 挂载覆盖）。
- `containers/services/nginx/Dockerfile:13-16` 现有 RUN 链已做 `mkdir /nginx && mkdir /nginx/log`（新 mkdir 并入此处）。
- `containers/services/nginx/Dockerfile:18-20` 用 `HOST_UID`/`HOST_GID` 建 `docker` 用户（决定 htpasswd 文件可读性前提）。

**模块 2 · `containers/services/nginx/nginx.conf`（改）**
- `containers/services/nginx/nginx.conf:14` `http {`；`:47` 现有唯一站点 include `include /etc/nginx/conf.d/*.conf;`（新 include 紧随其后，保持默认 server 不变）。
- `containers/services/nginx/nginx.conf:43-45` 已有 `map` 先例（`map $host $temp_path_root`），无需新增模块加载。
- `containers/services/nginx/nginx.conf:33` `client_max_body_size 100m;`（devportal 继承 http 级限额，不再单设）。

**模块 3 · `containers/services/nginx/devportal.conf.template`（新建）**
- 新建；机制依赖镜像内脚本：`docker-nginx:1.28.0:/docker-entrypoint.d/20-envsubst-on-templates.sh:32-34`（模板目录默认 `/etc/nginx/templates`、后缀 `.template`、输出目录默认 `/etc/nginx/conf.d` 且可用 `NGINX_ENVSUBST_OUTPUT_DIR` 覆盖）、`:40`（`defined_envs` 由 `NGINX_ENVSUBST_FILTER` 过滤环境变量名生成）、`:41`（模板目录不存在直接 `return 0`）、`:42-45`（输出目录不存在/不可写只记 ERROR 后 `return 0`，静默跳过）、`:46-53`（`find ... -name "*.template"` → `envsubst "$defined_envs"` → 写输出）。
- 基础镜像核证（2026-12-18 实测）：`/usr/bin/envsubst` 存在；`/usr/bin/openssl` 存在；`/etc/nginx/templates` **不存在**（故 Dockerfile 显式 mkdir）；官方 `/docker-entrypoint.sh` 仅在启动流程调用 `/docker-entrypoint.d/` 脚本（`runtime reload` 不重新 envsubst）。
- 写入目标由 `NGINX_ENVSUBST_OUTPUT_DIR=/etc/nginx/conf-runtime` 决定，输出文件为 `/etc/nginx/conf-runtime/devportal.conf`，与 nginx.conf 的 include 对齐。

**模块 4 · `containers/services/nginx/devportal.htpasswd`（新建，不入库）**
- 新建；凭证格式用 nginx `auth_basic_user_file` 支持的 apr1（`$apr1$`），宿主机/镜像内 `openssl passwd -apr1` 均可生成（镜像内 `which openssl` → `/usr/bin/openssl` 实测）。
- 参考 `.gitignore:22-24` 的 nginx 敏感/本机文件忽略模式（`/containers/services/nginx/site-enabled/*`、`/containers/services/nginx/ssl/*`），新增忽略行同段。

**模块 5 · `compose/services.yml`（改）**
- `compose/services.yml:142-155` nginx 服务定义、build args、端口 `80:80` / `443:443`。
- `compose/services.yml:156-162` 现有 volumes 列表（站点目录、nginx.conf、ssl、log、`/data/tmp:/tmp`）。
- `compose/services.yml:163-164` `extra_hosts: dockerhost:${DOCKER_HOST_IP}`（证明 `DOCKER_HOST_IP` 已是该服务既有依赖事实）。
- `compose/services.yml:169-170` nginx 在 `backend` bridge 网络（非 host 网络）。
- 现有 `environment` 列表风格见 `compose/services.yml:12-16`、`48-52`（新环境变量沿用 `- KEY=value` 列表式）。

**模块 6 · `.gitignore`（改）**
- `.gitignore:22-24` nginx 忽略段；`.gitignore:35` `.env` 忽略；`.gitignore:46-47` 展示「为运行时生成物加注释并忽略」的既有写法（可仿写注释）。

**模块 7 · `containers/services/nginx/README.md`（改）**
- `containers/services/nginx/README.md:17-25` 挂载表（需增补两行）；`:100-121` 使用方式（`restart` 与 `docker exec nginx nginx -s reload` 均列出，需在 devportal 段指明后者不重跑 envsubst）；`:123-125` FPM 联动段（README 内「配置 + 命令」说明先例）。

**模块 8 · `openspec/specs/devportal/spec.md`（新建，落档产物）**
- 新建；`openspec/config.yaml`（schema: spec-driven，语言 zh-CN）要求落档产物用 zh-CN；`openspec/specs/.gitkeep` 存在，尚未有 devportal 能力目录（`git status` 显示 `openspec/` 当前未跟踪）。

**外围事实（不改但为设计前提）**
- `.env:9` `DOCKER_HOST_IP=192.168.3.99` vs `.env-example:9` `DOCKER_HOST_IP=10.0.0.11`（**每机不同**，证明 IP 不能写死进模板）；`.env:80` `NGINX_VERSION=1.28.0`；`.env:16-17` `HOST_UID=1000` / `HOST_GID=984`。
- `compose/tools.yml:242-261` `cloudflared`：remote-managed 命名隧道（`:247-250` 注释说明 ingress 在 CF 面板、本机只给 `TUNNEL_TOKEN`）、`:246` 同为 `restart: unless-stopped`、`:256-257` `network_mode: host`（`http://localhost:80` 即宿主发布端口 → nginx 容器 80）。
- `containers/services/nginx/site-enabled/{default,child,resource}.conf:5` 精确 `server_name`（`www.web.localhost` / `www.child.localhost` / `www.resource.localhost`），不受 `*.xuqinqin.men` 通配影响；该目录本机不入库（`.gitignore:22`，`git ls-files` 无记录）。
- **本地既有镜像注意**：`docker-nginx:1.28.0` 为 12 个月前的旧构建（镜像内 `/etc/nginx/nginx.conf` 为旧版 `user docker;`，与当前仓内 `nginx.conf:1` `user docker nginx;` 不一致）→ 实现阶段必须 `docker compose up -d --build nginx`，不能只 restart。

**设计期预验结果（临时镜像内执行，非项目改动）**
- 用本文模板 + 临时 nginx.conf（`user nginx;` + conf-runtime include）+ 测试上游容器：`nginx -t` 输出 `syntax is ok / test is successful`。
- 实测矩阵：无凭证 401；错凭证 401；正确凭证 200 且上游收到 `uri=/foo/bar?x=1`、`host=8091.xuqinqin.men`、`conn=close`；带 `X-Forwarded-Proto: https` 时上游收到 `proto=https`，否则 `proto=http`；带 `Upgrade: websocket` + `Connection: Upgrade` 时上游收到 `upgrade=websocket conn=upgrade`；`Host: 9999.xuqinqin.men`、`Host: garbage.xuqinqin.men`、`Host: 3306.xuqinqin.men` 均 404（且无凭证也是 404，未弹认证）；`Host: 8091.xuqinqin.men:80` 归一化为 `8091.xuqinqin.men` 仍 200。

## ③ 接口与数据形状

### 3.1 `devportal.conf.template`（最终建议内容，三种 `map` + 一个 `server`）

```nginx
# devportal：*.xuqinqin.men 一级标签=宿主发布端口（白名单内）→ 代理到宿主 DOCKER_HOST_IP:端口
# envsubst 模板：NGINX_ENVSUBST_FILTER 限定只替换 DOCKER_HOST_IP 占位；其余 $ 为 nginx 运行时变量
map $host $devportal_port {
    default "";
    ~^(808\d|809\d|4224|9119)\.xuqinqin\.men$ $1;
}

map $http_upgrade $devportal_connection_upgrade {
    default upgrade;
    ""      close;
}

map $http_x_forwarded_proto $devportal_proto {
    default $http_x_forwarded_proto;
    ""      $scheme;
}

server {
    listen 80;
    server_name *.xuqinqin.men;

    # 未命中白名单：server 级 rewrite 阶段直接 404（早于 auth_basic，不弹认证框）
    if ($devportal_port = "") {
        return 404;
    }

    auth_basic "devportal";
    auth_basic_user_file /etc/nginx/devportal.htpasswd;

    location / {
        proxy_pass http://${DOCKER_HOST_IP}:$devportal_port;
        proxy_http_version 1.1;

        proxy_set_header Host $host;
        proxy_set_header Upgrade $http_upgrade;
        proxy_set_header Connection $devportal_connection_upgrade;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $devportal_proto;
        proxy_set_header Authorization "";

        proxy_buffering off;
        proxy_read_timeout 3600s;
        proxy_send_timeout 3600s;
    }
}
```

**形状约定**
- 模板文件后缀必须是 `.template`（脚本按 `*$suffix` 匹配）。
- 唯一可被 envsubst 替换的占位是 `${DOCKER_HOST_IP}`（由 `NGINX_ENVSUBST_FILTER=^DOCKER_HOST_IP$` 保证）；`$host`、`$http_upgrade`、`$devportal_port`、`$scheme`、`$1` 等全部保持为 nginx 运行时变量。
- 渲染产物路径固定 `/etc/nginx/conf-runtime/devportal.conf`；nginx.conf 只 include `/etc/nginx/conf-runtime/*.conf`，不 include template 目录本身。
- 白名单正则（D3 已决，写死不参数化；**1.72 修正 A1/A2**：去 `15672`（RabbitMQ 管理 UI 自带 Basic 认证，与代理层 Basic 实测互斥不可达）、去 `6666`（management 含 `/shutdown`，公网暴露无收益只有攻击面））：`~^(808\d|809\d|4224|9119)\.xuqinqin\.men$ $1`；`$host` 为键（nginx 已归一化：去端口、小写），锚定整串防 Host 伪造；需要时按 README 自行加回并自担风险。
- `server_name *.xuqinqin.men` 前导通配可匹配多级子域；`listen 80` 不带 `default_server`，不抢既有站点的缺省 server 身份。
- 语义契约（已实测）：`有效子域 + 正确凭证 + 上游存活` → 上游响应（原样路径与查询串、不剥 Set-Cookie、不加重写前缀）；`有效子域 + 缺失/错误凭证` → 401；`白名单外端口 / 垃圾标签 / 非白名单命名（如 3306）/ 多级子域` → 404（rewrite 阶段返回，先于认证）；`上游不可用` → 502（nginx 默认）；`非 *.xuqinqin.men 的 Host` → 落到既有缺省 server（行为不变）。
- 头契约：`Host` 传 `$host`（即 `<port>.xuqinqin.men`）；`X-Forwarded-Proto` 有上游值（CF 透传的 `https`）则保留，否则用 `$scheme`；`X-Forwarded-For` 追加；`Connection`/`Upgrade` 走 map；**Authorization 置空**（1.72 修正 A1：防 devportal 凭证透传上游；由此自带 Basic/Bearer 认证的上游不适用 devportal——此类服务走 SSH 隧道，或将来 CF Access 变更）；不设置 `proxy_redirect`、不改 Location/Cookie。

### 3.2 `compose/services.yml` nginx 服务增量（形状）

```yaml
  nginx:
    # …既有 build / container_name / image / ports 不变…
    restart: unless-stopped
    environment:
      - DOCKER_HOST_IP=${DOCKER_HOST_IP}
      - NGINX_ENVSUBST_OUTPUT_DIR=/etc/nginx/conf-runtime
      - NGINX_ENVSUBST_FILTER=^DOCKER_HOST_IP$
    volumes:
      - ${HOST_PROJECT_PATH}:${HOST_PROJECT_PATH}
      - ../containers/services/nginx/site-enabled:/etc/nginx/conf.d
      - ../containers/services/nginx/nginx.conf:/etc/nginx/nginx.conf
      - ../containers/services/nginx/ssl:/etc/nginx/ssl
      - ../containers/services/nginx/log:/nginx/log
      - ../containers/services/nginx/devportal.conf.template:/etc/nginx/templates/devportal.conf.template:ro
      - type: bind
        source: ../containers/services/nginx/devportal.htpasswd
        target: /etc/nginx/devportal.htpasswd
        read_only: true
        bind:
          create_host_path: false
      - /data/tmp:/tmp
```

**配置键契约**

| 键 | 来源 | 值 | 消费方 |
| --- | --- | --- | --- |
| `DOCKER_HOST_IP`（compose environment，透传） | `.env` 既有键（`.env:9`） | 宿主可达 IP（每机不同） | envsubst 模板替换为 `proxy_pass` 的 IP 字面量 |
| `NGINX_ENVSUBST_OUTPUT_DIR` | compose 字面量 | `/etc/nginx/conf-runtime` | 镜像内 `20-envsubst-on-templates.sh:34` |
| `NGINX_ENVSUBST_FILTER` | compose 字面量 | `^DOCKER_HOST_IP$` | 镜像内 `20-envsubst-on-templates.sh:37,40`（只允许替换该变量） |
| `restart` | compose 字面量（D1） | `unless-stopped` | Docker 重启策略 |
| template bind | 仓内文件（入库） | `/etc/nginx/templates/devportal.conf.template`，只读 | 镜像 entrypoint 模板扫描 |
| htpasswd bind | 宿主生成（gitignore） | `/etc/nginx/devportal.htpasswd`，只读，`create_host_path: false` | nginx `auth_basic_user_file` |

- 不新增任何 `.env` / `.env-example` 键；`NGINX_VERSION`、`HOST_UID`、`HOST_GID` 继续按既有方式被 build args 使用（`compose/services.yml:146-150`）。

### 3.3 `devportal.htpasswd` 文件形态与生成接口

- 形态：单行文本，`用户名:apr1 哈希`，例：`remote:$apr1$AbCdEfGh$......................................`（apr1 哈希共 8 字符盐 + 22 字符摘要；`$` 必须原样保留）。
- 生成命令（宿主，仓根执行；`umask 077` 保证仅属主可读，运行容器 worker 用户 uid=`HOST_UID` 与宿主 uid 一致时可读）：
  ```bash
  umask 077
  printf 'remote:%s\n' "$(openssl passwd -apr1 '这里替换为你的强密码')" \
    > containers/services/nginx/devportal.htpasswd
  ```
  若宿主没有 openssl，可用镜像内 openssl 兜底：
  ```bash
  umask 077
  HASH=$(docker run --rm --entrypoint openssl docker-nginx:1.28.0 passwd -apr1 '这里替换为你的强密码')
  printf 'remote:%s\n' "$HASH" > containers/services/nginx/devportal.htpasswd
  ```
- 轮换（D2a）：重跑上述命令覆盖文件 → `docker compose restart nginx`；不需要重建镜像，不需要改 compose。
- 用户名 `remote`（设计期假设为 devuser，执行期用户拍板改定，见 tasks.md 附录 R2）；认证 realm 固定 `devportal`。

### 3.4 CF 侧数据形状（人工操作，非代码）

- 隧道：`76778e82`（remote-managed；`TUNNEL_TOKEN` 在宿主 `/home/xuqinqin/.secrets`，`compose/tools.yml:251-253`）。
- Public hostname 新增一条：Subdomain `*` + Domain `xuqinqin.men` → Service `http://localhost:80`；Path 留空；不挂 Access application。
- 既有三条精确规则（company-dsh / company-dbx / company-arch-ssh）原样保留（精确优先于通配）。
- DNS：`*.xuqinqin.men` 的 CNAME → `<tunnel-id>.cfargotunnel.com`（橙色云）需存在，CF 可自动创建；TLS 依赖 Universal SSL 的一级子域覆盖（`*.xuqinqin.men`）。

## ④ 决策记录

> **栈识别结论（必须）**：writer skill = **豁免**。证据：触达面为 nginx conf 模板 / `compose/services.yml` / `Dockerfile` / `README.md` / `.gitignore` 的聚合层配置；当前技能目录的 writer 类技能为 `nuxt-writer`（Vue/Nuxt）、`spring-writer`（Java/Spring）、`dsh-plugin-writer`（dsh-plugins 仓）、`writing-skills`（写技能本身），无覆盖 nginx/compose/Dockerfile/README 聚合层的 writer skill。用户已拍板豁免，**仅本次有效**。

**DD1 · 宿主 IP 注入方式：envsubst 注入 `${DOCKER_HOST_IP}` 为 IP 字面量**
- 落点：`devportal.conf.template` 的 `proxy_pass http://${DOCKER_HOST_IP}:$devportal_port;` + compose 环境变量 `DOCKER_HOST_IP` / `NGINX_ENVSUBST_*`。
- 被否方案与理由：
  - 依赖 `extra_hosts` 的 `dockerhost` + 变量 `proxy_pass`：nginx 变量 `proxy_pass` 走运行时 DNS resolver，不读 `/etc/hosts`，`dockerhost` 是 hosts 别名而非容器名，Docker 内置 DNS（127.0.0.11）解析不了；
  - 模板里写死 IP：IP 每机不同（`.env:9` = 192.168.3.99 vs `.env-example:9` = 10.0.0.11），写死会跨机失效；
  - 镜像构建期渲染配置：宿主 IP 变化要重建镜像，且环境变量在构建期不可得（只能用 build arg 或再挂载）。
- 反例：宿主换 Wi-Fi 导致 `DOCKER_HOST_IP` 变化时，写死 IP 的模板不重建就全部 502；而 envsubst 方案只改 `.env` + `docker compose up -d nginx` 即恢复（启动时现读）。
- 证据：`compose/services.yml:163-164`、`.env:9`、`.env-example:9`、镜像脚本 `:31-53`。

**DD2 · 模板以宿主文件只读挂载进镜像默认模板目录，而非 COPY 进镜像或放进 site-enabled**
- 落点：compose volume `../containers/services/nginx/devportal.conf.template:/etc/nginx/templates/devportal.conf.template:ro` + Dockerfile mkdir `/etc/nginx/templates` 与 `/etc/nginx/conf-runtime` + nginx.conf include。
- 被否方案与理由：
  - COPY 进镜像：改白名单/注释都要 `build`，且与既有 `nginx.conf` 的「COPY + 宿主挂载」双轨中挂载才是日常迭代路径；
  - 直接把模板放到 `site-enabled/` 并 include：该目录是 gitignore 的本机目录（`.gitignore:22`），且模板含 `${DOCKER_HOST_IP}` 与 `.template` 后缀，nginx 直接 include 会语法失败；也拿不到 envsubst 的 `NGINX_ENVSUBST_OUTPUT_DIR` 语义。
- 反例：改白名单后若走 COPY，用户只 `restart` 不 `build` 会继续用旧端口集，且没有任何报错；挂载 + 启动期 envsubst 则 `restart` 即生效（README 写明流程）。
- 证据：`containers/services/nginx/nginx.conf:47`、镜像脚本 `:32-34,41-53`、镜像内 `/etc/nginx/templates` 缺失（实测）。

**DD3 · 用 `NGINX_ENVSUBST_FILTER=^DOCKER_HOST_IP$` 限定替换集合**
- 落点：compose environment 第三键。
- 被否方案与理由：不设 filter 时，脚本把容器全部环境变量名传入 `envsubst`（脚本 `:40`）；一旦将来出现与 nginx 运行时变量同名的环境变量（例如有人加 `host`、`http_upgrade`、`scheme`、`remote_user`），`$host` 等会被静默替换成环境值，配置语义被破坏且难排查。
- 反例：若容器环境注入 `host=foo`，无 filter 时模板里的 `map $host` 变成 `map foo` → `nginx -t` 报错或路由全错；有 filter 时 `$host` 原样保留（设计期实测渲染结果 `map $host` 未被替换）。
- 证据：镜像脚本 `:37,40`；设计期临时容器渲染断言（见 ②）。

**DD4 · 白名单内联在模板的 `map`（继承 D3，不重开）与正则形状**
- 落点：`~^(808\d|809\d|6666|4224|15672|9119)\.xuqinqin\.men$ $1;`（键 `$host`，默认 `""`）。
- 被否方案与理由：
  - D3=B（`.env` 参数化）已否（decisions D3：正则经 envsubst 表达力受限、跨机同值收益低、同步维护成本高）；
  - 以 `$http_host` 为键 + 不锚定/宽松前缀（如 `~^(808\d)`）：`$http_host` 带端口且未归一化，宽松匹配会放行 `8091.attacker.com` 这类 Host 伪造；
  - 用 `server_name` 正则直接捕获端口而不做白名单 map：`server_name` 不能对捕获结果做数值白名单，仍需 map，且 map 默认值可统一兜 404。
- 反例：`Host: 8091.evil.com` 若用无后缀锚定的 `~^(808\d)` 会被转发到宿主 8091；本蓝图的正则要求 `\.xuqinqin\.men$` 锚定整串，实测该 Host 不匹配本 server。另：`Host: 8091.xuqinqin.men:80` 因 `$host` 归一化（去端口）实测仍 200。
- 证据：decisions.md D3；设计期矩阵实测（② 末）。

**DD5 · 白名单外返回 404 放在 server 级 `if`（rewrite 阶段），先于 `auth_basic`**
- 落点：`server` 顶部 `if ($devportal_port = "") { return 404; }`。
- 被否方案与理由：
  - 放到 `location /` 内判断 → 先过 access 阶段（auth_basic），无效子域会先弹 401 认证框，用户莫名输入密码；
  - 不做 404 直接 `proxy_pass` 空端口 → nginx 启动/请求报错或 500。
- 反例：实测 `Host: 9999.xuqinqin.men` 与 `Host: garbage.xuqinqin.men` 在**不带凭证**时均返回 404 而非 401，符合 explore「未匹配 404」安全边界；若按被否方案会返回 401，与验收反例不符。
- 说明：nginx「if is evil」约束下本处仅用 `if(...) { return ...; }`（安全形态，且位于 server 上下文），不再在其内写其他指令。
- 证据：设计期矩阵实测（② 末）；explore「安全边界」条。

**DD6 · WebSocket / 流式响应透传用 `proxy_http_version 1.1` + Upgrade/Connection map + `proxy_buffering off`**
- 落点：两个 `map`（`$devportal_connection_upgrade`、`$devportal_proto`）与 location 内 proxy 指令。
- 被否方案与理由：不设 `proxy_http_version 1.1` 与 `Upgrade`/`Connection` 头，nginx 默认 HTTP/1.0 到上游 → Vite/Nuxt HMR 的 WS 握手失败；不关 `proxy_buffering` → SSE/HMR 长连接被缓冲，页面更新延迟。
- 反例：实测带 `Upgrade: websocket` + `Connection: Upgrade` 的请求到达上游时头为 `upgrade=websocket conn=upgrade`（说明映射与传递生效）；若按缺省配置上游收到的是 HTTP/1.0 且无 upgrade 头，HMR 无法建立。
- 证据：设计期实测（② 末）；explore 目标「WebSocket upgrade 透传」。

**DD7 · 保留 CF 传来的 `X-Forwarded-Proto`，仅在缺失时回退 `$scheme`**
- 落点：`map $http_x_forwarded_proto $devportal_proto` + `proxy_set_header X-Forwarded-Proto $devportal_proto;`。
- 被否方案与理由：无条件 `proxy_set_header X-Forwarded-Proto $scheme;` 会把 CF 隧道的 `https` 覆盖成 nginx 看到的 `http`；应用（Nuxt/Nitro、登录重定向）可能生成 http 绝对地址或触发重定向循环/混合内容。
- 反例：实测带 `X-Forwarded-Proto: https` 头时上游收到 `proto=https`；不带时收到 `proto=http`。若无条件覆盖，前者会变成 `http`，与本反例相反。
- 证据：设计期实测（② 末）；CF 隧道在边缘终止 TLS，回源 cloudflared 到 nginx 为 http（explore 链路 ③④⑤）。

**DD8 · htpasswd 挂载用长语法 `create_host_path: false`（缺失即失败）**
- 落点：`compose/services.yml` nginx volumes 第二项长语法。
- 被否方案与理由：
  - 短语法 `../.../devportal.htpasswd:/etc/nginx/devportal.htpasswd:ro`：宿主机缺失该文件时 Docker/Compose 会自动把源路径创建成**目录**挂进去 → 之后 `openssl ... > devportal.htpasswd` 因目标为目录失败，且 nginx `auth_basic_user_file` 指向目录请求报 500，故障隐蔽；
  - 挂整个目录：需要额外目录与 `.gitkeep`，并在目录内再放凭证，改动面更大。
- 反例：全新 clone 未生成凭证时，短语法不会报错而是默默造出 `devportal.htpasswd/` 目录，首次请求 500；长语法 `create_host_path: false` 让 `docker compose up -d nginx` 直接报 bind source 缺失（已用 Compose v5.6.0 `docker compose config` 验证长语法可解析）。README 与 G2 任务顺序要求先生成凭证。
- 证据：设计期 `docker compose config` 对长语法解析通过（本机 Compose v5.6.0）；`.gitignore:22-24` 同类敏感文件模式。

**DD9 · 凭证哈希用 `openssl passwd -apr1`（而非 bcrypt/明文/其它）**
- 落点：README 生成命令与 `devportal.htpasswd` 单行 apr1 格式。
- 被否方案与理由：
  - 明文：nginx 支持但公网隧道下等同于裸密码文件，不可接受；
  - `htpasswd -B`（bcrypt）：依赖 apache2-utils 在宿主存在，跨机不保证；且镜像不内置；
  - 其它 `openssl passwd -6` 等：不是 nginx 文档点名的 auth_basic 哈希格式，存在兼容风险。
- 反例：若把生成的哈希复制进双引号 `echo "remote:$apr1$..."`（未加单引号/未转义），`$apr1` 会被 shell 展开成空，写出残行，所有请求 401；本蓝图统一用 `printf 'remote:%s\n' "$(openssl passwd -apr1 ...)"`（命令替换结果不二次展开）。
- 证据：镜像内 `/usr/bin/openssl` 存在（实测）；设计期用 apr1 生成凭证在临时容器实测 200/401 正常。

**DD10 · nginx 常驻 `restart: unless-stopped`（继承 D1，不重开）**
- 落点：`compose/services.yml` nginx 服务加一行。
- 被否方案与理由：维持按需启停 → 远程真机验证时 nginx 不在跑，devportal 不可用，违背 explore 目标。
- 反例：宿主重启或 `docker compose down`/单服务退出后，未设 restart 的 nginx 不自动回来，手机访问 502/连接拒绝；`unless-stopped` 与 cloudflared 同款语义（`compose/tools.yml:246`）。
- 证据：decisions D1；`compose/tools.yml:246`。

**DD11 · 改模板/换凭证的生效方式是 `restart`（不是 `nginx -s reload`）**
- 落点：README 使用说明 + G3/G5 验证步骤。
- 被否方案与理由：以为 `docker exec nginx nginx -s reload` 会重新跑 envsubst → 不会（entrypoint 脚本只在容器启动时执行；reload 只重读已生成的 conf）。
- 反例：编辑 `devportal.conf.template` 改白名单后执行 `nginx -s reload`，`/etc/nginx/conf-runtime/devportal.conf` 内容不变，新端口仍 404；必须 `docker compose restart nginx` 或 `docker compose up -d --force-recreate nginx`。
- 证据：镜像脚本 `:31-53`（由启动入口调用）；`containers/services/nginx/README.md:100-121` 两种命令并存需在 devportal 段划清。

## ⑤ 逐任务组实现要点

> 组序与上游建议一致；每组末给出可执行断言（具体命令或期望值，不写「正常/已实现」）。命令默认在仓根 `/home/xuqinqin/develop/docker` 执行，且 docker CLI 可用。

### G1 镜像与配置接线

**改动**
1. `containers/services/nginx/Dockerfile:16`：`mkdir /nginx && mkdir /nginx/log` 改为 `mkdir /nginx && mkdir /nginx/log && mkdir -p /etc/nginx/templates /etc/nginx/conf-runtime`。
2. `containers/services/nginx/nginx.conf:47` 之后（`}` 之前）加 `    include /etc/nginx/conf-runtime/devportal.conf;`（精确路径，见 ①#2 修正 A3）。
3. 新建 `containers/services/nginx/devportal.conf.template`，内容照抄 ③ 3.1（文件以 UTF-8/LF 落盘）。
4. `compose/services.yml` nginx 服务：加 `restart: unless-stopped`、`environment` 三键、两个挂载（照抄 ③ 3.2）。
5. `.gitignore`：nginx 忽略段加 `/containers/services/nginx/devportal.htpasswd`。
6. `containers/services/nginx/README.md`：新增 devportal 段（机制、挂载两行、凭证命令与轮换、白名单改法「改模板 → `docker compose restart nginx`」、CF 面板步骤、本地 curl 验证命令、权限说明、`reload` 不生效说明、**不适用自带 Authorization 认证上游的边界**、**fail-closed 行为说明**（模板未渲染时拒绝启动属预期）、**X-Real-IP 恒为网关的说明**（真实客户端 IP 取 `CF-Connecting-IP`））；仓根 `README.md` 快速开始段加一行凭证前置提示（①#9）。

**断言**
```bash
docker compose config --no-path-resolution nginx >/tmp/nginx-compose-config.yml   # exit 0
grep -F 'NGINX_ENVSUBST_OUTPUT_DIR: /etc/nginx/conf-runtime' /tmp/nginx-compose-config.yml
grep -F 'NGINX_ENVSUBST_FILTER: ^DOCKER_HOST_IP$$' /tmp/nginx-compose-config.yml   # config 输出把 $ 转义为 $$
grep -F 'DOCKER_HOST_IP:' /tmp/nginx-compose-config.yml
grep -F 'create_host_path: false' /tmp/nginx-compose-config.yml
grep -F 'restart: unless-stopped' /tmp/nginx-compose-config.yml
grep -F 'devportal.conf.template' /tmp/nginx-compose-config.yml
grep -F 'devportal.htpasswd' /tmp/nginx-compose-config.yml
grep -Fx '    include /etc/nginx/conf-runtime/devportal.conf;' containers/services/nginx/nginx.conf
# include 在 http 块内：行号必须落在 14（http {）与 48（}）之间
grep -n 'include /etc/nginx/conf-runtime/devportal\.conf;' containers/services/nginx/nginx.conf
git diff --check            # 无空白错误；git status 中新 template 应出现、devportal.htpasswd 不应出现
```

> **执行期终形态（组 2 已执行，2026-12-18）**：七触达文件全部落位——Dockerfile:16 同 RUN 链追加（未新增镜像层）；nginx.conf:48 精确 include（插入后收尾 `}` 顺移至 49，断言区间相应为 14–49，意图满足）；template 与 ③ 3.1 逐字 diff 零差异（15672/6666 零命中）；compose 三键 + 两挂载落位（config 渲染 `NGINX_ENVSUBST_FILTER: ^DOCKER_HOST_IP$$`、`DOCKER_HOST_IP` 透传 `.env` 值成功）；`.gitignore:27` 精确忽略（`git check-ignore` 命中）；nginx README +65 行（`devportal` 计数 11）；仓根 README:15 凭证前置（15 行 < 16 行）。组级断言全绿：`docker compose config` exit 0、六项 grep 全 HIT、`git diff --check` 干净、htpasswd 不在 git 可见面。执行事件留痕（登记簿 `/tmp/spec-flow/add-devportal/progress.md`）：T2.1 首派死于 RATE_LIMIT 429 零落盘 → 三档回退① fallback（zai-coding-cn/glm-5.3-flash）重派完成；T2.2/T2.3 检查点①因登记簿 agent 占位停手一次（fail-closed 判定正确）→ lead 补绑后同实例续话完成。

### G2 Basic Auth 凭证准备

**动作**
1. 按 ③ 3.3 生成 `containers/services/nginx/devportal.htpasswd`（宿主用户 `xuqinqin`，umask 077；密码由用户自定）。
2. 确认不进入版本控制。

**断言**
```bash
test -f containers/services/nginx/devportal.htpasswd
grep -qE '^remote:\$apr1\$' containers/services/nginx/devportal.htpasswd   # exit 0
test "$(wc -l < containers/services/nginx/devportal.htpasswd)" -eq 1
git check-ignore -v containers/services/nginx/devportal.htpasswd            # 命中本仓 .gitignore 新规则
git status --short | grep -F 'devportal.htpasswd' && echo 'FAIL: 凭证进入了 git 可见面' || echo 'OK'
```
另：若之前误用短语法启动过，先确认宿主不存在同名**目录**（`test -d containers/services/nginx/devportal.htpasswd` 应为假）；若存在空目录则先 `rmdir` 再生成文件。

### G3 重建与本地预验

**动作**
1. 改动前采 PHP vhost 基线（若未采）：
   ```bash
   for h in www.web.localhost www.child.localhost www.resource.localhost; do
     curl -s -o /dev/null -w "$h %{http_code}\n" -H "Host: $h" http://127.0.0.1/
   done > /tmp/php-vhost-before.txt
   ```
   > **执行期终形态（组 1 已执行，2026-12-18）**：本节所有 `http://127.0.0.1/` curl 均为**宿主视角写法**——实际执行面在 dsh 容器（docker_backend bridge 网络）时须等价改走 `http://$DOCKER_HOST_IP/`（`.env:9`）并加 `curl --noproxy '*'`：直连 127.0.0.1 命中 dsh 自身 netns（000/exit 7）；且 dsh 有 `http_proxy=http://172.19.0.1:7897`（mihomo）、DOCKER_HOST_IP 不在 no_proxy，不带 `--noproxy` 会拿到代理远端回的假 502。断言 3/4/5 全部本地 curl 同此适配（规则 R1，全文见 tasks.md 附录）。基线已采集落盘（`/tmp/php-vhost-before.txt`，3 行，r2/lead/r3 三方一致）：`www.web.localhost 500`、`www.child.localhost 404`、`www.resource.localhost 404`；根因实测——`/develop` 路径在容器内不存在（宿主挂载点为 `/home/xuqinqin/develop`，child/resource 的 alias 目标落空 → 404，error.log 佐证 `/develop/data/index.html is not found`）；web 的 `location /` 无 root，`try_files $uri $uri/console` 回退触发内部重定向循环（error.log 佐证 `rewrite or internal redirection cycle while internally redirecting to "//console/console/..."` → 500）。nginx 以未改动形态启动（既有容器 up、无 `--build`）。

   > **执行期终形态（组 4/G3a 已执行，2026-12-18）**：`docker compose up -d --build nginx` 重建成功——apt 层走既有代理 `172.19.0.1:7897` 约 80s 未卡（无需 Build with Proxy 显式对策），新镜像 `cb8a3d84ae45`、容器 Recreated→Started（Up）。六项断言全绿：`nginx -t` 通过、RestartPolicy=`unless-stopped`、渲染产物 `proxy_pass http://192.168.3.99:$devportal_port;`（IP 字面量注入且运行时变量原样）、`server_name *.xuqinqin.men;` / `proxy_http_version 1.1;` / `Upgrade` / `X-Forwarded-Proto` 四项 grep 全命中；`NGINX_ENVSUBST_FILTER=^DOCKER_HOST_IP$` 生效核证（仅 DOCKER_HOST_IP 被替换，`$devportal_connection_upgrade`/`$scheme`/`$host` 等全部保留）。lead 独立复跑确认。

   > **执行期终形态（组 5/G3b 已执行，2026-12-18）**：矩阵九项全绿（子代理回执 + lead 独立复跑双证）——无凭证 401、错凭证 401、正确凭证 200 且 body `fixture uri=/ host=8091.xuqinqin.men proto=http`、`X-Forwarded-Proto: https` 透传（body `proto=https`）、9999/garbage/3306 三 Host 均 404（先于认证、无 401）、路径与查询串不改写（`fixture uri=/a/b?x=1`）、PHP vhost 回归 diff 为空（500/404/404 与基线一致）、fixture 与诊断容器清理零残留；断言 7（502 链路排除）未触发（正向 200）。**R3 修正（夹具命令适配，lead 裁决追认）**：设计期夹具命令基于旧镜像实测；组 4 重建后 `docker-nginx:1.28.0` 烘焙了含精确 include 的 nginx.conf，裸 `docker run` 无 envsubst 机制 → nginx emerg 容器即死；夹具命令前置 `: > /etc/nginx/conf-runtime/devportal.conf`（空 include 合法）后一切按设计工作——规则全文与依据见 tasks.md 附录 R3。curl 全部经 R1 适配（`$DOCKER_HOST_IP` + `--noproxy '*'`）执行。
2. 重建并启动 nginx（镜像旧，必须 `--build`）：
   ```bash
   docker compose up -d --build nginx
   ```
3. 起一个白名单端口的假上游做本地正向验证（**1.72 修正 A4：宿主 8080–8099/6666/4224 已被语言/工具容器整段占用，`-p 8091:80` 必报 already allocated——夹具加入 node 容器网络命名空间**；前置：node 容器需在运行；若 8091 已被真实 dev server 占用则直接用真实服务做正向验证）：
   ```bash
   docker compose up -d node   # 若未运行
   docker run -d --rm --name devportal-fixture --network container:node --entrypoint sh docker-nginx:1.28.0 -c \
     'printf "server { listen 8091; default_type text/plain; location / { return 200 \"fixture uri=\$request_uri host=\$host proto=\$http_x_forwarded_proto\\\\n\"; } }\n" > /etc/nginx/conf.d/default.conf && exec nginx -g "daemon off;"'
   ```

**断言（逐条检查期望值）**
```bash
# 1) 语法与重启策略
docker exec nginx nginx -t                                          # 退出码 0
docker inspect nginx --format '{{.HostConfig.RestartPolicy.Name}}' # unless-stopped
# 2) envsubst 渲染结果：IP 字面量注入、运行时变量未被替换
IP=$(sed -n 's/^DOCKER_HOST_IP=//p' .env)
docker exec nginx grep -F "proxy_pass http://${IP}:" /etc/nginx/conf-runtime/devportal.conf
docker exec nginx grep -F 'server_name *.xuqinqin.men;' /etc/nginx/conf-runtime/devportal.conf
docker exec nginx grep -F 'proxy_http_version 1.1;' /etc/nginx/conf-runtime/devportal.conf
docker exec nginx grep -F 'proxy_set_header Upgrade $http_upgrade;' /etc/nginx/conf-runtime/devportal.conf
docker exec nginx grep -F 'proxy_set_header X-Forwarded-Proto $devportal_proto;' /etc/nginx/conf-runtime/devportal.conf
# 3) 认证与白名单矩阵（把 <密码> 换成实际密码）
curl -s -o /dev/null -w '%{http_code}\n' -H 'Host: 8091.xuqinqin.men' http://127.0.0.1/                               # 401
curl -s -o /dev/null -w '%{http_code}\n' -u remote:wrongpass -H 'Host: 8091.xuqinqin.men' http://127.0.0.1/          # 401
curl -s -w '\n%{http_code}\n' -u 'remote:<密码>' -H 'Host: 8091.xuqinqin.men' http://127.0.0.1/                       # body fixture uri=/ host=8091.xuqinqin.men proto=http + 200
curl -s -u 'remote:<密码>' -H 'Host: 8091.xuqinqin.men' -H 'X-Forwarded-Proto: https' http://127.0.0.1/ | grep -F 'proto=https'
for h in 9999.xuqinqin.men garbage.xuqinqin.men 3306.xuqinqin.men; do
  curl -s -o /dev/null -w "$h %{http_code}\n" -H "Host: $h" http://127.0.0.1/                                          # 三行均 404（无认证也不弹 401）
done
# 若正向 502：先排除容器→宿主链路（与既有 devProxy 同一条）
docker exec nginx curl -s -o /dev/null -w '%{http_code}\n' "http://${IP}:8091/"                                        # 期望 200
# 4) 路径与查询串不改写（fixture 回显 $request_uri）
curl -s -u 'remote:<密码>' -H 'Host: 8091.xuqinqin.men' 'http://127.0.0.1/a/b?x=1' | grep -F 'fixture uri=/a/b?x=1'
# 5) PHP vhost 回归（与基线 diff 为空）
for h in www.web.localhost www.child.localhost www.resource.localhost; do
  curl -s -o /dev/null -w "$h %{http_code}\n" -H "Host: $h" http://127.0.0.1/
done > /tmp/php-vhost-after.txt
diff /tmp/php-vhost-before.txt /tmp/php-vhost-after.txt             # 无输出且退出码 0
# 6) 清理 fixture
docker rm -f devportal-fixture
```

### G4 宿主 CF 人工操作

**动作（用户手动，CF Zero Trust 面板）**
1. Networks → Tunnels → 隧道 `76778e82` → Public Hostname → Add：Subdomain `*` + Domain `xuqinqin.men` → Service `http://localhost:80`；Path 留空；不创建 Access application。
2. 确认既有精确规则（company-dsh / company-dbx / company-arch-ssh）仍在且未被修改；确认 `*.xuqinqin.men` 的 CNAME → `<tunnel-id>.cfargotunnel.com`（橙色云）存在（不存在则补建，CF 可能自动建）。

> **执行期终形态（组 6/G4 已执行，2026-12-18）**：用户在 CF 面板保存通配 Public Hostname（Subdomain `*` + Domain `xuqinqin.men` → Service `http://localhost:80`，Path 留空、未套 Access）；lead 外部断言全过——`https://8091.xuqinqin.men/` = 401（通配 DNS+隧道+nginx+Basic Auth 全链路通）、`https://9999.xuqinqin.men/` = 404（白名单外先于认证）、company-dsh=200 / company-dbx=302 / company-arch-ssh=302 与改动前基线一致、证书 SAN 含 `DNS:*.xuqinqin.men` 与 `DNS:xuqinqin.men`、8091 DNS 解析非空（dsh 侧经 mihomo fake-IP，端到端请求已实证穿透 CF 边缘）。改动前基线记录：company-dsh=200 / company-dbx=302 / company-arch-ssh=302 / 8091=000 / 9999=000。
3. 确认 nginx 容器已常驻运行（G3 已 `up -d`，D1）。

**断言（在外部网络/手机 4G 执行；`<密码>` 为实际密码）**
```bash
dig +short 8091.xuqinqin.men | head -1                               # 非空（返回 Cloudflare 代理 IP）
curl -sI https://8091.xuqinqin.men/ | head -1                        # HTTP/2 401（路由与 Basic Auth 到达）
curl -sI -u 'remote:<密码>' https://8091.xuqinqin.men/ | head -1     # 200（或应用自身首屏状态码，非 401/502/404）
curl -sI https://9999.xuqinqin.men/ | head -1                        # 404
curl -sI https://company-dsh.xuqinqin.men/ | head -1                 # 与改动前基线一致（精确规则未被通配影响）
echo | openssl s_client -servername 8091.xuqinqin.men -connect 8091.xuqinqin.men:443 2>/dev/null \
  | openssl x509 -noout -text | grep -A1 'Subject Alternative Name'  # SAN 含 DNS:*.xuqinqin.men
```

### G5 远程验收回归

**动作与断言（手机 4G / 外部网络浏览器）**
1. `https://8091.xuqinqin.men/`：弹出 Basic Auth（realm `devportal`）→ 输入 `remote` + 密码 → OPC console dev 页面打开。
   - 断言：DevTools → Application → Cookies 存在该 origin（`8091.xuqinqin.men`）的 HttpOnly 会话 Cookie；Network 中 `/api/...` 请求与页面同源（`https://8091.xuqinqin.men/api/...`）且状态成功。
   - HMR 断言：改一处源码保存 → DevTools Network → WS 存在 `wss://8091.xuqinqin.men/...` 连接，状态 101，且无需刷新页面即出现 HMR 更新（若 WS 101 失败或 403，记入待决问题 Q1 排查应用侧 Host 校验）。
2. `https://8081.xuqinqin.men/`：同流程（Basic Auth → 登录 → 一条业务数据流）。
3. 反例远程复验：`https://9999.xuqinqin.men/` → 404 且不弹 Basic Auth；`https://garbage.xuqinqin.men/` → 404；`https://3306.xuqinqin.men/` → 404。
4. 回归：`company-dsh.xuqinqin.men`（PIN 流程 + dsh GUI 流式响应）、`company-dbx.xuqinqin.men`、`company-arch-ssh` 行为均与改动前一致（与 G4 记录的状态/页面比对）。
5. 凭证轮换冒烟（可选但推荐）：重跑 ③ 3.3 生成新密码 → `docker compose restart nginx` → 旧密码 401、新密码 200。
6. 常驻复验：`docker restart nginx` → 等待 2s 后 `curl -sI https://8091.xuqinqin.men/ | head -1` 重新得到 401/200（envsubst 随启动重跑、配置未被旧状态污染）。

**执行期终形态（2026-12-18 组 7 收口）**：7.1 用户真机回执通过（8091 Basic Auth `remote` → 登录 → 数据流；DevTools cookie/同源 `/api`/HMR WS 项由用户验收，未报失败项）。7.2 改判 N/A（R4：用户确认生产形态也是前后端分开部署；等效证据：公网 8081 无凭证 401 / 带 `remote` 凭证 `/ping` 200）。7.3 lead 实测：9999/garbage/3306 均 404 且无 `WWW-Authenticate`；company-dsh=200（title `DSH Pocket · 访问验证`）、company-dbx=302、company-arch-ssh=302 与基线一致；凭证轮换冒烟旧 401/新 200 且恢复后原密码 200/临时密码 401（htpasswd 保持 1 行、600、被 `.gitignore` 忽略）；`docker restart nginx` 后 2s 无凭证 401/带凭证 200。

## ⑥ 设计假设与未决项

**设计假设**
- A1 CF 面板由用户手动操作（tunnel 为 remote-managed，本机无 ingress 配置文件，`compose/tools.yml:247-250`）；本轮不做 CF API 自动化。
- A2 各机 `.env` 的 `DOCKER_HOST_IP` 从 nginx 容器（backend bridge）可达（既有 `extra_hosts` 已依赖同一事实，`compose/services.yml:163-164`）。
- A3 待验证的 dev server 绑定 `0.0.0.0`，且其宿主发布端口等于子域首标签（`8091 → 8091`）；console/portal 的 `HOST=0.0.0.0` 由 explore 假设清单沿用。
- A4 `NGINX_VERSION=1.28.0` 的 envsubst 机制（`/usr/bin/envsubst`、`/docker-entrypoint.d/20-envsubst-on-templates.sh`）保持可用；若未来升级基础镜像，需复验脚本默认目录/环境变量名不变。
- A5 本地现有 `docker-nginx:1.28.0` 为旧构建（镜像内配置与仓内 `nginx.conf` 不一致），实现必须带 `--build`（G3 已列）。
- A6 默认用户名 `remote`（decisions 归入假设），密码由用户自定且仅存于宿主 gitignore 文件。
- A7 CF Universal SSL 覆盖 `*.xuqinqin.men`、通配 public hostname 可用、`*` CNAME 存在或可自动创建（G4 实测确认）。
- A8 cloudflared 为 host 网络（`compose/tools.yml:256-257`），`http://localhost:80` 命中宿主发布 nginx 80；CF 精确 ingress 优先于通配（G4/G5 验证）。
- A9 既有 PHP vhost 的 `server_name` 精确（`site-enabled/*.conf:5`），与 `*.xuqinqin.men` 不冲突；`site-enabled/` 本机不入库（`.gitignore:22`），本变更不触碰。
- A10 htpasswd 不入库；compose 长语法使其缺失时失败（DD8），README 与任务顺序已写；fresh clone 需先执行 G2 再 `up`。
- A11 镜像 worker 用户 `docker` 的 uid=`HOST_UID`（`.env:16`、`Dockerfile:18-20`）；凭证文件属主为宿主用户且 umask 077 时可读（若宿主 uid 与 `HOST_UID` 不一致需放宽为 644，属运维事项，README 备注）。
- A12 `openspec/` 当前未被 git 跟踪（`git status` 显示 `?? openspec/`）；`specs/devportal/spec.md` 由落档阶段生成，不在本蓝图任务内。
- A13 模板内注释不会影响 envsubst 输出语义（envsubst 对注释中的占位也会替换，注释不写占位符以免困惑）。

**未决项**：见下节「待决问题」（Q1–Q4）。

---

## 待决问题

### Q1 Vite/Nuxt dev server 的 Host 校验（可能 403）
- **问题**：远程访问时上游收到的 `Host` 为 `8091.xuqinqin.men`，Vite 6 / Nuxt dev 默认 `allowedHosts` 可能拒绝非 localhost/IP 的 Host，返回 403「Blocked request」；该配置属应用仓，不在本仓。
- **选项**：a) 本次只做接入，G5 实测若 403 则在应用仓另立变更配置 `server.allowedHosts`；b) 在 devportal 模板改写 `Host` 为 `localhost:<port>`（会让应用生成绝对链接/重定向与浏览器 origin 不一致，且破坏依赖 Host 的 cookie/CSRF 行为）。
- **推荐**：a（不改上游 Host，保持同源语义完整）。
- **影响面**：G5 远程验收、console/portal 应用配置、排障成本；不影响 nginx 配置本身。

### Q2 CF 通配 public hostname 与精确 ingress 共存 / Universal SSL / 通配 CNAME 的实操结果
- **问题**：explore 已列风险——文档与社区实践支持，但 CF 面板实操需验证：通配规则是否与 3 条精确规则共存、`*` CNAME 是否自动创建、Universal SSL 是否立即覆盖新子域。
- **选项**：a) 按 G4 面板操作并执行断言，失败时再调整规则；b) 放弃通配，回到逐端口精确规则或 SSH 隧道兜底（company-arch-ssh）。
- **推荐**：a（与 explore/decisions 的收敛一致，G4 提供可证伪断言）。
- **影响面**：G4/G5 流程、远程可用性；不改代码。

### Q3 htpasswd 缺失时是否接受「整栈/nginx 启动即失败」
- **问题**：`create_host_path: false`（DD8）让缺失 `devportal.htpasswd` 时 nginx 容器创建直接失败（若用户 `docker compose up -d` 全栈，整体会报错），换取不静默生成目录。
- **选项**：a) 保持 fail-fast（长语法）+ 仓根 README 快速开始加一行凭证前置（1.72 修正 A5 补齐的最小代价路径，已并入 ①#9）；b) 改短语法容错，缺失时由 Docker 建目录、nginx 请求 500，生成凭证前需手动清目录。
- **推荐**：a（错误显性化，符合修改原则「不隐蔽故障」；fresh clone 按根 README 提示两步启动）。
- **影响面**：首次启动体验、README/任务顺序、compose 文件可读性（长语法比短语法多 5 行）。

### Q4 是否追加限速/额外防护
- **问题**：公网只靠 Basic Auth + 端口白名单 + 404，无速率限制/无 CF Access。
- **选项**：a) 按本次收敛保持 Basic Auth + 白名单（不重开 decisions）；b) 在 devportal 模板追加 `limit_req_zone`/`limit_req` 或 CF WAF 规则。
- **推荐**：a（本次最小改动；白名单内端口有限且 TLS 由 CF 承担；若后续有实际暴力破解迹象再立变更）。
- **影响面**：安全边界、模板复杂度、性能与告警需求。

---

*产物结束。本蓝图未改动任何项目文件，也未写入/修改 `openspec/`。*

---

## 附：阶段 1.72 方案质疑（结论与处置）

- 产物：`/tmp/spec-flow/add-devportal/challenge.md`（本附录为入库权威摘要；challenge.md 本体不入库）
- 路由：challenge=zai-coding-cn/glm-5.4（回执首行 ROUTE-ACK model=glm-5.4，无回退）
- 档位：L2（同 1.7 全深度；无降档）
- 覆盖：① 触达面 8/8 + ③ 接口形状 4 项 + ④ 决策 11 项 = 23/23
- 攻击点：10 条（翻案级 0 / 修正级 5 / 记录级 5）
- 关键证据：A1 临时容器复现代理层/上游双层 Basic 互斥（401 矩阵 + `Authorization` 头透传泄漏检查）；A2 `compose/languages.yml:118-120`（6666 management 含 `/shutdown`）；A3 旧镜像不带 `--build` 实测无凭证 200 落缺省 vhost（对照精确 include 时 `nginx -t` 失败）；A4 `-p 8091:80` 实测 `port is already allocated`（备选端口全占用），`--network container:node` 修法已实测；A5 仓根 `README.md:15` 快速开始含 nginx 首启
- 结论：**部分修正**（主干幸存；γ 路径——保留 Basic Auth 架构，按 A1–A5 局部修正）
- 处置：修正级 A1（模板去 15672 + `proxy_set_header Authorization ""` + README/spec 写边界）、A2（默认白名单去 6666）、A3（include 改精确路径 fail-closed）、A4（G3 夹具改 `--network container:node`）、A5（触达面+仓根 README 一行）——**已由主会话并入本蓝图正文（标注「1.72 修正」）**；记录级 A6（workstation 项目 18xxx 五位宿主端口形态超出默认白名单，反例成立）、A7（`--build` 因 Dockerfile COPY 顺序重跑 apt，国内网络下可能卡构建）、A8（凭证命令明文密码进 shell history——README 建议改交互式输入）、A9（`.gitignore` 仅忽略精确文件名，swap/备份文件可入）、A10（`X-Real-IP` 在本拓扑恒为桥接网关）留作落档风险条目
- 未触发、降档依据：无（未降档；翻案级 0，无需上浮裁决；15672/Bearer 类上游是否属需求范围 → 并入落档分歧点提问确认，若需要则按 β（CF Access 替代 Basic Auth）另立变更重开 D2）

## 附：阶段 1.75 界面演示（判定与确认）

1.75 未触发：C1 不成立——本变更触达面为 nginx conf 模板 / `compose/services.yml` / Dockerfile / README / `.gitignore`，纯配置与文档改动（命中排除表首行「纯后端 / CLI / 数据迁移 / 配置 / 脚本」），无任何页面、组件、弹窗、仪表盘或视觉改版产出。
