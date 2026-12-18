# Proposal

## Why

远程（公司网/4G/手机真机）只能打开 company-dsh 的 DSH GUI，本机 docker 拓扑里启动的各 dev 服务（Nuxt dev、Spring 应用、管理台等）在远程浏览器中不可见——需要真机验证时只能人在电脑前。dsh-pocket 提供的公网入口是唯一通道，需要一个与之并行的「任意已发布端口」公网查看能力。

## What Changes

- 在现有 nginx 容器内建 devportal：`*.xuqinqin.men` 通配子域的一级数字标签映射为宿主发布端口（`https://8091.xuqinqin.men/` ≡ 宿主 8091），每端口一个独立 origin。
- CF 隧道 76778e82 加一条通配 public hostname（`*` → `http://localhost:80`，宿主人工面板操作；既有三条精确规则优先级更高、行为不变）。
- 官方 nginx 镜像的 envsubst 模板机制在容器启动时把 `DOCKER_HOST_IP` 注入为 `proxy_pass` 的 IP 字面量（bridge 网络下无需 resolver）。
- 端口白名单（默认 8080-8089/8090-8099/4224/9119）+ Basic Auth（htpasswd 宿主生成、gitignore）+ 未匹配标签 404（先于认证）；DB 段（3306/5432 等）与 management 端口（6666）永不可达。
- 透传语义：路径与查询串原样、Set-Cookie 原样穿过（同源 HttpOnly 会话成立）、WebSocket upgrade 透传（HMR 成立）、Authorization 置空（防代理凭证外泄；自带 Basic/Bearer 认证的上游不适用本能力，走 SSH 隧道）。
- nginx 服务转 `restart: unless-stopped` 常驻；模板未渲染时 nginx 拒绝启动（fail-closed）。
- 不新增容器、不新增 compose 服务、不新增 `.env` 变量。

## Capabilities

### New Capabilities

- `devportal`: 通配子域到宿主发布端口的受控反向代理能力——子域标签解析、端口白名单、外门认证、代理透传语义与失败关闭行为。

### Modified Capabilities

（无——本仓 openspec 首次接入，无既有能力。）

## Impact

- **代码/配置**（全部 docker 仓根仓）：`containers/services/nginx/Dockerfile`（+mkdir 一行）、`nginx.conf`（+include 一行）、`devportal.conf.template`（新建）、`compose/services.yml` nginx 服务（restart/environment/volumes 增量）、`.gitignore`、`containers/services/nginx/README.md`、仓根 `README.md`（快速开始加一行凭证前置）。
- **运行时**：nginx 容器需一次 `up -d --build` 重建（本地既有镜像为旧构建）；PHP vhost 行为不变（精确 server_name 优先）。
- **外部依赖**：CF Zero Trust 面板加通配 public hostname + `*` CNAME（宿主人工操作一次）；Universal SSL 一级子域证书覆盖（已实测 SAN 含 `*.xuqinqin.men`）。
- **边界**：自带 Authorization 认证的上游（RabbitMQ 管理 UI 等）不适用；非 HTTP/WS 的远程访问（MySQL 客户端等）继续走 SSH/dbx 既有能力。
