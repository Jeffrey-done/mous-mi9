# 小米 9 SE · Arch Linux 无头服务器监控方案

推荐采用 **Go 单文件 Agent + 内嵌 Web 面板 + Tailscale Serve + systemd**。所有采集、存储、展示均在手机本机完成，无需额外服务器、数据库或 Docker 容器。

资源预算目标：常驻内存 15～30 MB，空闲平均 CPU <1%，最终以真机测试为准。

## 1. 整体架构

```text
电脑 / 手机浏览器
        │
        │ Tailscale 私有网络 HTTPS
        ▼
  Tailscale Serve :443
        │
        ▼
  127.0.0.1:8787
  ┌──────────────────────────────┐
  │ grusmon (Go)                 │
  │                              │
  │  内嵌静态页面 HTML/CSS/JS     │
  │  REST API + SSE 实时推送      │
  │  内存环形缓冲区               │
  │  定时采集器 / 事件监听器       │
  └──────────────┬───────────────┘
                 │
    ┌────────────┼────────────┐
    ▼            ▼            ▼
 /proc /sys   mmcli / iw   systemd / journal
 系统硬件       通信状态       服务与基带
```

| 组件 | 技术选型 |
|---|---|
| Agent | Go，ARM64 单二进制 |
| HTTP | Go `net/http` |
| 前端 | 原生 HTML + CSS + JS，`go:embed` 内嵌 |
| 图表 | Canvas / SVG |
| 实时更新 | SSE |
| 历史数据 | 内存环形缓冲区 |
| 持久化 | 少量 JSON 状态文件 |
| 安全访问 | Tailscale Serve |
| 进程管理 | systemd |

## 2. 面板布局

采用哪吒探针风格的深色卡片，桌面端三列，移动端单列。

```text
┌────────────────────────────────────────────────────┐
│ 🟢 Mi 9 SE · grus       Arch Linux ARM     在线     │
│ Snapdragon 712          已运行 12天 06:32:18        │
├────────────────┬────────────────┬──────────────────┤
│ CPU       12%  │ 内存      38%  │ 存储        26%  │
│ ██░░░░░░░░░░   │ ████░░░░░░░░   │ ███░░░░░░░░░░   │
│ 8 Cores        │ 2.1 / 5.5 GiB  │ 14 / 54 GiB     │
├────────────────┴────────────────┴──────────────────┤
│ 网络流量                          [速率历史曲线]    │
│ ↑ 128 KiB/s       ↓ 2.36 MiB/s                     │
│ ↑ 12.8 GiB        ↓ 86.2 GiB                       │
├────────────────────────────────────────────────────┤
│ 网络质量     36 ms       丢包 0.0%       最近5分钟 │
│ ▂▂▃▂▂▃▂▂▅▂▂▂▂▂▂▃▂▂▂▂▂▂▂▂▂▂▂▂▂▂▂▂▂▂▂▂▂▂▂▂▂▂▂         │
├────────────────┬────────────────┬──────────────────┤
│ SIM 1          │ SIM 2          │ WiFi             │
│ 中国移动   LTE │ 中国电信       │ Home-5G          │
│ ▂▄▆█     85%  │ 待机 / 未上报  │ -56 dBm          │
├────────────────┼────────────────┼──────────────────┤
│ CPU 温度       │ 电池           │ 基带状态         │
│ 43.2 °C       │ 🔋 78% 充电中  │ 🟢 Registered    │
│                │ 32.5 °C        │ Crash 0 / 累计3  │
├────────────────┴────────────────┴──────────────────┤
│ 服务状态                                           │
│ 🟢 magpie      🟢 mihomo       🟢 ModemManager     │
│ 🟢 docker      🟢 tailscale                        │
└────────────────────────────────────────────────────┘
```

以上数值均为布局示例。

## 3. 采集项与命令

### 3.1 系统资源

| 指标 | 数据源 / 调试命令 | 周期 |
|---|---|---:|
| 系统运行时长 | `cat /proc/uptime` | 1s |
| CPU 使用率 | `head -1 /proc/stat` | 2s |
| CPU 核数 | `nproc` | 启动时 |
| 内存 | `cat /proc/meminfo` | 2s |
| 磁盘容量 | `df -B1 /` | 60s |
| 网络流量 | `cat /proc/net/dev` | 2s |
| 系统负载 | `cat /proc/loadavg` | 5s |
| 内核版本 | `uname -r` | 启动时 |

