#!/bin/bash
set -e

# docker CLI 自检 · 0/N：CLI、compose/buildx 插件、~/.docker 配置与 buildx 状态均由 compose 从
# 宿主挂载（见 compose/tools.yml 的 dsh volumes 与 DOCKER_CONFIG），挂载源配错时会话内所有
# docker 命令都会失败。此处启动即给出可操作提示；刻意不中止 dsh web 启动——非 docker 类会话
# 仍可用，修正 compose 后 up -d --force-recreate 即可。全部通过时打印版本便于 docker logs dsh
# 核对。末尾必须显式 exit 0：主 entrypoint 处于 set -e，任何非零返回都会中止启动。

cfg="${DOCKER_CONFIG:-$HOME/.docker}"
ok=true

if ! docker --version >/dev/null 2>&1; then
  echo "WARN: 容器内无法执行 docker CLI——检查宿主 /usr/bin/docker 是否存在且可在容器内运行（容器内 ldd /usr/local/bin/docker；glibc 报错见 Dockerfile 注释），对应 compose/tools.yml 的 /usr/bin/docker 挂载" >&2
  ok=false
fi
if ! docker compose version >/dev/null 2>&1; then
  echo "WARN: docker compose 插件不可用——检查宿主 /usr/lib/docker/cli-plugins/docker-compose（compose/tools.yml 的 /usr/lib/docker 挂载）" >&2
  ok=false
fi
if ! docker buildx version >/dev/null 2>&1; then
  echo "WARN: docker buildx 插件不可用——检查宿主 /usr/lib/docker/cli-plugins/docker-buildx（compose/tools.yml 的 /usr/lib/docker 挂载）" >&2
  ok=false
fi
if ! docker context ls >/dev/null 2>&1; then
  echo "WARN: 无法读取 docker CLI 配置目录 $cfg——检查 compose/tools.yml 的 \${HOST_HOME}/.docker 挂载与 DOCKER_CONFIG（宿主 ls -l ~/.docker）" >&2
  ok=false
fi
if ! [ -w "$cfg/buildx" ]; then
  echo "WARN: buildx 状态目录不可写：$cfg/buildx——检查 compose/tools.yml 的 \${HOST_HOME}/.docker/buildx 子挂载是否为 rw；会话沙箱内的可写性另由 dotfiles profile 的 multi-root commonRoots 授予" >&2
  ok=false
fi

if $ok; then
  docker --version && docker compose version && docker buildx version
fi

exit 0
