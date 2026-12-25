# mous-mi9

把小米 Mi 9 SE（代号 **grus**，骁龙 712 / SDM712）刷成一台纯无头 Linux 服务器：
主线内核 + Arch Linux ARM，固件内置 [magpie](https://github.com/yetone/magpie-releases)
模型池网关，基带收短信转发 Telegram，屏幕只当维修口。

> ⚠️ **风险警告**：本项目会**擦除 dtbo 分区、清空 userdata**，安卓将无法启动。
> 刷机前必须全分区只读备份并校验；回滚靠 fastboot 恢复备份的 dtbo + 原 boot + 清 userdata。
> 操作不当可能变砖，后果自负。需要已解锁 Bootloader。

## 硬件

- Xiaomi Mi 9 SE（grus），SDM712（2×A75 + 6×A55），6GB RAM，64GB UFS，单槽
- 面板 ea8076，触摸 Goodix gt9889（主线暂无驱动，无头定位可接受）
- 基带 WCN3990 Wi-Fi/蓝牙 + LTE modem，双卡槽（DSDS）

## 状态（2026-12-26 实机验证）

- ✅ 主线内核 7.3.7（sdm670-mainline 树 / postmarketOS 内核包）+ 自写 grus 设备树
- ✅ Arch Linux ARM rootfs 写 userdata，只刷 boot，dtbo 擦除常态化
- ✅ 冷启动全自动：USB gadget 网卡（172.16.42.1）、SSH、systemd 服务自启
- ✅ Wi-Fi ath10k 扫网；基带 idle 600s 后自动切槽 provisioning 注册 LTE
  （开机早期强行 online 会触发 modem crash，必须先 idle 数分钟，见 `overlay/.../register.sh`）
- ✅ rmtfs（补丁版，支持 modem_fsg_oem 分区）+ tqftpserv + QRTR 服务齐全
- 🚧 ModemManager net port 识别（短信转发脚本已备，见 `sms-forward.sh`）
- 🚧 magpie / mihomo / Tailscale / Docker 配置首启后经 SSH 导入（密钥不烤镜像）
- 🚧 限充 80% 充电节点验证、双卡 Secondary provisioning 实测

## 仓库内容

| 路径 | 说明 |
|---|---|
| `dts/` | grus 主线设备树（以 pyxis DTS 为底改，见致谢） |
| `initramfs/` | init（USB gadget 先行 → 挂 userdata → switch_root）、probe 调试脚本、ncshell 救援 shell 源码 |
| `overlay/` | rootfs overlay：systemd units、modem/Wi-Fi/注册/短信/限充脚本、网络与 sshd 配置 |
| `scripts/` | rootfs 构建、boot.img 打包脚本 |
| `docs/SPEC.md` | 规格书 |

**不进仓库**：modem/adsp 等厂商固件、rootfs 镜像、boot.img、分区备份——
固件请从自己手机的 modem 分区提取（`.mdt`+`.b*` 分段用 pil-squasher 合并成 `.mbn`，
Wi-Fi board 文件由 `bdf_ipa.bin` 经 bdencoder 生成，variant=`Xiaomi_grus`）。

## 刷机流程概要

1. 全分区只读备份 + sha256 校验（尤其 boot/dtbo/vbmeta/modem/persist/modemst）。
2. 提取 modem 分区固件，合并分段，备齐 `qcom/sdm712/grus/` 固件目录。
3. 构建 boot.img（主线内核 + grus dtb + initramfs），先 `fastboot boot` 内存启动验证
   （ABL 拒绝时需先 `fastboot erase dtbo`，与 pyxis 先例一致）。
4. 构建 Arch rootfs（`scripts/build-rootfs.sh`，注入自己的 SSH 公钥），
   `fastboot flash userdata` + `fastboot flash boot`，dtbo 保持擦除。
5. 首启经 USB gadget SSH 登录，导入 magpie 配置与 `secrets.env`（见 overlay 示例）。

关键经验（血泪）：xz ramdisk 会挂死只用 gz；小 ramdisk boot 镜像被 ABL 拒绝，
initramfs 以全量版为底；systemd 首启前先预置 gadget 救援通道；
rootfs 文件权限必须正常（2770 会让 sshd 拒 root 公钥）；
tqftpserv 新版把固件路径映射到 `/lib/firmware/<remoteproc 固件目录>/`。

## 致谢

本项目站在大量上游工作之上，完整名单见 [CREDITS.md](CREDITS.md)。

## License

本仓库自有代码 MIT（见 LICENSE）；上游组件各自许可证（内核 GPL-2.0 等）。