生产环境由 Go 直接读取文件，避免频繁创建子进程。

计算方式：

```text
CPU使用率 = (1 - Δ(idle+iowait) / Δtotal) × 100%
内存使用率 = (MemTotal - MemAvailable) / MemTotal × 100%

下载速度 = Δrx_bytes / Δ时间
上传速度 = Δtx_bytes / Δ时间
```

CPU 总时间取 `/proc/stat` 前八项计数，避免重复计算 guest 时间。磁盘使用 `statfs()` 获取。

### 3.2 网络流量

先识别实际接口：

```bash
ip -br link
ip -br addr
ip route
cat /proc/net/dev
```

建议分类展示：

| 接口示例 | 用途 | 纳入总流量 |
|---|---|---|
| `wlan0` | WiFi | 是 |
| `wwan0` / `rmnet_data0` | 蜂窝网络 | 是 |
| `tailscale0` | 虚拟组网 | 单独统计 |
| `docker0` | 容器网络 | 否 |
| `lo` | 本地回环 | 否 |
| `tun0` | mihomo 虚拟接口 | 否 |

实际接口名以真机为准。蜂窝网络存在上下层接口时只统计一层，避免重复计费。

提供本次启动、今日、本月三个流量视图，每 10 分钟保存一次累计值，处理重启及接口计数器归零。

### 3.3 延迟与丢包条

建议同时支持公网质量和 Tailscale 链路质量。

```bash
ping -n -c 1 -W 2 223.5.5.5
ping -n -c 1 -W 2 100.x.x.x
```

第二个地址替换为稳定在线且允许 ICMP 的 Tailscale 节点。

- 每 5 秒探测一次。
- 保留最近 60 个样本，共 5 分钟。
- 显示当前延迟、平均延迟、丢包率。
- 超时记录为 `null`，权限错误单独显示。
- 使用固定目标，禁止通过 API 自定义探测地址。

| 延迟 | 颜色 |
|---|---|
| <50 ms | 🟢 绿色 |
| 50～100 ms | 🟡 黄色 |
| 100～200 ms | 🟠 橙色 |
| >200 ms | 🔴 红色 |
| 超时 | 🔴 红色满格 |

### 3.4 双 SIM 卡及基带

安装 ModemManager 后，先确认驱动暴露的能力。

```bash
mmcli -L
mmcli -m 0
mmcli -m 0 -K
mmcli -i 0 -K
mmcli -m 0 --signal-get
```

可选启用扩展信号采集：

```bash
sudo mmcli -m 0 --signal-setup=30
```

需要基带和驱动支持。实际运行时动态发现 Modem 和 SIM 对象编号。

| 展示项 | ModemManager 字段 |
|---|---|
| 运营商 | `modem.3gpp.operator-name` |
| 信号百分比 | `modem.generic.signal-quality.value` |
| 信号有效性 | `modem.generic.signal-quality.recent` |
| 网络制式 | `modem.generic.access-technologies` |
| 注册状态 | `modem.3gpp.registration-state` |
| 基带状态 | `modem.generic.state` |
| SIM 卡槽 | `modem.generic.sim-slots` |
| 主卡槽 | `modem.generic.primary-sim-slot` |
| SIM 归属运营商 | `sim.properties.operator-name` |
| RSRP / RSRQ / SNR | `--signal-get` |

**小米 9 SE 主线 Linux 的关键限制：双卡槽不一定能同时取得两张卡的实时信号。**

取决于 Qualcomm 基带固件、QMI、内核驱动及 ModemManager 的支持情况。

建议设计三种显示状态：

- 双卡独立上报时，分别展示运营商、信号及制式。
- 仅主卡上报时，副卡展示卡槽信息和可获取的归属运营商。
- 无法检测时，显示 `未上报`，避免误判为无信号。

不要通过轮流切换主卡采集信号，这可能导致数据连接中断。

生产版本优先直接订阅 ModemManager D-Bus，减少 `mmcli` 调用。

### 3.5 WiFi

```bash
iw dev
iw dev wlan0 link
```

采集 SSID、RSSI、频率、协商速率及连接状态。

信号百分比可采用近似换算：

```text
quality = clamp(2 × (RSSI + 100), 0, 100)
```

例如 `-65 dBm ≈ 70%`。保留原始 dBm 值方便判断实际信号质量。

### 3.6 温度与电池

枚举真机传感器：

