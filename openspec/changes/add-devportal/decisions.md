# add-devportal · 阶段 1.5 收敛留痕（串行单线 · grill-me）

## 设计树

```
root: add-devportal
├── D1 nginx 生命周期        [第1轮已决]
├── D2 Basic Auth 凭证形态    [第1轮已决]
│    └── D2a 凭证轮换方式     [随 D2=A 落为任务：README 记命令]
├── D3 白名单表达位置         [第1轮已决]
│    └── D3a 默认端口集合     [随 D3=A 落为假设：8080-8089/8090-8099/6666/4224/15672/9119]
└── D4 spec 能力命名          [第1轮已决]
```

## 第 1 轮（前沿 = D1–D4，4 问）

| # | 问题 | 答复 | 仍待决 |
| --- | --- | --- | --- |
| Q1 | nginx 是否加 `restart: unless-stopped`（devportal 常驻 vs 随 PHP 开发启停） | **加 restart 常驻**——devportal 成为随时可用的常驻能力；nginx 空载内存几 MB 可忽略 | 否 |
| Q2 | Basic Auth 凭证形态（宿主生成 htpasswd+gitignore / 镜像装工具现生成 / 无认证） | **宿主生成 + gitignore + README 记命令**——零镜像改动；换密码 = 重跑 openssl 命令 + restart nginx | 否 |
| Q3 | 端口白名单写在哪（写死 template / .env 参数化 envsubst 直插） | **写死在 devportal.conf.template**——map 正则可见性最好、跨机器同值；改 = 改模板 + restart（低频） | 否 |
| Q4 | specs/ capability 目录名（devportal / remote-dev-access） | **devportal**——与实现术语一致，将来 QoL 需求（端口清单/链接生成）自然归此 spec | 否 |

## 裁定依据与结论

- **D1**：用户需求是「需要真机验证时随时远程查看」→ 可用性优先；`restart: unless-stopped` 与 dbx/cloudflared 同款语义。
- **D2**：复用「挂载文件 + gitignore」既有仓模式（ssl/ 同为不入库敏感文件位）；不引入 entrypoint 与镜像改动，与「复用现有 nginx 形态」的既定方向一致。
- **D3**：白名单是低频变更的安全常量，template 内联正则（`~^(808\d|809\d|6666|4224|15672|9119)$`）跨机器同值；.env 参数化会引入可读性/同步维护成本，收益不成比例。
- **D4**：spec 锚点跟随实现术语，降低后续 spec 演进的认知负担。

## 收敛结束

前沿为空（第 1 轮后无新派生决策；README 命令、默认端口集、默认用户名 devuser 均归入设计假设，见 explore.md 假设清单与 code-design）。

## 接线

- 阶段 1.7 设计线输入 = 需求原文 + explore.md + 本 decisions.md。
- 落档 spec 能力名 = `devportal`（specs/devportal/spec.md）。

## 落档分歧点提问（阶段 2 · 第 2 轮，一次问清设计线上浮 Q1–Q4 + 质疑线 β 条件项）

| # | 问题 | 答复 | 仍待决 |
| --- | --- | --- | --- |
| Q1 | Vite ≥6 allowedHosts 首轮可能 403（应用仓配置） | **接入先行**——本次只做接入，G5 实测 403 则在应用仓另立变更配 `server.allowedHosts`（tasks 7.1 已含该处置） | 否（G5 实测兜底） |
| Q2 | CF 通配与精确规则共存/CNAME/SSL 面板实操 | **按 G4 走**——断言可证伪，失败再调整或回退逐端口/SSH | 否（G4 断言兜底） |
| Q3 | htpasswd 缺失启动策略 | **保持 fail-fast**（长语法 + 仓根 README 一行前置，1.72 修正 A5） | 否 |
| Q4 | 公网额外防护 | **保持最小**（Basic Auth + 白名单 + 404 + Authorization 置空；D2 承接） | 否 |
| Q5 | 自带 Authorization 认证（Basic/Bearer）上游是否属需求范围 | **不在本次范围**——白名单已去 15672，此类服务走 SSH 隧道；需要时自行加回或将来另立 CF Access 变更（β） | 否 |

> 结论与已落档工件一致（proposal/specs/design/tasks 均按推荐项写成）；本文件与 code-design.md 落档副本为权威。
