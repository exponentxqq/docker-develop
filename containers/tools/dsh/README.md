# DeepSeek Harness (dsh)

DeepSeek 官方开源 agent harness（开发预览版），基于 Cordis「一切皆插件」架构，提供 Web UI 与 headless CLI。
内置 dsh-pocket 插件：统一承载本机/局域网/公网三类入口（PIN 认证 + Host 改写，过 dsh 的 /api 信任栅栏）。

## 镜像

- **基础镜像**: `node:24.21.0-slim`
- **构建产物**: `docker-dsh:0.2.0-rc.2`
- **安装方式**: npm 全局安装 `@deepseek-ai/dsh` + `pnpm`
- **docker 能力**: docker CLI、compose/buildx 插件、`~/.docker` 配置（只读，`DOCKER_CONFIG` 指向）与 `~/.docker/buildx` 状态（读写）均挂载宿主同一份，版本与配置随宿主自动对齐，经宿主 socket 操作 daemon
- **gh CLI**: GitHub 命令行（静态二进制，版本由 `DSH_GH_VERSION` 控制，置于 Dockerfile 末尾以保留前序层缓存）；认证配置经 `GH_CONFIG_DIR` 落 `/data/dsh/gh`，容器重建 token 不丢；宿主侧 `docker/bin/gh` 包装转发本容器

## 端口布局（容器内）

| 端口 | 进程            | 说明                                                               |
| ---- | --------------- | ------------------------------------------------------------------ |
| 3080 | dsh web         | 官方安全限制：固定监听 `127.0.0.1`，拒绝绑定 0.0.0.0，不对外       |
| 3081 | dsh-pocket 代理 | **容器唯一对外口**：改写 Host/Origin 过 `/api` 信任栅栏 + PIN 认证 |

## 访问链路

```
本机:     浏览器 → 宿主 127.0.0.1:3081 ┐
局域网:   手机/台式机 → 宿主 <DSH_POCKET_LAN_IP>:3081 ├→ dsh-pocket 代理(3081, PIN) → dsh(3080)
公网:     手机 → CF 边缘(HTTPS) → cloudflared 命名隧道 → 127.0.0.1:3081 ┘
```

- 三类入口统一走 dsh-pocket 代理：PIN 认证后自动完成 dsh 会话建立，无需手动贴 token
- 首次访问各地址需过一次 PIN：本机/局域网用 LAN PIN（`/data/dsh/dsh-pocket/token-lan`），
  公网用公网 PIN（`/data/dsh/dsh-pocket/token`，或用 `DSH_POCKET_PIN` 预置的固定值）
- 局域网直连依赖 `lanIpOverride`：容器内探测到的是 Docker bridge 网段（172.x，手机不可达），
  必须指向宿主物理网卡 IP 才能生成正确的局域网链接（由 `DSH_POCKET_LAN_IP` 在启动时同步写入）
- 公网链路：手机浏览器开 `https://<DSH_POCKET_TUNNEL_HOSTNAME>` 输公网 PIN

## 配置说明

| 变量                         | 默认值                     | 说明                                                                                                                      |
| ---------------------------- | -------------------------- | ------------------------------------------------------------------------------------------------------------------------- |
| `DSH_VERSION`                | `0.2.0-rc.2`               | dsh npm 包版本                                                                                                            |
| `DSH_NODE_VERSION`           | `24.21.0`                  | Node 基础镜像版本（官方要求 ^22.19 或 >=24.2）                                                                            |
| `DSH_GH_VERSION`             | `2.103.3`                  | 容器内 gh CLI 版本（GitHub 命令行；认证配置经 `GH_CONFIG_DIR` 落 `/data/dsh/gh` 持久）                                   |
| `DOCKER_GID`                 | 宿主 docker 组 gid         | socket 属组（`stat -c %g /var/run/docker.sock` 查看）；compose `group_add` 依据                                           |
| `DSH_HOST_DATA_PATH`         | `/data/dsh`                | 持久化数据（credentials、会话、dsh-pocket 设置/PIN/cloudflared）                                                          |
| `DSH_HOST_PROFILES_PATH`     | dotfiles 的 `dsh/profiles` | profile 目录（git 管理，挂载须位于 `DSH_HOST_DATA_PATH` 之后）                                                            |
| `SKCTL_STORE_PATH`           | skctl 存储                 | agent skills（只读挂载到 `~/.agents/skills`）                                                                             |
| `DSH_MEM_LIMIT`              | `4g`                       | 内存上限                                                                                                                  |
| `DSH_POCKET_TUNNEL_TOKEN`    | 空                         | Cloudflare 命名隧道 Token（仅 settings.json 不存在时写入）                                                                |
| `DSH_POCKET_TUNNEL_HOSTNAME` | 空                         | 公网固定域名（如 `home-dsh.example.com`）                                                                                 |
| `DSH_POCKET_PROXY_PORT`      | `3081`                     | dsh-pocket 代理端口（须与 CF Service 端口、LAN_PORT 一致）                                                                |
| `DSH_POCKET_LAN_IP`          | 空                         | 宿主局域网 IP（写 lanIpOverride；**每次启动同步**，IP 变化改此行重建）                                                    |
| `DSH_POCKET_LAN_PORT`        | `3081`                     | 局域网直连宿主端口（须与 PROXY_PORT 一致）                                                                                |
| `DSH_POCKET_PIN`             | 空                         | 固定公网 PIN（仅首次预置；**恰好 8 位**英文字母或数字）                                                                   |
| `DSH_POCKET_TUNNEL_AUTO`     | `true`                     | 启动默认开启公网访问（写 `tunnel-auto.json` 标记，插件自动恢复隧道）；手动关闭仅维持到下次容器重启，设 `false` 恢复旧行为 |

