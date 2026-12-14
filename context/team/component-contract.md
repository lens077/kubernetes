---
name: component-contract
layer: team
description: 一目录一组件的清单、清单与安装入口契约
---

# 组件契约

每个 `components/<name>/` 至少包含：

- `component.env`：声明 `ADDON_*` 开关、依赖与契约键。
- `install.sh`：幂等安装，默认不重启无关组件。
- `values.yaml` / 清单：渲染参数，与裸 manifest 逐字段等价（若该组件有两份）。
- `README.md`：用途、前提、应用方式、验证、已知限制。

`bootstrap/config.env` 是唯一配置入口；`bootstrap/start.sh`（80 组件阶段） 只做扫描 → 选择（依赖补选）→ 拓扑分层并行。

## 门禁

`make contracts` 只读检查组件契约与当前集群；改组件清单后必跑。

