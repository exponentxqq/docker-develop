#!/bin/bash
set -e

# profiles 依赖校验：每次启动对含 dependencies 的 profile 跑一次 frozen 校验安装
#   - 一致时为 no-op（秒级），node_modules 缺失或与 lockfile 不一致时按 lock 补装
#   - 背景（2026-12-17 事故）：profile package.json/lock 升级到新 dsh 版本 + 新插件后
#     install 未跑，node_modules 停留旧状态，启动报大量 bundle skip / MODULE_NOT_FOUND。
#     旧逻辑仅救 node_modules 缺失（dotfiles 新 clone 场景），覆盖不了「存在但过期」，
#     也不可靠——node_modules/.pnpm/lock.yaml 快照含 pnpm 运行时标记（如 gitHosted），
#     与磁盘 lockfile 直接 cmp 对含 github 依赖的 profile 恒不等
#   - frozen 失败 = package.json 与 lockfile 漂移：不自动改 lock（可能正在编辑依赖），
#     报 WARN 提示人工处理
# （刻意在 PATH 注入之前执行，使用容器内原生 pnpm——见主 entrypoint.sh）

for prof in "$HOME"/.dsh/profiles/*/; do
  [ -f "${prof}package.json" ] || continue
  grep -q '"dependencies"' "${prof}package.json" || continue
  echo "[entrypoint] 校验 profile 依赖：$(basename "$prof")"
  (cd "$prof" && CI=true pnpm install --frozen-lockfile) \
    || echo "[entrypoint] WARN: $(basename "$prof") 依赖与 lockfile 不一致或安装失败，请进容器手动 pnpm install"
done
