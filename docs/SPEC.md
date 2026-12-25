# mous-mi9 定制固件规格（Jeffrey 2026-12-25 03:41-03:43 提问式定制）

- 定位：纯无头服务器，屏幕只当维修口（SSH/电源键唤醒 Hyprland）
- 底座：主线内核（sdm670-mainline 为底，grus 设备树自写，参考 pyxis 主线 DTS + kyasu 下游 grus DTS）+ Arch Linux ARM（Omamobile 路线）
- 预装（mous 按最优选）：magpie（模型池网关，固件内置）+ Alma Server（harness）+ 短信转发 + mihomo + Tailscale + Docker，全部 systemd 自启+看门狗
- 模型：不跑本地模型；magpie 池化外部 provider，故障自动切换；密钥不烤进镜像，首启经 SSH 导入加密备份到配置分区
- 短信：ModemManager 收短信 → 转发 Telegram，验证码单独提取置顶
- 电源：插电常开，限充 80%，无头省电
- 数据：手机无重要数据，userdata 可清空；刷前仍做全分区只读备份+校验和防砖
- 主机名：mous-mi9
- 刷机路径：fastboot boot 内存启动验证 → 只刷 boot + rootfs 写 userdata，dtbo 按需处理，fastboot 兜底回滚
