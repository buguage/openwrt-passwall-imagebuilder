# OpenWrt + PassWall 旁路由专用固件（ImageBuilder 方案）

给 Proxmox 虚拟机用的 x86/64 旁路由镜像：官方 OpenWrt 内核与基础系统 +
自己从源码编译的 PassWall，核心（xray-core / sing-box）用官方源包。

## 信任面

| 组件 | 来源 |
|---|---|
| 内核、基础系统、xray-core、sing-box | OpenWrt 官方 release（ImageBuilder，sha256 对官方 sha256sums 校验） |
| luci-app-passwall 及 chinadns-ng、dns2socks、tcping、geoview、geodata 等非官方依赖 | 本仓库 Actions 用官方 SDK 从上游源码编译，feed 钉住 commit（见 build.sh 的 PASSWALL_COMMIT / PASSWALL_PACKAGES_COMMIT） |
| 第三方预编译包 / 第三方软件源 | 不使用 |

## 构建

GitHub Actions → Build OpenWrt PassWall bypass-router image → Run workflow。
产物在该次运行的 Artifacts 里；打 tag（如 `v25.12.7-1`）会同时发 Release。

本地构建（Linux x86_64）：`./build.sh`，产物在 `out/`。

## 镜像预置

- LAN 静态 IP `192.168.8.252`，网关/DNS 指向主路由 `192.168.8.253`
  （网段不同改 `files/etc/uci-defaults/99-bypass-router` 前三行再构建）
- DHCP / IPv6 通告关闭，不与主路由抢
- PassWall 规则自动更新关、GitHub Proxy 空（加固口径）
- rootfs 分区 512MB

## 使用

1. Proxmox 建 VM：单网卡 VirtIO 桥接 LAN，内存 1–2GB，
   磁盘导入 `*-generic-ext4-combined-efi.img.gz`（UEFI）或
   `*-generic-ext4-combined.img.gz`（BIOS），先打快照。
2. 开机后浏览器开 `http://192.168.8.252`，设 root 密码。
3. PassWall 里加节点、开主开关；订阅自动更新保持关，手动更新。
4. 客户端网关和 DNS 改为 `192.168.8.252`（或主路由 DHCP 下发）。

## 升级

改 build.sh 里的 OPENWRT_VERSION / 两个 COMMIT，重新构建，
在 LuCI 里 sysupgrade 或 PVE 里换磁盘镜像；配置先备份
（`/etc/config/passwall` 含节点凭据，按密钥保管）。