```bash
for zone in /sys/class/thermal/thermal_zone*; do
    echo "$(basename "$zone") $(cat "$zone/type") $(cat "$zone/temp")"
done
```

```bash
ls /sys/class/power_supply/
cat /sys/class/power_supply/*/uevent
```

| 指标 | 数据源 | 常用换算 |
|---|---|---|
| CPU / SoC 温度 | `thermal_zone*/temp` | ÷1000 °C |
| 电池电量 | `battery/capacity` | % |
| 电池温度 | `battery/temp` | ÷10 °C |
| 充电状态 | `battery/status` | 字符串 |
| 电池电压 | `battery/voltage_now` | ÷1000000 V |
| 电池电流 | `battery/current_now` | ÷1000000 A |
| 电池健康 | `battery/health` | 字符串 |
| 循环次数 | `battery/cycle_count` | 次 |

根据 `type` 映射传感器，不能写死 `thermal_zone0`。电源设备路径及单位应按实际驱动核实。

建议初始告警阈值：

| 指标 | 黄色提醒 | 红色提醒 |
|---|---:|---:|
| SoC 温度 | 70°C | 85°C |
| 电池温度 | 40°C | 45°C |
| 电量 | <30% | <15% |
| 磁盘占用 | 80% | 95% |

长期插电运行时，优先关注电池温度、鼓包及充电状态。

### 3.7 服务状态

一次批量获取：

```bash
systemctl show \
  magpie.service \
  mihomo.service \
  ModemManager.service \
  docker.service \
  tailscaled.service \
  -p Id -p LoadState -p ActiveState -p SubState -p NRestarts
```

| 状态 | 展示 |
|---|---|
| `active/running` | 🟢 运行中 |
| `activating` | 🟡 启动中 |
| `inactive` | ⚪ 已停止 |
| `failed` | 🔴 故障 |
| `not-found` | 灰色，未安装 |

Tailscale 的 systemd 单元通常为 `tailscaled.service`，magpie 和 mihomo 需确认实际单元名称。

可额外采集：

```bash
tailscale status --json
```

区分守护进程运行和 Tailnet 实际连接状态。

### 3.8 基带 Crash 计数

这是手机服务器比较值得单独监控的项目。

先识别通信基带对应的 remoteproc：

```bash
grep -H . /sys/class/remoteproc/remoteproc*/name
grep -H . /sys/class/remoteproc/remoteproc*/state
```

检查历史日志：

```bash
journalctl -k -b --no-pager |
  grep -Ei 'remoteproc|q6v5|modem|subsys|watchdog|fatal error'
```

实时监听：

```bash
journalctl -k -b -f -o json
```

重点关注类似事件：

```text
remoteproc remoteproc0: crash detected in 4080000.remoteproc
remoteproc remoteproc0: handling crash #1
```

具体格式需要根据实际内核日志确定。

**计数规则**

- 只匹配已确认属于 modem 的 remoteproc。
- 选取一种明确的 crash 日志作为计数依据。
- 同一次故障产生的多行日志只计数一次。
- 排除 GPU、ADSP、CDSP 等其他子系统。
- ModemManager 服务重启单独统计。
- 使用 journal cursor 和 boot ID 防止 Agent 重启后重复计数。

持久化至：

```text
/var/lib/grusmon/crash.json
```

```json
{
  "boot_count": 0,
  "total_count": 3,
  "last_crash": "2026-08-18T03:21:45+08:00",
  "last_reason": "watchdog",
  "boot_id": "...",
  "journal_cursor": "..."
}
```

若内核没有输出可识别的基带崩溃事件，面板应显示计数不可用。累计值从启用监控时开始计算。

---

## 4. API 设计

全部采用只读接口。

| 方法 | 路径 | 用途 |
|---|---|---|
| GET | `/` | 监控面板 |
| GET | `/api/v1/status` | 完整状态快照 |
| GET | `/api/v1/stream` | SSE 实时推送 |
| GET | `/api/v1/history?range=1h` | 历史曲线 |
| GET | `/api/v1/events` | 最近异常事件 |
| GET | `/healthz` | Agent 健康检查 |

`GET /api/v1/status` 示例：

