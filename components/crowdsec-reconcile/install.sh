#!/usr/bin/env bash
# =============================================================================
# crowdsec-reconcile —— 主机侧部署脚本（ssh 推包 + systemd timer）
#
# 用法：
#   bash components/crowdsec-reconcile/install.sh                       # 默认全部 6 台，只打印要做什么
#   CONFIRM=yes bash components/crowdsec-reconcile/install.sh k1 node3  # 实际下发
#   bash components/crowdsec-reconcile/install.sh --verify k1           # 只查现状（不写盘）
#
# 为什么是主机侧而不是集群 CronJob：
#   要对账的是**每台主机自己的 nft 表**（`table ip crowdsec`）。集群里的 Pod 看不到别的
#   主机的 netfilter；而且 6 台里 k1/k2/k3 没有主机级 otelcol（2026-12-24 巡检：只有
#   node1/node2/node3 在跑 otelcol），要跑 CronJob 就得给集群配 6 套 SSH 私钥——比一个 timer 脆得多。
#   所以判据在主机侧跑，结论用 OTLP 推到集群（复用带 bearertokenauth 的 otlp/public
#   入口，token 从集群 Secret otlp-public-auth 取），再由 Gatus 查 VictoriaMetrics 出面板/告警。
#
# 凭据边界：OTLP token 只落在主机 /etc/crowdsec-reconcile/otlp.token（0600），
#   不进仓库、不进日志（本脚本全程不打印其值）。
# 边缘 IP 硬保护：把 bouncer 切到 nftables set-only（官方支持），由本组件托管
#   table ip/ip6 crowdsec 的链与规则，drop 前插入 `ip saddr <EDGE_IP> accept`；
#   这样即使 bouncer fail-static 长期保留旧决策，边缘 IP 也永远不会被 drop。
#   首次迁移（或 bouncer 配置变更）会重启一次 bouncer；此后重复执行不重启任何服务。
# =============================================================================
set -euo pipefail

DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}" )" &>/dev/null && pwd)
HOSTS_DEFAULT="k1 k2 k3 node1 node2 node3"     # 装过 crowdsec-firewall-bouncer 的全部主机
REMOTE_BIN=/usr/local/sbin/crowdsec-reconcile
REMOTE_CONF_DIR=/etc/crowdsec-reconcile
REMOTE_UNIT_DIR=/etc/systemd/system
REMOTE_DOC_DIR=/usr/local/share/crowdsec-reconcile

die() { echo "✘ $*" >&2; exit 1; }
say() { echo "── $*"; }

mode=install
case "${1:-}" in
  --verify) mode=verify; shift ;;
  -h|--help) sed -n '2,24p' "${BASH_SOURCE[0]}"; exit 0 ;;
esac
[ $# -ge 1 ] || set -- $HOSTS_DEFAULT

for h in "$@"; do
  case "$h" in
    k[1-3]|node[1-6]) ;;
    *) die "拒绝操作未知主机: $h（仅允许 k1-3 / node1-6 的 ssh alias）" ;;
  esac
done

# ---- OTLP token（只在 install 模式需要）-------------------------------------
# 真相源是集群 Secret otlp-public-auth（与云主机 otelcol 用同一把）。
# 优先取现成环境变量，其次 kubectl，最后从主机上已有的 /etc/otelcol/otelcol.env 抄。
fetch_token() {
  if [ -n "${OTLP_PUBLIC_TOKEN:-}" ]; then printf '%s' "$OTLP_PUBLIC_TOKEN"; return 0; fi
  local t
  t=$(kubectl -n opentelemetry get secret otlp-public-auth -o jsonpath='{.data.token}' 2>/dev/null | base64 -d 2>/dev/null || true)
  [ -n "$t" ] && { printf '%s' "$t"; return 0; }
  return 1
}

if [ "$mode" = verify ]; then
  for h in "$@"; do
    say "$h"
    ssh -T -o ConnectTimeout=12 "$h" 'bash -s' <<'EOS'
