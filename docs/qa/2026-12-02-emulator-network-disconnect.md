# 26.0 模拟器断网能力调查（2026-12-02）

## 环境

- 隔离模拟器：`Codex_Rss_Acceptance`，HarmonyOS 7.0.0(26.0.0)，hdc `127.0.0.1:5557`。
- 模拟器程序：`HarmonyOS Emulator :26.0.0.402`。未操作真机或共享的 `Pura X View` 模拟器。

## 实际检查

1. 隔离模拟器的 `eth0` 保持 `10.0.2.15` 且处于 UP；关闭 Wi-Fi 只影响 `wlan0`。这与先前 `ping 1.1.1.1` 在关闭 Wi-Fi 后仍成功的记录一致。
2. `Emulator -help` 列出的场景模拟包含旋转、亮灭屏、传感器、截图、UI 操作等，没有网络断开命令。
3. hdc shell 的普通 `shell` 用户无法访问 `/system/bin/ip`、`/system/bin/ifconfig` 和 `/system/bin/iptables`，也无法取得 root 权限；不能通过该账户切断虚拟以太网。
4. DevEco Studio 设备管理器列出此实例，但显示“找不到系统镜像文件，请重新下载”；正在运行的独立模拟器窗口未出现在当前桌面自动化的应用列表中，因此未能核对其扩展菜单中的网络控件。没有执行可能影响其他实例或主机网络的系统级断网操作。

## 结论与后续验收

[DevEco Studio 26.0.0 版本说明](https://developer.huawei.com/consumer/en/doc/doccenter-release-notes/deveco-studio-new-features-2600/)声明模拟器新增网络断开模拟；[旧版网络说明](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides-V13/ide-emulator-access-network-V13/)则称虚拟以太网始终连接。当前实例没有取得可操作的断网入口，**不能据版本说明认定整机断网验收通过**。

后续在可见的 26.0 模拟器扩展菜单中找到断网控制后，先记录断网前后 `eth0`、默认路由、外网访问结果，再做“下载正文与图片 → 断网重启 → 离线阅读 → 备份恢复 → 恢复联网重试”完整链路。若仍无法控制虚拟以太网，按 TODO 的集中设备验收项处理，明确区分源站停服与整机断网。