```json
{
  "timestamp": 1787000000,
  "host": {
    "name": "grus",
    "uptime": 1060338,
    "cpu_model": "Snapdragon 712",
    "cores": 8
  },
  "cpu": {
    "usage": 12.3,
    "temperature": 43.2
  },
  "memory": {
    "total_bytes": 5905580032,
    "used_bytes": 2254857830
  },
  "disk": {
    "mount": "/",
    "usage": 26.1
  },
  "network": {
    "rx_bps": 2474639,
    "tx_bps": 131072,
    "rx_bytes": 92556545228,
    "tx_bytes": 13743895347,
    "latency_ms": 36,
    "loss_percent": 0,
    "samples_ms": [32, 35, 38, 36]
  },
  "sim": [
    {
      "slot": 1,
      "operator": "中国移动",
      "signal": 85,
      "rat": "LTE",
      "state": "registered",
      "active": true
    },
    {
      "slot": 2,
      "operator": "中国电信",
      "signal": null,
      "rat": null,
      "state": "unknown",
      "active": false
    }
  ],
  "wifi": {
    "connected": true,
    "ssid": "Home-5G",
    "rssi": -56,
    "signal": 88
  },
  "battery": {
    "capacity": 78,
    "temperature": 32.5,
    "charging": true,
    "voltage": 4.12
  },
  "services": {
    "magpie": "active",
    "mihomo": "active",
    "ModemManager": "active",
    "docker": "active",
    "tailscaled": "active"
  },
  "modem": {
    "state": "registered",
    "crash_boot": 0,
    "crash_total": 3,
    "last_crash": null
  }
}
```

约定速度字段 `rx_bps`、`tx_bps` 使用字节/秒，建议实际实现命名为 `rx_bytes_per_sec`、`tx_bytes_per_sec` 以避免歧义。所有不可用指标返回 `null`，各采集模块附带更新时间及错误状态。

## 5. 刷新与资源控制

| 采集模块 | 周期 |
|---|---:|
| CPU、内存、网速 | 2s |
| 延迟、丢包 | 5s |
| 温度 | 5s |
| 服务状态 | 10s |
| WiFi | 15s |
| SIM、基带信号 | 15～30s |
| 电池 | 30s |
| 磁盘 | 60s |
| 基带 Crash | 事件驱动 |
| 流量持久化 | 10min |

历史数据采用分级降采样：

| 时间范围 | 精度 | 样本数 |
|---|---:|---:|
| 最近 5 分钟 | 2s | 150 |
| 最近 1 小时 | 30s | 120 |
| 最近 24 小时 | 5min | 288 |

优化措施：

- 所有客户端共享一份采集缓存。
- API 请求直接读取缓存。
- 无人访问时降低基础采集频率至 10 秒，保留延迟探测和事件监听。
- 页面隐藏时暂停图表绘制。
- 外部命令设置 3 秒超时，避免采集阻塞。
- 数据文件采用临时文件加原子重命名写入。
- SSE 超过 15 秒未收到数据时，前端显示连接中断并自动重连。

## 6. 安全与 Tailscale 访问

### 仅监听本机

```text
127.0.0.1:8787
```

通过 Tailscale Serve 提供私有 HTTPS 入口：

```bash
sudo systemctl enable --now tailscaled
sudo tailscale up

sudo tailscale serve --bg http://127.0.0.1:8787

tailscale serve status
```

访问地址以 `tailscale serve status` 输出为准，例如：

```text
https://grus.your-tailnet.ts.net/
```

需要启用 Tailnet 的 MagicDNS 和 HTTPS 功能。

### 安全要求

- 禁用公网端口映射，不启用 Tailscale Funnel。
- Tailnet ACL / Grants 仅允许指定用户或设备访问该节点 TCP 443。
- 检查并收紧已有的全放行规则。
- Agent 使用独立非 root 用户运行。
- 不暴露 IMEI、IMSI、ICCID、手机号、完整基带日志。
- 不提供命令执行、服务重启、SIM 切换等写操作。
- 不开放跨域访问，静态资源全部本地化。
- 禁止访问 Docker Socket，直接读取 systemd 状态。

## 7. systemd 自启动

假设最终编译的 Agent 为 `/usr/local/bin/grusmon`。

创建运行用户：

```bash
sudo useradd --system --no-create-home \
  --shell /usr/bin/nologin grusmon
```

创建 `/etc/systemd/system/grusmon.service`：