set -u
echo "  timer:   $(systemctl is-enabled crowdsec-reconcile.timer 2>&1) / $(systemctl is-active crowdsec-reconcile.timer 2>&1)"
echo "  next:    $(systemctl list-timers crowdsec-reconcile.timer --no-legend 2>/dev/null | awk '{print $1, $2, $3}')"
echo "  bin:     $(test -x /usr/local/sbin/crowdsec-reconcile && echo present || echo ABSENT)"
echo "  conf:    $(test -f /etc/crowdsec-reconcile/config && echo present || echo ABSENT)"
echo "  token:   $(test -s /etc/crowdsec-reconcile/otlp.token && echo present || echo ABSENT)"
echo "  last:    $(systemctl show crowdsec-reconcile.service -p ExecMainStatus --value 2>/dev/null) (0=last run ok)"
echo "  nft-rules: $(systemctl is-enabled crowdsec-nft-rules.service 2>&1)/$(systemctl is-active crowdsec-nft-rules.service 2>&1)"
echo "  set-only: $(grep -c 'set-only: true' /etc/crowdsec/bouncers/crowdsec-firewall-bouncer.yaml 2>/dev/null || echo 0)/2"
echo "  allow:   $(nft -j list chain ip crowdsec crowdsec-chain-input 2>/dev/null | grep -c '106.55.46.23' || true) (1=边缘白名单在位)"
EOS
  done
  exit 0
fi

