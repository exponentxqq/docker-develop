# DeepSeek Harness (dsh) 工具容器
# 官方要求 Node ^22.19.0 || >=24.0.0（24.0/24.1 有已知静默退出回归，故取 >=24.2）
ARG NODE_VERSION=24.21.0
FROM node:${NODE_VERSION}-slim

# python3/make/g++: node-pty 等原生模块编译
# procps: 提供 pkill，供 bin/ 包装脚本的清理逻辑使用
# openssh-client: git ssh remote（codeup 等）fetch/push 所需；密钥经 compose 只读挂载，不进镜像
# deb.debian.org 直连在 TUN 环境下不稳定（实测可 <250KB/s 且中途挂起），换清华镜像
RUN sed -i 's|deb\.debian\.org|mirrors.tuna.tsinghua.edu.cn|g' /etc/apt/sources.list.d/debian.sources && \
  apt-get update && \
  apt-get install -y --no-install-recommends \
  curl wget ca-certificates git python3 make g++ procps openssh-client \
  chromium chromium-sandbox fonts-noto-cjk \
  && rm -rf /var/lib/apt/lists/*

# docker CLI + buildx/compose 插件（静态二进制，pin 版本与宿主对齐；dsh 会话经 socket 操作宿主 daemon）
# buildx：会话内 docker compose build 走 BuildKit（无插件时 compose 回退内嵌 classic builder，
# 不支持 COPY --chmod 等 BuildKit 语法）；默认 builder 为 docker driver，复用宿主 daemon 内建
# BuildKit，与宿主构建共享层缓存。docker buildx version 兼作装完自校验（失败破层缓存重试）。
# 三件均构建期网络获取（不依赖 build context 预下载，干净 checkout 即可复现）：
#   - docker CLI tgz：RUN 沙箱走国内镜像（清华 docker-ce，与 apt 层同源直连；官方
#     download.docker.com 在 TUN 网关下 daemon 侧 ADD 实测 28 分钟零进展，RUN 沙箱
#     直连国外 CDN 亦被 504/RST，均不可用）
#   - compose/buildx：RUN 沙箱分片并发直连官方 release（github 302 至 release-assets
#     签名 URL，-L 跟随）。TUN/Rule 下该链路交 mihomo 节点，单流仅 ~150-200KB/s
#     （与 daemon 侧 ADD 同速，118MB 需 10 分钟级）；16 路分片叠加出口带宽后约
#     1 分钟拉完。RUN --network=host 可走宿主 loopback 代理绕开单流限制，但 docker
#     driver 的 BuildKit 不授权 network.host entitlement；若直连再被阻断（早前 TUN
#     状态下 504/RST），可临时改回 ADD 慢路径（git 历史）或 dl() 内 -x 挂代理/
#     gh-proxy.com 中继——sha256 字面量校验兜底中继内容完整性
# sha256 以字面量 pin 内容哈希：compose 有官方 release 附件核对一致（40343e21…），
# docker/buildx 官方无 checksum 附件（404），值取首次官方源下载时的本地计算结果
# ——与 gh 层 --checksum 的 pin 模型一致，防供应链漂移。
ARG DOCKER_CLI_VERSION=29.9.0
ARG DOCKER_COMPOSE_VERSION=v5.6.0
ARG DOCKER_BUILDX_VERSION=v0.38.0
# docker CLI 静态包镜像源（官方 https://download.docker.com 的国内镜像站；--build-arg 可覆盖）
ARG DOCKER_STATIC_MIRROR=https://mirrors.tuna.tsinghua.edu.cn/docker-ce
RUN mkdir -p /tmp/docker-dist && \
    curl -fSL --retry 3 --connect-timeout 15 \
      ${DOCKER_STATIC_MIRROR}/linux/static/stable/x86_64/docker-${DOCKER_CLI_VERSION}.tgz \
      -o /tmp/docker-dist/docker-${DOCKER_CLI_VERSION}.tgz && \
    echo "33e1ab8b63d14bca449f7a3d30d7f6aa669daa544e60a86b17fec87f61afe2b4  /tmp/docker-dist/docker-${DOCKER_CLI_VERSION}.tgz" | sha256sum -c - && \
    tar -xz -f /tmp/docker-dist/docker-${DOCKER_CLI_VERSION}.tgz -C /usr/local/bin --strip-components=1 docker/docker && \
    rm -f /tmp/docker-dist/docker-${DOCKER_CLI_VERSION}.tgz && \
    docker --version
# dl：16 路分片并发下载（github release 302 至 release-assets 签名 URL，-L 跟随；
# 分片缺失/断流由末尾 sha256 字面量校验兜底——失败即破层缓存，下次构建自动重试）
RUN set -eu; \
    dl() { url="$1"; out="$2"; size="$(curl -sIL --connect-timeout 15 "$url" | tr -d '\r' | awk 'tolower($1)=="content-length:"{s=$2} END{print s}')"; \
      if [ -z "$size" ] || [ "$size" -le 0 ]; then echo "no content-length: $url" >&2; return 1; fi; \
      n=16; chunk=$(((size + n - 1) / n)); i=0; \
      while [ $i -lt $n ]; do start=$((i * chunk)); end=$((start + chunk - 1)); \
        if [ $end -ge $size ]; then end=$((size - 1)); fi; \
        if [ $start -le $end ]; then \
          curl -fSL --retry 3 --connect-timeout 15 -r ${start}-${end} -o ${out}.part${i} "$url" & \
        fi; i=$((i + 1)); done; \
      wait; i=0; \
      while [ $i -lt $n ]; do if [ -f ${out}.part${i} ]; then cat ${out}.part${i} >> ${out}; fi; i=$((i + 1)); done; \
      rm -f ${out}.part*; }; \
    dl "https://github.com/docker/compose/releases/download/${DOCKER_COMPOSE_VERSION}/docker-compose-linux-x86_64" \
       /tmp/docker-dist/docker-compose-linux-x86_64 && \
    dl "https://github.com/docker/buildx/releases/download/${DOCKER_BUILDX_VERSION}/buildx-${DOCKER_BUILDX_VERSION}.linux-amd64" \
       /tmp/docker-dist/buildx-${DOCKER_BUILDX_VERSION}.linux-amd64 && \
    echo "40343e21ca777173e69cff5dbafeb37c6f81f3b0d57d9e597f036e95eb63e76a  /tmp/docker-dist/docker-compose-linux-x86_64" | sha256sum -c - && \
    echo "4fe4cc38adf48169132749b6ca22a990928db0118e3407584ee553723115d287  /tmp/docker-dist/buildx-${DOCKER_BUILDX_VERSION}.linux-amd64" | sha256sum -c - && \
    mkdir -p /usr/local/lib/docker/cli-plugins && \
    mv /tmp/docker-dist/docker-compose-linux-x86_64 /usr/local/lib/docker/cli-plugins/docker-compose && \
    mv /tmp/docker-dist/buildx-${DOCKER_BUILDX_VERSION}.linux-amd64 /usr/local/lib/docker/cli-plugins/docker-buildx && \
    chmod +x /usr/local/lib/docker/cli-plugins/docker-compose /usr/local/lib/docker/cli-plugins/docker-buildx && \
    rm -rf /tmp/docker-dist && \
    docker --version && docker compose version && docker buildx version

# dsh 会话专用 java 包装（/usr/local/bin 已在 PATH，无需 entrypoint 改动）：
# 转发 java 容器。宿主侧刻意不提供 bin/java——nvim jdtls 的 JDK home 推导
# （command -v java）与 conform 的 google-java-format 都依赖宿主 PATH 的裸 java。
COPY --chmod=755 java-wrapper /usr/local/bin/java

ARG HOST_UID HOST_GID HOST_USER
# node 官方镜像预置 UID 1000 的 node 用户，与宿主 UID 冲突，先移除（与 languages/node 一致）
RUN userdel -r node 2>/dev/null || true; \
  groupadd -g ${HOST_GID} docker && \
  useradd -m -u ${HOST_UID} -g ${HOST_GID} -s /bin/bash docker

# 全局安装需要写 /usr/local，必须在切换用户前以 root 执行
ARG DSH_VERSION=latest
ARG PNPM_VERSION=10
# npm 源默认走 npmmirror（国内 CDN；@deepseek-ai 家族全量同步、tarball
# integrity 与官方一致）。dsh 全家桶含 100MB 级 libreoffice 平台二进制，
# TUN 直连官方源不稳（实测可挂起 30 分钟以上）；需要官方源时以
# --build-arg NPM_REGISTRY=https://registry.npmjs.org 覆盖。
ARG NPM_REGISTRY=https://registry.npmmirror.com
# openspec: spec 驱动开发 CLI（agent/skills 中的 openspec-* skill 依赖）
# @dbx-app/mcp-server: dbx MCP server（dsh-mcp-client 经 npx 启动，预装免下载）
# codebase-memory-mcp: 不在镜像内安装，二进制来自宿主 npm 全局包目录（compose 只读挂载到 /usr/local/lib/cbm-host）
# browser-use 与 chrome-devtools MCP 是 profile 级插件，必须装进 profile 才会被加载——DSH 组合
# 按 profile 目录解析插件行，不会回溯本镜像的全局 node_modules（全局安装对 profile 无效）。
# 其版本须与 DSH_VERSION 同步，见 dotfiles/dsh/README.md 的「升级注意」清单。
ARG OPENSPEC_VERSION=latest
ARG DBX_MCP_VERSION=latest
# 回归护栏：npm 对 optionalDependencies 偶发静默跳过（拉取瞬时失败不报错、install 仍 exit 0，
# 当前运行容器即因此缺原生包——mcp-server 启动即退，dsh 侧报 server is disconnected）。
# npm 11 全局安装不提升（hoist）optional 依赖，原生包位于包内嵌套路径。装完校验其落盘；
# 并入同一 RUN 以便失败时破掉本层缓存、下次构建自动重试安装
# （镜像与上方 docker CLI 同为 x86_64 专用，平台写死）。
RUN npm_config_registry="$NPM_REGISTRY" npm install -g pnpm@${PNPM_VERSION} @deepseek-ai/dsh@${DSH_VERSION} \
  @fission-ai/openspec@${OPENSPEC_VERSION} @dbx-app/mcp-server@${DBX_MCP_VERSION} && \
  dsh --version && openspec --version && \
  test -f /usr/local/lib/node_modules/@dbx-app/mcp-server/node_modules/@dbx-app/mcp-linux-x64-gnu/bin/dbx-mcp

# codebase-memory-mcp：软链指向运行时挂载的宿主包目录（直指静态二进制，不经 npm wrapper、不依赖系统 node）
RUN ln -s /usr/local/lib/cbm-host/bin/codebase-memory-mcp /usr/local/bin/codebase-memory-mcp

# ~/.cache 预建为 docker 属主：compose bind mount 的目标父目录若缺失，
# docker 会以 root 自动创建，导致容器内 git hook（codebase-reindex 写日志/pending）无权写入
RUN install -d -o docker -g docker /home/docker/.cache

USER docker
WORKDIR /home/docker

ENV HOME=/home/docker

COPY --chown=docker:docker entrypoint.sh /home/docker/entrypoint.sh
COPY --chown=docker:docker entrypoint.d/ /home/docker/entrypoint.d/
RUN chmod +x /home/docker/entrypoint.sh /home/docker/entrypoint.d/*.sh

# 容器唯一对外口：dsh-pocket 代理（本机/局域网/公网入口统一由此进出，含 PIN 认证）
# dsh web 自身固定监听 127.0.0.1:3080（官方安全限制），不经此口暴露
EXPOSE 3081

# gh CLI（GitHub CLI，静态二进制，pin 版本；置于文件末尾以保留前序层缓存，升级仅重建本层）：
# 会话内 GitHub 操作（issue/PR/GraphQL）命令行化；宿主侧经仓库 bin/gh 包装转发本容器。
# 认证配置经 GH_CONFIG_DIR 落持久挂载区 ~/.dsh（宿主 /data/dsh），容器重建 token 不丢。
# ENV 而非 entrypoint 注入：docker exec 不经 entrypoint，exec 进程须同样拿到该路径
ARG GH_VERSION=2.103.3
# ADD <url> 的下载由 BuildKit frontend 在 daemon 进程内执行（宿主网络栈），不经 RUN
# 沙箱——本机 RUN 沙箱直连 releases CDN 被 TUN 网关 504、宿主代理端口又仅对特定网段
# 开放（沙箱访问被 RST），daemon 侧下载是唯一可行路径；--checksum 固定内容哈希，
# 与 ARG 版本号共同 pin 住供应链
ADD --checksum=sha256:4c806978ffce1cec70853302a56d70ac6da4f19bae7adca4e1a8ab00633dd91d \
      "https://github.com/cli/cli/releases/download/v${GH_VERSION}/gh_${GH_VERSION}_linux_amd64.tar.gz" \
      /tmp/gh-dist/
# ADD 对 URL 形式的 .tar.gz 不做自动解压（保持原文件），故 RUN 内显式解包、仅取 bin/gh
# ADD 下载物为 root:0600，本段位于 USER docker 之后，须临时切 root 安装再切回
USER root
RUN tar -xz -f /tmp/gh-dist/gh_${GH_VERSION}_linux_amd64.tar.gz \
      -C /usr/local/bin --strip-components=2 "gh_${GH_VERSION}_linux_amd64/bin/gh" && \
    rm -rf /tmp/gh-dist && gh --version
USER docker
ENV GH_CONFIG_DIR=/home/docker/.dsh/gh

ENTRYPOINT ["/home/docker/entrypoint.sh"]
# CMD 必须用绝对路径：entrypoint 末尾把包装脚本目录前置进 PATH 后，裸名 `dsh` 会解析到
# <项目>/docker/bin/dsh 包装脚本——PID1 变成 bash 包装、经 docker exec 回到本容器重建进程树，
# 而 docker exec 不继承 entrypoint 环境（PATH 注入失效），包装脚本也不转发 SIGTERM
# （docker stop 等 10s 后被 SIGKILL）。绝对路径直指容器内真 dsh，环境随进程正常继承。
CMD ["/usr/local/bin/dsh", "web", "--no-open"]