## 数据与挂载

| 宿主路径                          | 容器路径                      | 说明                                                      |
| --------------------------------- | ----------------------------- | --------------------------------------------------------- |
| `/data/dsh`                       | `/home/docker/.dsh`           | credentials、会话、dsh-pocket（settings/PIN/cloudflared） |
| `~/develop/dotfiles/dsh/profiles` | `/home/docker/.dsh/profiles`  | profile 定义 + 插件（git 管理 node_modules 忽略）         |
| `${HOST_PROJECT_PATH}`            | 同路径                        | 项目工作区（Web UI 目录选择器）                           |
| `${SKCTL_STORE_PATH}/skills`      | `/home/docker/.agents/skills` | agent skills（只读）                                      |
| `${HOST_HOME}/.gitconfig`         | `/home/docker/.gitconfig`     | git 身份与宿主同源（只读）                                |
| `${HOST_HOME}/.local/share/pnpm/store` | 同路径（identity）      | pnpm store 三端共享（宿主包装 / node 容器 / dsh 容器）    |
| `${HOST_HOME}/.secrets`           | `/home/xuqinqin/.secrets`（只读） | 密钥文件（run.sh 内 `docker compose` 解析 env_file 需要） |
| `/var/run/docker.sock`            | 同路径                        | 宿主 docker daemon（**等价宿主 root 权限**，见注意事项） |
| `/usr/bin/docker`                 | `/usr/local/bin/docker`        | 宿主 docker CLI（只读；版本随宿主，宿主升级后 `up -d --force-recreate` 刷新） |
| `/usr/lib/docker`                 | 同路径                        | compose/buildx 插件目录（只读；宿主升级即时可见） |
| `~/.docker`                       | 同路径                        | docker CLI 配置（只读；`DOCKER_CONFIG` 指向，宿主 `docker login` 即时可见） |
| `~/.docker/buildx`                | 同路径                        | buildx 客户端状态（读写；与宿主共享 builder 列表，沙箱可写由 commonRoots 授予） |

## 容器内 docker 与包装脚本

- dsh 容器经 `/var/run/docker.sock` 操作宿主 daemon：会话内 `docker` / `docker compose` 与宿主同域，`run.sh <服务> "<命令>"` 及 `docker/bin/` 包装脚本原样可用
- docker CLI、compose/buildx 插件、`~/.docker` 配置与 `~/.docker/buildx` 状态均为宿主同一份（compose 挂载 + `DOCKER_CONFIG=${HOST_HOME}/.docker`）：版本与配置随宿主自动对齐，宿主升级 docker 后**无需重建镜像**——插件/配置为目录挂载即时可见，`docker` CLI 为单文件挂载，宿主替换 inode 后执行 `docker compose up -d dsh --force-recreate` 刷新（秒级）
- buildx 状态与宿主共享：宿主 `docker buildx create` 的 builder 在会话内可用、`buildx history` 共享；`docker buildx use` 在任一侧执行都会切换共享的 `current`（`docker compose build` 的 builder 随之变化）。会话沙箱对 `~/.docker` 的可写性由 dotfiles profile 的 multi-root `commonRoots`（`/home/xuqinqin/.docker/buildx`）授予
- 配置目录只读：`docker login` / `docker context create` 等写配置的操作在宿主执行，容器内报 EROFS 属预期
- entrypoint 在完成自身初始化后把 `${HOST_PROJECT_PATH}/docker/bin` 前置进 `PATH`（dsh 进程及其全部子进程继承），会话内 `pnpm`/`npm`/`mysql`/`java` 等与宿主同构；刻意置于 profile 依赖恢复之后，恢复动作继续用容器内原生 pnpm
- node 族包装脚本（`pnpm`/`npm`/`yarn`）带 cwd 分流守卫：在 `/home/docker/.dsh`（仅 dsh 容器存在的 profile 数据目录）下改为本地执行容器内版本——该语境转投 node 容器会因 `run.sh` 的 cd 目录缺失而静默错位安装
- Java 走 `java` 容器：会话内 `java` 为镜像内置包装（`/usr/local/bin/java`，转发 `run.sh java`）、`bin/mvn`、`run.sh java './gradlew …'`（JDK 11/17/21，默认 17；版本自适应由 Gradle toolchains 完成）
- CMD 必须使用绝对路径 `/usr/local/bin/dsh`：否则 entrypoint 注入 PATH 后裸名 `dsh` 会命中 `bin/dsh` 包装脚本，造成 PID1 套娃、PATH 注入失效与 SIGTERM 不转发


