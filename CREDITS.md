# 引用与致谢 / Credits

mous-mi9 是把现成上游拼起来的工程，以下项目与个人是它能跑起来的前提，逐一致谢：

## 内核与设备移植

- **[sdm670-mainline](https://gitlab.com/sdm670-mainline/linux)** 社区——SDM670/710/712
  家族主线内核树，本项目内核与驱动的底座。
- **[postmarketOS](https://postmarketos.org)**——`linux-postmarketos-qcom-sdm670`
  内核包直接可用；[pyxis 维基页](https://wiki.postmarketos.org/wiki/Xiaomi_Mi_9_Lite_(xiaomi-pyxis))
  写明「必须先擦 dtbo 否则 ABOOT 拒绝主线内核」，省了大量试错。
- **Andrey Derkach**——grus 主线移植先行者：设备树在 sdm670-mainline
  [MR !14](https://gitlab.com/sdm670-mainline/linux/-/merge_requests/14) 评审中；
  其补丁邮件有真机验证，Wi-Fi board 文件
  [ath10k-firmware 投稿](https://lore.kernel.org/ath10k/20261204194722.449387-1-gabin278@gmail.com/T/)、
  lpass-lpi 保留引脚、FastRPC non-secure、充电中断等（见 lore.kernel.org）。
  本项目 DTS 的 Wi-Fi variant、保留 GPIO 等关键参数与他的实测一致。
- **pyxis（Mi 9 Lite）主线 DTS**（sdm670-mainline 树内 `sdm710-xiaomi-pyxis.dts`）——
  grus DTS 以它为底改 board-id/触摸/固件路径等差异。
- **[kyasu/android_kernel_xiaomi_sdm710](https://github.com/kyasu/android_kernel_xiaomi_sdm710)**
  ——下游 grus DTS 与硬件参数参考。

## 基带与协处理器用户态（linux-msm）

- **[rmtfs](https://github.com/linux-msm/rmtfs)**——modem EFS 远程文件系统服务
  （本项目在其上加了 modem_fsg_oem_1/2 分区映射补丁）。
- **[tqftpserv](https://github.com/linux-msm/tqftpserv)**——modem/WLAN 固件 TFTP 服务。
- **[qrtr](https://github.com/linux-msm/qrtr)**——Qualcomm IPC 路由用户态。
- **[pil-squasher](https://github.com/linux-msm/pil-squasher)**——把 `.mdt`+`.b*`
  分段固件合并成 remoteproc 可加载的 `.mbn`。
- **[ModemManager](https://modemmanager.org)** 与
  **[libqmi](https://www.freedesktop.org/wiki/Software/libqmi/)**——基带管理与 QMI 协议栈，
  短信转发基于它们。

## 系统与应用层

- **[Arch Linux ARM](https://archlinuxarm.org)**——rootfs 底座。
- **[Omamobile](https://github.com/omamobile/omamobile)**（及 Omarchy）——
  「Arch Linux ARM + 主线内核跑手机」路线启发；本项目是无头服务器变体。
- **[magpie](https://github.com/yetone/magpie-releases)**（yetone）——固件内置的
  模型池网关，池化外部 provider 故障自动切换。
- **[alma](https://github.com/yetone/alma)**（yetone）——agent harness，规格中预装项。
- **[mihomo](https://github.com/MetaCubeX/mihomo)**（MetaCubeX）、
  **[Tailscale](https://tailscale.com)**、**[Docker](https://www.docker.com)**——
  预装服务组件。

## 其他

- Alpine Linux 的 busybox/musl 栈（ModemManager/libqmi/qrtr 等包）用于 initramfs 与 rootfs 补件。
- Xiaomi 原厂固件分区（modem 等）为设备自带，版权归原厂商，本仓库不分发。

如有遗漏，欢迎开 issue 补上。
