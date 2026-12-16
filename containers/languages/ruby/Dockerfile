ARG RUBY_VERSION
FROM ruby:${RUBY_VERSION}

# 重新声明 ARG 使其在后续 RUN 中可用
ARG RUBY_VERSION

# 先创建用户（UID/GID 与宿主对齐，容器内创建的文件宿主可直接读写）
ARG HOST_UID HOST_GID HOST_USER
RUN groupadd -g ${HOST_GID} docker && \
  useradd -m -u ${HOST_UID} -g ${HOST_GID} -s /bin/bash docker

# .gemrc：gem install 默认走用户级目录（~/.local/share/gem，
# 由 compose 的 named volume ruby-gems 持久化，避免写系统 gem 目录）
RUN echo "gem: --user-install" > /home/docker/.gemrc && \
  chown docker:docker /home/docker/.gemrc

# 预建 shoko 配置（含阅读进度 progress.json）与缓存目录并属主对齐，
# 供 compose 的 named volume 首挂播种正确属主
RUN mkdir -p /home/docker/.config/shoko /home/docker/.cache/shoko && \
  chown -R docker:docker /home/docker/.config /home/docker/.cache

# login shell 下 /etc/profile 会重置 PATH，此脚本确保用户级 gem bin（含 shoko）在 PATH 中；
# 构建期以 HOME=/home/docker 展开 Gem.user_dir 实际 ABI 路径
# （如 /home/docker/.local/share/gem/ruby/4.0.0/bin；RubyGems 4.0 的 `gem env user_bindir` 子命令已不可用，用 ruby -e 计算路径）
RUN echo "export PATH=\"$(HOME=/home/docker ruby -e 'puts Gem.user_dir')/bin:\${PATH}\"" > /etc/profile.d/ruby-gems.sh

ENV HOME=/home/docker
USER docker
WORKDIR /home/docker

ARG SHOKO_VERSION
# 预装 shoko 终端电子书阅读器（纯 ruby 实现，无 native 依赖，azw3/epub 解析内置）。
# 装进镜像使 named volume ruby-gems 首次挂载播种可用内容（同 volta-cache/game-data 语义）；
# 之后升级直接 run.sh ruby "gem update shoko"，写入 volume 即持久。
# 注意：Ruby minor 升级（ABI 目录如 4.0.0 → 4.1.0 变更）后 volume 内旧 ABI 目录的
# shoko 不会自动迁移，需 run.sh ruby "gem install shoko" 重装进 volume。
RUN set -eux; \
  gem install "shoko:${SHOKO_VERSION}"; \
  gem list shoko

# 上游 bug 防御补丁（0.1.5）：apply_chapter 在文档未加载（@doc nil）时直接调
# @doc.chapter_count 抛 NoMethodError 使启动崩溃；按同文件 save_progress 的
# `return unless @doc` 防护先例打补丁。正常路径（bin/shoko 启动前清缓存强制
# cold open）不会触发，此为兜底；上游修复后随 gem 更新自动失效（重装时 sed 重新应用）。
RUN set -eux; \
  f=$(ls /home/docker/.local/share/gem/ruby/*/gems/shoko-*/lib/shoko/adapters/input/controllers/state_controller/progress_actions.rb); \
  cp "$f" /tmp/progress_actions.rb.orig; \
  sed -i 's/^          def apply_chapter(chapter)$/          def apply_chapter(chapter)\n            return unless @doc/' "$f"; \
  grep -A1 "def apply_chapter" "$f" | head -2; \
  rm -f /tmp/progress_actions.rb.orig