## 新机器部署（固化流程）

前置：Cloudflare 侧域名 zone 已接入 CF，且已建命名隧道 + Published application
（Hostname `<DSH_POCKET_TUNNEL_HOSTNAME>` → Service `HTTP://127.0.0.1:3081`）。

```bash
# 1. dotfiles 就位（profiles 含插件声明 package.json + pnpm-lock.yaml）
git clone <dotfiles-repo> ~/develop/dotfiles

# 2. 配置 .env（HOST_* 对齐本机；填 DSH_POCKET_TUNNEL_TOKEN / HOSTNAME / LAN_IP，可选 PIN）
cp .env-example .env && vim .env

# 3. 构建并启动
docker compose build dsh && docker compose up -d dsh
```

entrypoint（瘦入口 + `entrypoint.d/` 按文件名序执行的步骤脚本）幂等完成：生成 dsh-pocket
`settings.json`（命名隧道模式）、预置固定 PIN、同步 `lanIpOverride`、按 lockfile 恢复 profile
依赖（node_modules）、拉起常驻共享浏览器（`:9222`，browser-use attach 模式，多会话共享同一
chromium 实例）、清理跨代际残留的 CBM daemon socket（connect 探活，只删无监听者的死
socket 三件套，避免重启后 codebase-memory MCP 因 daemon 拒启而断连）。cloudflared 二进制
在首次开启公网时自动下载（清华镜像优先，缓存于 `/data/dsh/dsh-pocket/bin/`）。

公网访问**启动默认开启**：entrypoint 预置 `tunnel-auto.json` 标记，插件启动自动拉起隧道，
容器/宿主重启后无需再手动开启。`/data/dsh/dsh-pocket/tunnel-auto.json` 记录启用状态。
Web UI（本机 `http://127.0.0.1:3081`）→ 设置 → 手机访问的手动关闭**仅维持到下次容器重启**；
要彻底禁止默认开启，设 `DSH_POCKET_TUNNEL_AUTO=false` 重建容器。

## 常见维护

```bash
# 局域网 IP 变化（DHCP）→ 更新 .env 后重建
vim .env  # DSH_POCKET_LAN_IP=新IP
docker compose up -d dsh --force-recreate
# 一劳永逸：在路由器给本机 MAC 绑定固定 IP

# 隧道 Token 轮换：CF 重建隧道 → 更新 .env → 删除旧 settings.json → 重建容器
vim .env  # DSH_POCKET_TUNNEL_TOKEN=<新 token>
rm /data/dsh/dsh-pocket/settings.json
docker compose up -d dsh --force-recreate

# 宿主升级 docker 后：插件与配置（目录挂载）已即时生效，仅 docker CLI（单文件挂载）需刷新容器
# 注意必须用 up -d（检测到配置变化即重建）而不是 docker restart / compose restart：
# restart 原样复用旧容器的镜像、挂载与环境变量，compose 里的任何变更都不会生效
docker compose up -d dsh --force-recreate
```

## CLI 用法

```bash
run.sh dsh "dsh --version"                 # 宿主侧进容器执行 dsh CLI（bin/dsh 包装脚本已删除）
dsh --profile headless "跑一下单元测试"     # 一次性任务
dsh plugin --profile web add <包名>        # 插件管理（写入 dotfiles 的 profile，记得提交）
```

## 升级与备份

```bash
vim .env  # 修改 DSH_VERSION
docker compose build dsh && docker compose up -d dsh
```

- dsh 处于 developer preview，升级前备份 `/data/dsh`（credentials、会话、dsh-pocket 配置）
- dotfiles profile 携带 dsh-pocket 的 pnpm patch（`dsh/profiles/web/patches/dsh-pocket@2.10.6.patch`）：
  上游 npm 2.10.6 在插件模式未注入 `home`，导致 `tunnel-auto.json` 自动恢复失效；
  patch 从当前上游 main 移植了 fallback（`internals.home ?? DSH_HOME ?? ~/.dsh`）。
  升级 dsh-pocket 后如官方版本已含该修复，删除 patch 并 `pnpm install` 更新 lockfile

## 注意事项

- dsh 是有文件读写与命令执行能力的 agent；三类入口均有 PIN 认证保护；**已接入宿主 docker socket（等价宿主 root 权限）**，请按同等敏感度对待会话访问权限
- 镜像本身不内置 docker：CLI / 插件 / 配置全部来自 compose 挂载，脱离 compose 单独 `docker run` 该镜像没有 docker 能力；布局假设为发行版包（`/usr/bin/docker` + `/usr/lib/docker/cli-plugins`），其他布局改 `compose/tools.yml` 中 dsh 服务的四条挂载
- 本机/局域网入口由宿主 `3081` 承载（家庭网络内可达；家宽 NAT 后公网不可达）；
  公网入口仅经 Cloudflare 隧道进出，宿主不开任何公网入站端口
- 容器内 CLI（`dsh --profile headless`）与常驻 Web 服务并存，各自独立会话
