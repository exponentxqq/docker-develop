# Game

终端游戏合集容器，基于 Ubuntu 官方仓库预装 20+ 款 ncurses/ASCII 命令行游戏（roguelike、街机复刻、益智解谜、文字冒险、联机对战与趣味彩蛋）。

## 镜像

- **基础镜像**: `ubuntu:22.04`（继承全局 `UBUNTU_VERSION`）
- **构建产物**: `docker-game:1.1.0`（`GAME_VERSION`，游戏清单变更时递增）
- **运行用户**: `docker`（宿主 `HOST_UID`/`HOST_GID` 对齐，附加 `games` 组可写全局高分榜）

## 游戏清单

### Roguelike 地牢探险

| 命令 | 说明 |
| ---- | ---- |
| `nethack-console` | NetHack：万物可交互的传奇 roguelike，地牢深处夺回 Yendor 护符 |
| `crawl` | Dungeon Crawl Stone Soup：现代化 roguelike，新手首选（`o` 自动探索） |
| `angband` | 安格班德：中土背景 100 层地牢，装备驱动刷怪变强 |
| `cataclysm` | Cataclysm DDA（curses 版）：末日丧尸生存模拟器（体温/载具/基地全模拟） |
| `dwarf-fortress` | 矮人要塞：ASCII 模拟经营珠穆朗玛峰（Debian 包为 SDL 版，经 X11 socket 在宿主显示出窗口；体积较大，嫌大可从 Dockerfile 删除） |

### 街机休闲