say "部署 crowdsec-reconcile → $*"
token=$(fetch_token) || die "取不到 OTLP token：设 OTLP_PUBLIC_TOKEN，或确认 kubectl 能读 opentelemetry/otlp-public-auth"
[ ${#token} -ge 16 ] || die "OTLP token 长度异常（${#token}），拒绝下发"

confirm=${CONFIRM:-no}

for h in "$@"; do
  say "$h"

  # 1) 本地渲染该主机的 config（HOST_LABEL 按 ssh alias 写死）
  tmp=$(mktemp -d)
  sed -e "s/^HOST_LABEL=.*/HOST_LABEL=$h/" "$DIR/config.env" > "$tmp/config"
  # 自检：渲染后 HOST_LABEL 必须等于目标主机名（否则指标会挂到别人的 host_name 上）
  grep -qx "HOST_LABEL=$h" "$tmp/config" || die "渲染 HOST_LABEL 失败"

  # 2) 可选只读检查：主机上有没有 bouncer / nft / python3
  ssh -T -o ConnectTimeout=12 "$h" 'bash -s' <<'EOS' || true
set -u
printf "  deps: bouncer=%s nft=%s python3=%s agent=%s\n" \
  "$(systemctl is-active crowdsec-firewall-bouncer 2>/dev/null || echo none)" \
  "$(command -v nft >/dev/null 2>&1 && echo y || echo n)" \
  "$(command -v python3 >/dev/null 2>&1 && echo y || echo n)" \
  "$(systemctl is-active crowdsec 2>/dev/null || echo none)"
[ -r /etc/crowdsec/bouncers/crowdsec-firewall-bouncer.yaml ] && printf "  bouncer conf: present\n" || printf "  bouncer conf: ABSENT\n"
EOS

  if [ "$confirm" != yes ]; then
    echo "  [dry-run] 未写盘。实际下发：CONFIRM=yes bash $(basename "${BASH_SOURCE[0]}") $h"
    rm -rf "$tmp"
    continue
  fi

  # 3) 推文件：脚本 / 配置 / 单元（token 走 stdin，不进命令行也不进日志）
  scp -q -o ConnectTimeout=12 "$DIR/reconcile.py" "$h:/tmp/crowdsec-reconcile.py"
  scp -q -o ConnectTimeout=12 "$tmp/config" "$h:/tmp/crowdsec-reconcile.config"
  scp -q -o ConnectTimeout=12 "$DIR/crowdsec-reconcile.service" "$h:/tmp/crowdsec-reconcile.service"
  scp -q -o ConnectTimeout=12 "$DIR/crowdsec-reconcile.timer" "$h:/tmp/crowdsec-reconcile.timer"
  scp -q -o ConnectTimeout=12 "$DIR/crowdsec-nft-rules.nft" "$h:/tmp/crowdsec-nft-rules.nft"
  scp -q -o ConnectTimeout=12 "$DIR/crowdsec-nft-rules.service" "$h:/tmp/crowdsec-nft-rules.service"
  scp -q -o ConnectTimeout=12 "$DIR/README.md" "$h:/tmp/crowdsec-reconcile.README.md" 2>/dev/null || true

  # token 用 base64 嵌进远端脚本（走 stdin，不进 argv、不进日志）；之前写成
  # `printf $token | ssh ... <<EOS` 时 heredoc 抢了 stdin，token 落盘成了脚本正文——
  # 结果 OTLP 头是垃圾、服务 rc=1，实测踩过。
  token_b64=$(printf '%s' "$token" | base64 | tr -d '\n')
  ssh -T -o ConnectTimeout=12 "$h" "bash -s" <<EOS
set -eu
install -d -m 0755 /etc/crowdsec-reconcile
install -d -m 0755 /usr/local/share/crowdsec-reconcile
install -m 0755 /tmp/crowdsec-reconcile.py /usr/local/sbin/crowdsec-reconcile
install -m 0644 /tmp/crowdsec-reconcile.config /etc/crowdsec-reconcile/config
[ -f /tmp/crowdsec-reconcile.README.md ] && install -m 0644 /tmp/crowdsec-reconcile.README.md /usr/local/share/crowdsec-reconcile/README.md
install -m 0644 /tmp/crowdsec-reconcile.service /etc/systemd/system/crowdsec-reconcile.service
install -m 0644 /tmp/crowdsec-reconcile.timer /etc/systemd/system/crowdsec-reconcile.timer
install -m 0644 /tmp/crowdsec-nft-rules.nft /etc/crowdsec-reconcile/crowdsec-nft-rules.nft
install -m 0644 /tmp/crowdsec-nft-rules.service /etc/systemd/system/crowdsec-nft-rules.service
umask 077
printf '%s' '$token_b64' | base64 -d > /etc/crowdsec-reconcile/otlp.token
rm -f /tmp/crowdsec-reconcile.py /tmp/crowdsec-reconcile.config \
      /tmp/crowdsec-reconcile.service /tmp/crowdsec-reconcile.timer \
      /tmp/crowdsec-nft-rules.nft /tmp/crowdsec-nft-rules.service /tmp/crowdsec-reconcile.README.md

# bouncer 切 set-only：只维护 set 内容，链/规则由本组件托管，重启不再冲掉边缘白名单。
conf=/etc/crowdsec/bouncers/crowdsec-firewall-bouncer.yaml
changed=0
if [ -f "\$conf" ] && grep -q '^mode: nftables' "\$conf" && grep -q 'set-only: false' "\$conf"; then
  [ -f "\$conf.bak-before-set-only-20261224" ] || cp -a "\$conf" "\$conf.bak-before-set-only-20261224"
  sed -i 's/^[[:space:]]*set-only: false$/    set-only: true/' "\$conf"
  changed=1
fi
systemctl daemon-reload
# 必须先重建表/链再启 bouncer：managed 模式退出时会整表删除 crowdsec/crowdsec6。
systemctl enable crowdsec-nft-rules.service >/dev/null 2>&1 || true
systemctl restart crowdsec-nft-rules.service
# 清掉 managed 模式遗留的空 origin set（有元素的绝不动）
for s in "ip crowdsec crowdsec-blacklists-CAPI" "ip crowdsec crowdsec-blacklists-crowdsec" "ip6 crowdsec6 crowdsec6-blacklists-CAPI"; do
  if nft list set \$s >/dev/null 2>&1 && ! nft -j list set \$s | grep -q '"elem"'; then
    nft delete set \$s 2>/dev/null || true
  fi
done
if [ "\$changed" = 1 ]; then
  # 关键顺序：managed 模式 bouncer 是在**收到 SIGTERM 退出时**才删表，
  # 必须先等它完全退出，再重建表/链，最后才 start（否则反过来会被退出删掉，实测踩过）。
  systemctl stop crowdsec-firewall-bouncer
  for _i in \$(seq 1 30); do
    systemctl is-active --quiet crowdsec-firewall-bouncer || break
    sleep 0.3
  done
  systemctl restart crowdsec-nft-rules.service
  systemctl start crowdsec-firewall-bouncer
fi
systemctl enable crowdsec-reconcile.timer >/dev/null 2>&1 || true
systemctl start crowdsec-reconcile.timer 2>/dev/null || true
echo "  installed; timer=\$(systemctl is-enabled crowdsec-reconcile.timer 2>&1)/\$(systemctl is-active crowdsec-reconcile.timer 2>&1) nft-rules=\$(systemctl is-active crowdsec-nft-rules.service 2>&1) bouncer_changed=\$changed"
EOS

  # 4) 立刻跑一次验证（不等 3h 后的第一次 timer）
  ssh -T -o ConnectTimeout=12 "$h" 'systemctl start crowdsec-reconcile.service; echo "  run rc=$(systemctl show crowdsec-reconcile.service -p ExecMainStatus --value)"; journalctl -u crowdsec-reconcile.service -n 3 --no-pager | tail -3' || true

  rm -rf "$tmp"
done

echo
echo "完成。验收："
echo "  1) CONFIRM=yes 方式之外只读检查：bash $(basename "${BASH_SOURCE[0]}") --verify $*"
echo "  2) 指标 30–60s 后可见：查询 crowdsec_reconcile_ok（带 host_name 标签）"
echo "  3) Gatus 端点 crowdsec-nft-reconcile 见 components/gatus/endpoints.yaml"
