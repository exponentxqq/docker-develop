# devportal Specification

## Purpose

devportal 提供通配子域（`*.xuqinqin.men`）到宿主发布端口的受控反向代理：远程浏览器（含手机真机）以「每端口一个独立公网 origin」查看本机任意白名单内 dev 服务，同源语义（路径、Cookie、WebSocket）与本地一致。

## Requirements

### Requirement: 通配子域端口映射

devportal SHALL 把 `*.xuqinqin.men` 请求的一级数字标签解析为宿主发布端口并反向代理到 `<宿主可达 IP>:<该端口>`；Host 匹配 SHALL 基于归一化形式（去端口、小写）并以正则锚定整串子域，防止跨域 Host 伪造命中。

#### Scenario: 白名单端口透传代理

- **WHEN** 浏览器携带正确凭证请求 `https://8091.xuqinqin.men/a/b?x=1` 且宿主 8091 有存活服务
- **THEN** 上游收到原样的路径 `/a/b?x=1`（路径与查询串不改写），响应体与响应头原样返回给浏览器

#### Scenario: Host 带端口归一化

- **WHEN** 请求 Host 为 `8091.xuqinqin.men:80`
- **THEN** 仍按端口标签 `8091` 正常代理

#### Scenario: 伪造整串不匹配

- **WHEN** 请求 Host 为 `8091.evil.com`
- **THEN** 不命中 devportal，按既有缺省 server 行为处理

### Requirement: 端口白名单

devportal SHALL 仅代理端口白名单（默认 8080-8089、8090-8099、4224、9119；白名单内联于配置模板）内的端口标签；白名单外端口与不可解析标签 SHALL 返回 404，且该 404 SHALL 先于认证发生（不触发浏览器认证提示）。

#### Scenario: 白名单外端口拒绝

- **WHEN** 请求 `https://9999.xuqinqin.men/`（不带凭证）
- **THEN** 返回 404，无 401 认证提示

#### Scenario: 垃圾标签拒绝

- **WHEN** 请求 `https://garbage.xuqinqin.men/`
- **THEN** 返回 404

#### Scenario: 数据库端口永不可达

- **WHEN** 请求 `https://3306.xuqinqin.men/`
- **THEN** 返回 404（MySQL 等非 HTTP 服务端口不在白名单）

### Requirement: 外门认证

devportal SHALL 对全部代理请求要求 Basic Auth（apr1 哈希凭证文件）；无凭证或错误凭证 SHALL 返回 401。凭证文件缺失时 nginx 容器 SHALL 创建失败（fail-fast），不得静默启动。

#### Scenario: 无凭证 401

- **WHEN** 请求白名单内端口子域且未携带 Authorization 头
- **THEN** 返回 401 且响应含 `WWW-Authenticate: Basic realm="devportal"`

#### Scenario: 凭证文件缺失启动失败

- **WHEN** 宿主不存在 devportal 凭证文件时执行 `docker compose up -d nginx`
- **THEN** 容器创建失败并显式报 bind source 缺失，而非把缺失路径创建为目录后带病运行

### Requirement: 代理透传语义

devportal SHALL 保持被代理应用的独立 origin 语义：`Set-Cookie` 与 `Location` 不改写、WebSocket `Upgrade`/`Connection` 头透传、`X-Forwarded-Proto` 保留传入值（缺失时回退连接 scheme）；`Authorization` 头 SHALL 置空后再转发（代理层凭证不外泄；自带 Basic/Bearer 认证的上游不适用本能力）。

#### Scenario: 同源 HttpOnly 会话成立

- **WHEN** 用户经 devportal 打开的页面登录且上游 Set-Cookie 为 HttpOnly 会话 Cookie
- **THEN** Cookie 域为该端口子域，浏览器后续同源请求自动携带

#### Scenario: WebSocket 透传

- **WHEN** 上游为 Vite/Nuxt dev server 且浏览器发起同源 WebSocket 连接（HMR）
- **THEN** Upgrade/Connection 头透传到上游，连接建立（101）

#### Scenario: Authorization 不透传

- **WHEN** 浏览器携带 devportal 的 Basic 凭证请求代理路径
- **THEN** 上游收到的 `Authorization` 头为空

#### Scenario: X-Forwarded-Proto 保留

- **WHEN** 隧道传入 `X-Forwarded-Proto: https`
- **THEN** 上游收到 `X-Forwarded-Proto: https`（不被连接层 http 覆盖）

### Requirement: 失败关闭

devportal 配置缺失或模板未渲染时，nginx SHALL 启动失败（fail-closed），不得让通配子域请求静默落到缺省站点造成无认证放行。

#### Scenario: 模板未渲染拒绝启动

- **WHEN** devportal 配置文件未生成（如镜像陈旧未重建）且启动 nginx
- **THEN** nginx 配置校验失败、容器拒绝启动，而非照常运行放行通配子域流量

### Requirement: 常驻可用性

承载 devportal 的 nginx 服务 SHALL 配置 `restart: unless-stopped`：宿主重启或容器异常退出后自动恢复，devportal 保持随时可访问。

#### Scenario: 容器自动恢复

- **WHEN** nginx 容器退出或宿主重启
- **THEN** 容器自动重启且 devportal 恢复可用（配置随启动重新渲染）

### Requirement: 既有入口不受影响

devportal 上线 SHALL 不改变既有行为：PHP 站点（精确 server_name）与其他 Host 的响应与变更前一致；公网既有精确 ingress（company-dsh / company-dbx / company-arch-ssh）SHALL 继续按原规则路由。

#### Scenario: PHP vhost 回归

- **WHEN** 请求 Host 为既有 PHP 站点域名（如 `www.web.localhost`）
- **THEN** 响应与变更前基线一致

#### Scenario: 公网精确入口回归

- **WHEN** 远程访问 `company-dsh.xuqinqin.men`
- **THEN** 仍按既有精确 ingress 规则路由到 dsh-pocket（PIN 流程不变），不受通配规则影响
