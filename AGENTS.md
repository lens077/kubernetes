# AGENTS.md — AI 协作入口（kubernetes 集群仓）

> 所有 AI 编码工具（Claude Code / Codex / Cursor / WorkBuddy …）的**共同行为基线**。
> 规范本体在 `context/`，本文件只做索引和硬规则——改规范请改 `context/`，不要改这里的副本。
> 这里只写**结构事实与规则**；缺口看 `TODO.md`，运行态按 `context/team/live-facts.md` 现查。

## 硬规则（不可跳过）

1. **以真相源为准**：规范看 `context/`（入口 `context/INDEX.md`），集群拓扑事实看 `context/team/topology.md`，
   现搜、推测、记忆与之冲突时以真相源为准；**找不到对应知识 ≠ 没有约束**，先读 `TODO.md` 与相关 RUNBOOK，
   结论沉淀回 `context/`。运行态一律现查，不把一次探测结果写成长期事实。
2. **不可逆动作需要用户授权——但授权一旦给出就直接执行，不要二次确认**。
   哪些算：`git commit`、`git push`、`kubectl apply/delete`、`helm` 装卸、`bootstrap/` 的安装阶段、
   凭据轮换、节点/隧道/防火墙变更、仓库之外的写入与删除。用户这轮明确要求做这件事，
   或明确放宽后续同类动作，就算授权；**此时直接做**，不要复述风险再问一遍。
   「帮我实现 X」「修好这个 bug」不构成授权；授权不跨范围升级（apply 到 dev ≠ apply 到 prod，
   单机安装 ≠ 全集群安装，commit ≠ push）。仍需先说明再做的例外：用户没要求、且会丢数据或影响线上的动作。
   subagent 永久不得执行其中任何一项：它拿不到用户的授权上下文。
3. **不要把凭据写进仓库**。密码/密钥真相源是 OpenBao，由 ESO 物化进集群 Secret；
   仓库只写路径、变量名与主机名。本地凭据文件（`.silo-admin.env`、`~/.pangolin-admin.env`、
   `creds/`、`.kube/config`）一律 gitignored。历史泄露已在 `TODO.md` 登记为待处置项，
   本仓门禁只拦新增明文特征，不翻历史（理由见 `context/decisions/implemented/2026-12-08-harness-adaptation.md`）。
4. **踩到坑要沉淀**：区分「模式性教训」与「一次性 diff」，前者写进 `context/project/kubernetes/<模块>/experience/`。
   改动 harness 本身（本文件的硬规则、门禁脚本、CI 门禁）时，**在改动处写清触发它的具体事故**——
   规则能从代码读出来，理由不能，没理由的规则半年后会被凭直觉改回去。
5. **解决问题优先，不要为了堆工作量去写测试**。唯一正当理由是「能验证这次改动」或「能挡住这个 bug 复现」。
   优先跑既有验证；交付时如实说明测了什么、没测什么，不用测试数量替代「问题是否解决」。
6. **全自动模式不询问权限，但仍询问实质性选择**：有 `Full Auto` 标记时直接执行，不拿权限确认打断；
   多个都合理、会实质改变结果的互斥选项仍用交互式选择。
7. **长期计划与进度源**：唯一进度源是 `TODO.md`；跨会话计划写 `tasks/<slug>.md`，用 `Status:` 状态头
   （`planning → in-progress → done / blocked`），**不放复选框**。`done` 必须有「完成自检」段且每条带证据。
8. **本地配置是线上配置的唯一真相源（local-first）**：本地有 kubectl/helm 能直达远端集群，所以修改任何
   线上配置/资源时，**先改仓库内对应配置文件**（`components/<x>/values.yaml`、`manifests/`、`rules/`、
   `bootstrap/*.env` …）并审阅 diff，**再**用仓库脚本或本地文件 apply；禁止用 `kubectl edit/patch/set`、
   `helm upgrade --set` 等只改线上不回写的做法。线上改完若目标状态成立，必须当天把改动回写到本地并核对；
   应急直改要在 `TODO.md` 登记回写项。收尾以 `LIVE-DRIFT` 门禁（全量 `verify-context.sh`）为准：
   线上 Helm 实配 ≠ 本地渲染即红（2026-12-31 事故：vector 只 `helm --set`、CNP 只 `kubectl apply`，仓库无记录）。

## 知识索引

规范本体在 `context/`，**四层分别是什么、何时进哪层**见 [context/INDEX.md](context/INDEX.md)
（它是路由，逐篇清单在各层自己的 `INDEX.md` 里）。改硬规则 / 门禁 / 真相源归属之前，先读 `context/decisions/`。

**查集群拓扑与操作位置不要现搜**：节点、siteId、组件归属、边缘入口一律查
[`context/team/topology.md`](context/team/topology.md) 与 `hosts/`，两者冲突时以 `hosts/` 的实配为准。

## 门禁

```bash
bash scripts/verify-context.sh              # 全量：链接/路径/frontmatter/索引/预算/进度源/文档责任/新增凭据/线上漂移
bash scripts/verify-context.sh fast         # 快检集合（pre-commit 用）
bash harness/bin/harness canary             # 门禁的门禁：证明每项检查真的会红
bash harness/bin/harness doctor             # 配置与依赖自检
```

门禁的判据是「它红过吗」，不是「脚本在不在」。新增/修改检查后必须补 `harness/canary/probes/<TAG>.sh`
（新增判定类还要补 `positives/<TAG>.sh`），否则 canary 的元断言会红。
每项检查验什么、怎么放宽，见 `harness/docs/adaptation.md`；本仓适配见 `harness/docs/adaptation.md`。

## 反直觉约定

> 技术栈、目录结构不在这里复述——读代码自明。

- **进度真相源：`TODO.md`（唯一）**——`tasks/` 计划文档用状态头而非复选框，
  示例请放进代码围栏。根 `TODO.md` 里的历史条目保留原文，不代表当前运行状态。
- **公网 IP 是拓扑事实**：`node3` 边缘 `193.112.22.183`、节点内网段写在 `context/team/topology.md`；
  本仓的 `PUBLIC-IP` 检查关闭（与电商仓前提相反）。
- **版本线易混**：Pangolin / newt / Gerbil / Traefik / CrowdSec / Badger 的版本与升级顺序见
  `context/team/upgrade-order.md`；升服务端前先升所有客户端。
- **判障先查 siteId**：target 的 `127.0.0.1` 是「该 site 的 localhost」非边缘主机；
  详见 `context/project/kubernetes/edge/experience/target-siteid-localhost.md`。
- **门禁的扫描范围由 `harness.config.sh` 决定**；新增目录要显式加进 `HARNESS_DOC_ROOTS`，否则等于没接门禁。
- **不是常驻进程**：WorkBuddy 不会自动读 `AGENTS.md`；项目级自动加载路径是 `.codebuddy/rules/`。
  本文件是跨工具共享基线，规则要对我真正生效需同步进 `.workbuddy/memory/MEMORY.md`。