```ini
[Unit]
Description=Mi 9 SE System Monitor
After=network.target dbus.service

[Service]
Type=simple
User=grusmon
Group=grusmon
SupplementaryGroups=systemd-journal

ExecStart=/usr/local/bin/grusmon --config /etc/grusmon/config.toml

Restart=on-failure
RestartSec=5

StateDirectory=grusmon
WorkingDirectory=/var/lib/grusmon

NoNewPrivileges=true
PrivateTmp=true
ProtectSystem=strict
ProtectHome=true
ProtectKernelTunables=true
ProtectKernelModules=true
ProtectControlGroups=true

MemoryMax=64M
CPUQuota=10%
TasksMax=64

[Install]
WantedBy=multi-user.target
```

`systemd-journal` 组允许读取系统日志，权限范围较广。后续可将基带日志监听拆成单独的受限服务。

非 root 用户需要确认 `ping`、`iw` 和 ModemManager 查询权限，按真机测试结果配置最小必要权限。

启动：

```bash
sudo systemctl daemon-reload
sudo systemctl enable --now grusmon
systemctl status grusmon
journalctl -u grusmon -f
```

## 8. 配置文件设计

`/etc/grusmon/config.toml`

```toml
[server]
listen = "127.0.0.1:8787"
name = "Mi 9 SE"
interval = 2
idle_interval = 10

[network]
interfaces = ["wlan0", "rmnet_data0"]
wifi = "wlan0"
ping_target = "223.5.5.5"
ping_interval = 5
ping_timeout = 2
ping_samples = 60

[modem]
enabled = true
discover = true
interval = 15
remoteproc = "auto"

[thermal]
discover = true
warning = 70
critical = 85

[battery]
enabled = true
warning_temp = 40
critical_temp = 45

[services]
units = [
  "magpie.service",
  "mihomo.service",
  "ModemManager.service",
  "docker.service",
  "tailscaled.service"
]

[storage]
path = "/var/lib/grusmon"
flush_interval = 600
```

接口名、温度传感器和 remoteproc 自动识别失败时，允许手动指定。

## 9. 实现步骤

### 第一步：安装依赖并确认硬件支持

```bash
sudo pacman -S --needed \
  modemmanager iw iputils iproute2 tailscale

sudo systemctl enable --now ModemManager tailscaled

mmcli -L
mmcli -m 0 -K
iw dev
ip -br link

grep -H . /sys/class/thermal/thermal_zone*/type
grep -H . /sys/class/remoteproc/remoteproc*/name
ls /sys/class/power_supply/
```

### 第二步：开发 Agent

```text
grusmon/
├── main.go
├── go.mod
├── config.toml
├── collector/
│   ├── system.go
│   ├── network.go
│   ├── ping.go
│   ├── modem.go
│   ├── wifi.go
│   ├── thermal.go
│   ├── battery.go
│   ├── services.go
│   └── crash.go
├── api/
│   ├── http.go
│   └── stream.go
├── storage/
│   ├── ring.go
│   └── persist.go
└── web/
    ├── index.html
    ├── style.css
    └── app.js
```

### 第三步：交叉编译 ARM64

在开发电脑上执行：

```bash
CGO_ENABLED=0 GOOS=linux GOARCH=arm64 \
  go build -trimpath -ldflags="-s -w" -o grusmon .
```

### 第四步：部署并验证

```bash
sudo install -m 755 grusmon /usr/local/bin/
sudo install -Dm644 config.toml /etc/grusmon/config.toml

sudo systemctl daemon-reload
sudo systemctl enable --now grusmon

curl http://127.0.0.1:8787/healthz
curl http://127.0.0.1:8787/api/v1/status

sudo tailscale serve --bg http://127.0.0.1:8787
```

检查资源消耗及监听地址：

```bash
systemctl show grusmon \
  -p MemoryCurrent -p CPUUsageNSec -p TasksCurrent

ss -lntp | grep 8787
```

## 10. 建议开发优先级

| 阶段 | 内容 |
|---|---|
| P0 | 系统资源、网速、温度、电池、服务状态、Tailscale 访问 |
| P1 | 双卡、WiFi、信号质量、延迟丢包条 |
| P2 | 基带 Crash 监听、历史曲线、月流量统计 |
| P3 | 异常通知、温度告警、外部离线检测 |

**建议优先验证双卡信号、基带崩溃日志、电池驱动这三项。** 它们最依赖小米 9 SE 当前主线内核及固件的适配程度。

另外，纯本机监控在手机彻底死机或断网后无法主动报告离线。若后续需要可靠的离线告警，可在另一台常在线的 Tailscale 节点部署轻量心跳检测器。

以上为可落地的设计及部署模板，`grusmon` 是拟开发的程序名称，尚未实现或经过真机验证。