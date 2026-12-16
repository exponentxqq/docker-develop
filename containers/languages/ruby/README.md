# Ruby

Ruby 4 运行时 + shoko 终端电子书阅读器容器。定位是宿主不装系统 Ruby 时的 ruby 工具入口：日常 `shoko <书>` 直接读书，gem 通过容器内管理。

## 镜像

- **基础镜像**: `ruby:4.0`（官方 full 镜像，通过 `RUBY_VERSION` 环境变量控制，自动跟随 4.0.x patch）
- **构建产物**: `docker-ruby:4.0`

## shoko（终端电子书阅读器）

镜像预装 shoko（版本由 `SHOKO_VERSION` 控制），支持 azw3/mobi/epub 等格式，宿主通过 `bin/shoko` wrapper 直接调用：

```bash
shoko ~/Documents/book/entertainment/《普罗之主》.azw3
```

- **TUI 交互**: 须在 TTY 下运行（`run.sh` 自动加 `-t`，docker CLI 透传宿主 `TERM`，鼠标事件经 stdin/stdout 直通）
- **书籍路径**: 容器同路径挂载 `${HOST_HOME}`，宿主任意目录下的书直接以路径打开，无路径映射

## 用户级 gem 设计

- `.gemrc` 配置 `gem: --user-install`，gem install 默认装到 `~/.local/share/gem/ruby/<ABI>/`（不写系统目录）
- bin 目录已注入 login shell PATH（`/etc/profile.d/ruby-gems.sh`，构建期按实际 ABI 展开如 `4.0.0`）
- **持久化**: named volume `ruby-gems` 挂载 `~/.local/share/gem`——首次挂载播种镜像预装内容（同 `volta-cache`/`game-data` 语义），容器重建不丢，`gem update` 升级直接写 volume

## 挂载

| 宿主机路径                    | 容器路径                            | 说明                       |
| ----------------------------- | ----------------------------------- | -------------------------- |
| `${HOST_HOME}`                | `${HOST_HOME}`                      | 用户 home（书籍等，路径一致） |
| `common/.zshrc`               | `/home/docker/.zshrc`               | Zsh 配置                   |
| `common/.vimrc`               | `/home/docker/.vimrc`               | Vim 配置                   |
| `ruby-gems` (named volume)    | `/home/docker/.local/share/gem`     | 用户级 gem 持久化          |
| `ruby-shoko-config` (named volume) | `/home/docker/.config/shoko`   | shoko 配置 + 阅读进度持久化 |
| `ruby-shoko-cache` (named volume)  | `/home/docker/.cache/shoko`    | 书籍解析/布局缓存持久化    |
| `/data/tmp`                   | `/tmp`                              | 共享临时目录               |

## 使用方式

```bash
# 启动
docker compose up -d ruby

# 读书（宿主任意目录，bin/shoko wrapper）
shoko <电子书路径>

# 升级 shoko（写入 volume，持久）
./run.sh ruby "gem update shoko"

# 安装其他 gem 工具
./run.sh ruby "gem install <gem 名>"

# 交互式 shell
docker exec -it ruby bash
```

## Ruby 版本升级注意

`.env` 的 `RUBY_VERSION` 升到新 minor（如 4.0 → 4.1）后，用户级 gem 目录 ABI 子目录随之变更（`4.0.0` → `4.1.0`），named volume 里的旧 ABI 内容不会自动迁移——rebuild 后需重装：

```bash
./run.sh ruby "gem install shoko"
```

## 已知问题（shoko 0.1.5 上游 bug 及绕过）

- **终端尺寸竞态**：docker exec 分配的 pty 初始 winsize 为 0×0（CLI 的 resize 与容器内进程启动存在竞态），shoko 对 0 尺寸不容错。已在 `run.sh` 统一修复（tty 模式下命令前注入 `stty` 同步宿主尺寸，所有容器内 TUI 受益）。
- **warm open 渲染损坏（滚动无效）**：解析缓存命中（`cache_available?` 返回 true）时文档不加载（`preload_document_if_needed` 跳过 `document_loader.load`，而 warm 路径的缓存恢复不生效）——`controller.doc` 为 nil，渲染只剩章节标题空框架、正文为空、`j`/`k` 滚动无效。实测 warm 稳定复现约 15 次、cold open 全部正常。绕过：`bin/shoko` 启动前清解析缓存，强制每次 cold open（代价：每次重新解析，16MB azw3 约数秒出首帧）。
- **二次打开崩溃**：`progress.json` 存在时 `load_progress` → `apply_chapter` 对未加载的 `@doc` 调 `.chapter_count` 抛 `NoMethodError`。已在 Dockerfile 构建期打防御补丁（按同文件 `save_progress` 的 `return unless @doc` 先例）。同根因：warm open 时 doc 未加载；清缓存绕过 warm open 后此路径不触发，补丁仅兜底。
- **阅读器滚动命令无消费者（j/k/↑/↓ 无效）**：`read_scroll_down_or_sidebar` 发出的 `ScrollCommand` 在命令链上没有任何 handler 消费（仅词典弹窗/书内搜索各自实现了滚动）——j/k/↑/↓ 在阅读器主界面按下后画面无任何变化（tmux 画面级 diff 验证：3 次 j = 0 diff，Space 翻页同场景 39 行 diff 正常）。与终端尺寸无关，属于上游功能缺失/回归。**实际阅读请用 `h`/`l`/`Space`/`←`/`→` 翻页**（已验证正常）。
- 三者均为上游问题，宜向 sr.ht/~shayan/Shoko 报告；升级 shoko 后重新评估，上游修复则移除 wrapper 清缓存与构建期补丁。