| 命令 | 说明 |
| ---- | ---- |
| `bastet` | 「恶意」俄罗斯方块——专挑你最不缺的方块发 |
| `nsnake` | ncurses 贪吃蛇 |
| `nInvaders` | ASCII 太空侵略者 |
| `pacman4console` | 终端吃豆人（完整幽灵 AI 与能量豆机制） |
| `moon-buggy` | 月球车跳跃跑酷（空格跳坑） |
| `greed` | 数字吞噬：按格数走、吃掉途经格子直到无路可走 |
| `2048` | 终端 2048（单文件 C 实现，源码编译自 [mevdschee/2048.c](https://github.com/mevdschee/2048.c)） |

### 益智解谜

| 命令 | 说明 |
| ---- | ---- |
| `nudoku` | 终端数独（难度可选、提示、校验） |
| `npush` | 推箱子（Sokoban 类，`u` 撤销；jammy 仓库已无此包，镜像内源码编译 + levels 烘入 `/usr/share/npush`） |

### 合集 / 文字冒险 / 联机

| 命令 | 说明 |
| ---- | ---- |
| `bsdgames` 全家（`adventure` `hack` `gomoku` `atc` `monop` `trek` `robots` `snake` `tetris-bsd` `hunt` `wump` 等） | BSD Unix 经典合集，一个包 20+ 款老游戏 |
| `rogue` | bsdgames-nonfree：1970 年代的 rogue 本尊（multiverse） |
| `zork` | Zork 全地牢（jammy 无 zork 包：frotz + if-archive 的 Dungeon z5 数据包装成 `zork` 一条命令；自然语言指令交互：`go north`、`open window`） |
| `frotz` | Z-machine 解释器，配合 ifarchive.org 的 `.z3/.z5` 文件玩全部 Infocom 时代文字冒险 |
| `tt++` | tintin++ MUD 客户端（`#connect <host> <port>` 接入多人文字世界） |
| `netris` | 联机对战俄罗斯方块：一方 `netris -w` 开局，另一方 `netris -t game`（backend 网络内直连容器名） |

### 趣味彩蛋

| 命令 | 说明 |
| ---- | ---- |
| `sl` | `ls` 手滑的蒸汽机车 |
| `cmatrix` | 黑客帝国字符雨（`cmatrix -v` 看版本即可非交互退出） |
| `asciiquarium` | ASCII 动态水族馆 |

## 挂载与持久化

| 卷 | 容器路径 | 说明 |
| -- | -------- | ---- |
| named volume `game-data` | `/var/games` | 存档与高分榜（NetHack/crawl/bsdgames 均写此目录）；首次创建自动播种镜像内容，容器重建不丢存档 |
| named volume `game-df-data` | `~/.local/share/dwarf-fortress` | DF 存档（Debian wrapper 把 `data/save` 映射进 XDG data 目录下的 `run/`）；目录在镜像预创建为 `docker` 用户所有（named volume 播种所有权） |
| named volume `game-df-config` | `~/.config/dwarf-fortress` | DF 配置（`data/init/init.txt`，改 PRINT_MODE/GFX 设置在这里） |
| 宿主 `~/.Xauthority` | `/home/docker/.Xauthority`（:ro） | X11 MIT-MAGIC-COOKIE，经 `XAUTHORITY` env 指认；与 X11 socket 挂载配套 |
| 宿主 `/data/tmp` | `/tmp` | 仓库统一共享临时目录 |

## 使用方式

```bash
# 单局游戏（run.sh 自动检测并拉起容器、TTY 下自动透传交互）
./run.sh game bastet
./run.sh game nethack-console

# bin 快捷脚本（需将 bin/ 加入 PATH，等价上一条）
game crawl

# 列出容器内全部游戏
./run.sh game "ls /usr/games | sort"

# 交互式 shell
docker exec -it game bash

# netris 联机（backend 网络内容器名直连）
./run.sh game "netris -w"        # 一方开局等待
./run.sh game "netris -t game"   # 另一方接入
```

## 构建说明

```bash
# 常规构建
docker compose build game

# 2048 源码层需访问 github，国内网络加代理（Docker 自动注入小写 env，Dockerfile 无需声明）
docker compose build \
  --build-arg HTTP_PROXY=${HOST_HTTP_PROXY} \
  --build-arg HTTPS_PROXY=${HOST_HTTP_PROXY} \
  game
```

游戏清单变更流程：改 `containers/tools/game/Dockerfile` 首个 RUN 层的游戏列表 → 递增 `.env` 的 `GAME_VERSION` → `docker compose build game` → `docker compose up -d game`。

> 构建网络注意（2026-11-27 实测）：buildkit 默认走 bridge 网络（172.17.x），宿主 mihomo 的
> `lan-allowed-ips` 只放行 backend 段 172.19.0.0/16，bridge 段经代理会立即
> `Connection failed`（TCP 能通但 HTTP 层拒绝）；backend 段放行但经代理拉大文件极慢。
> 代理不可用时的增量兜底：若改动只涉及尾部的非网络层，可写一个 `FROM docker-game:<旧版本>`
> + 新增层的一次性 Dockerfile 直接 `docker build` 出新 tag，绕过整层重建。

## 备注

- 游戏本体位于 `/usr/games`（login shell PATH 自动包含，`bash --login` 直呼命令即可）。
- `LANG=C.UTF-8` 保证 crawl 等游戏的 unicode 边框正常渲染。
- 容器按需启动（无 restart 策略），`run.sh` 首次调用时自动 `docker compose up -d`。
- dwarf-fortress 与 bsdgames-nonfree 来自 multiverse 组件（ubuntu 镜像 sources 默认启用）。
- dwarf-fortress 为 SDL 图形版：需要宿主 X 环境。完整链路 = X11 socket 挂载 + `DISPLAY`
  （固化在 `.env`，从任意 shell 重建容器结果一致）+ `~/.Xauthority` cookie 挂载与
  `XAUTHORITY` env —— 只挂 socket 不挂 cookie 会报
  `Authorization required, but no authorization protocol specified` 后 abort。
  容器内无声卡，启动时的 ALSA 告警无害（SDL 自动哑音回退）。
  X 环境不在时的替代：把 `~/.config/dwarf-fortress/data/init/init.txt` 的
  `PRINT_MODE` 改为 `TEXT` 可让 SDL 版 DF 跑成纯终端界面（ncurses）。
  纯 SSH 场景其余终端游戏不受影响。
- 第二层源码补充项（2048/npush/asciiquarium/zork 数据）需要访问 github/sourceforge/cpan/if-archive，
  构建加代理 build-arg 即可（见上方构建说明）。
