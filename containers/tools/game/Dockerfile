# 终端游戏容器：Ubuntu 官方仓库游戏 + 源码/脚本补充（2048/npush/asciiquarium/zork 数据）
# 基础版本复用全局 UBUNTU_VERSION（与 kubectl 一致）；游戏包分布：
#   universe 绝大多数（nethack/crawl/angband/bastet/bsdgames/netris/frotz 等）
#   multiverse 两个（dwarf-fortress、bsdgames-nonfree/rogue）——ubuntu 镜像 sources 默认启用，无需改源
# jammy 仓库已移除的四个包在第二层补齐（见该层注释）；dwarf-fortress 是 SDL 版，
# 经 compose 的 X11 socket 挂载 + DISPLAY 直连宿主显示（与 node 容器同款先例）
ARG UBUNTU_VERSION
FROM ubuntu:${UBUNTU_VERSION}

# C.UTF-8 系统自带（无需 locale-gen）：crawl 等游戏的 unicode 边框正常显示
ENV LANG=C.UTF-8
# 基础镜像的 /etc/profile PATH 不含 games 目录（游戏本体在 /usr/games，
# 源码编译的 2048 落在 /usr/local/games），显式补齐供 bash --login / docker exec 直接调用
ENV PATH="/usr/games:/usr/local/games:${PATH}"

# 游戏清单（增删游戏只改这里，改完递增 .env 的 GAME_VERSION 并 rebuild）
# --no-install-recommends 安全：dwarf-fortress-data 等数据包均为硬依赖（Depends）
RUN apt-get update && apt-get install -y --no-install-recommends \
  tzdata ncurses-term \
  nethack-console crawl angband cataclysm-dda-curses dwarf-fortress \
  bastet nsnake ninvaders pacman4console moon-buggy greed \
  nudoku \
  bsdgames bsdgames-nonfree frotz tintin++ netris \
  sl cmatrix \
  && rm -rf /var/lib/apt/lists/*

# 第二层：补齐 jammy 仓库已移除的四个包（网络下载 + 编译 + 同层清理，构建需访问
# github/sourceforge/cpan/if-archive；国内网络按仓库惯例加代理：
#   docker compose build --build-arg HTTP_PROXY=... --build-arg HTTPS_PROXY=... game）
#   2048         — github mevdschee/2048.c（单文件 termios 实现）raw 拉取 + gcc 直编
#   npush        — sourceforge npush-0.7 编译（termux 同款 g++ 配方）；levels 目录编译期
#                  硬编码相对路径，按 termux/nixpkgs 同款方式 sed 到 /usr/share/npush/levels
#   asciiquarium — github 单脚本 + CPAN Term::Animation（纯 perl 手工落位 /usr/share/perl5，
#                  避开 make；运行时依赖 libcurses-perl，保留不清理）
#   zork         — jammy 无 zork 包：frotz（已在第一层）+ if-archive 的 Dungeon z5 数据
#                  （Zork 全地牢前身），/usr/local/bin/zork 包装成一条命令
RUN apt-get update && apt-get install -y --no-install-recommends \
    ca-certificates curl build-essential libncurses-dev libcurses-perl \
  && curl -fsSL -o /tmp/2048.c https://raw.githubusercontent.com/mevdschee/2048.c/master/2048.c \
  && gcc /tmp/2048.c -o /usr/local/games/2048 \
  && curl -fsSL -o /tmp/npush.tgz https://downloads.sourceforge.net/project/npush/npush/0.7/npush-0.7.tgz \
  && echo "f216d2b3279e8737784f77d4843c9e6f223fa131ce1ebddaf00ad802aba2bcd9  /tmp/npush.tgz" | sha256sum --check \
  && tar -xzf /tmp/npush.tgz -C /tmp \
  && sed -i 's|"levels|"/usr/share/npush/levels|g' /tmp/npush-0.7/npush.cpp \
  && g++ -O2 -o /tmp/npush-0.7/npush /tmp/npush-0.7/npush.cpp -lncurses -ltinfo \
  && install -m 755 /tmp/npush-0.7/npush /usr/games/npush \
  && mkdir -p /usr/share/npush \
  && cp -r /tmp/npush-0.7/levels /usr/share/npush/levels \
  && curl -fsSL -o /tmp/ta.tgz https://www.cpan.org/authors/id/K/KB/KBAUCOM/Term-Animation-2.6.tar.gz \
  && tar -xzf /tmp/ta.tgz -C /tmp \
  && cp -r /tmp/Term-Animation-2.6/lib/Term /usr/share/perl5/ \
  && curl -fsSL -o /usr/games/asciiquarium https://raw.githubusercontent.com/cmatsuoka/asciiquarium/master/asciiquarium \
  && chmod 755 /usr/games/asciiquarium \
  && mkdir -p /usr/share/games/zcode \
  && curl -fsSL -o /usr/share/games/zcode/zdungeon.z5 https://www.ifarchive.org/if-archive/games/zcode/zdungeon.z5 \
  && printf '#!/bin/sh\nexec frotz /usr/share/games/zcode/zdungeon.z5 "$@"\n' > /usr/local/bin/zork \
  && chmod 755 /usr/local/bin/zork \
  && rm -rf /tmp/2048.c /tmp/npush.tgz /tmp/npush-0.7 /tmp/ta.tgz /tmp/Term-Animation-2.6 \
  && apt-get purge -y curl build-essential libncurses-dev && apt-get autoremove -y \
  && rm -rf /var/lib/apt/lists/*

ARG HOST_UID HOST_GID HOST_USER
# ubuntu 官方镜像预置 uid 1000 的 ubuntu 用户，与宿主 UID 冲突，先移除（与 java 容器一致）
# 追加 games 组：全局高分榜/存档位于 /var/games（game-data 卷），games 组可写
RUN userdel -r ubuntu 2>/dev/null || true; \
  groupadd -g ${HOST_GID} docker && \
  useradd -m -u ${HOST_UID} -g ${HOST_GID} -s /bin/bash docker && \
  usermod -aG games docker
# DF（Debian wrapper）用户数据走 XDG 目录：存档 ~/.local/share/dwarf-fortress、
# 配置（init.txt）~/.config/dwarf-fortress。预创建为 docker 用户所有——named volume
# 首次挂载播种该目录的所有权（镜像无此目录时卷会以 root 创建，wrapper 无写权限）
RUN install -d -o docker -g docker \
  /home/docker/.local/share/dwarf-fortress /home/docker/.config/dwarf-fortress

USER docker
WORKDIR /home/docker
