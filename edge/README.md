# Edge 厂商接入

`edge/` 收纳厂商 SDK、接入文档、Android Edge 应用和 Windows 示例。设备空间、配对、加密连接和权限使用 Core 的共享协议。

```text
edge/
  sdk/                       手写 Rust SDK，独立 Cargo workspace
    src/                     厂商入口、本地 agent、可选 HTTP 模型适配
    contract/                设备服务和聊天展示协议
    node/                    设备服务分发和共享 Peer runtime 适配
    proxy/                   手写设备服务客户端
    scene/                   可选的有界场景渲染
  docs/                      接入、架构和验收说明
  boards/
    android_phone/           Android Edge APK：原生表情、配对与空间接入
    headless_sensor/         Windows 无屏传感器与本地 agent 示例
```

[Android phone Edge](boards/android_phone/README.md) 直接装配 Edge SDK，使用独立原生界面，兼容 Android 5.0 和 32/64 位 ARM。[无屏传感器](boards/headless_sensor/README.md) 在 Windows 上演示自定义设备服务与本地 agent，不是分发产品。

SDK 默认没有第三方依赖。`space`、`http-agent`、`scene` 分别提供设备空间接入、模型工具调用和可选显示能力。SDK 不要求 SQL、JavaScript、工具包执行器或本地模型引擎。

| 要做的事 | 文档入口 |
| --- | --- |
| 选择 SDK 功能并创建厂商产品 | [厂商接入指南](docs/manufacturer-guide.md) |
| 查看 crate 配置和 SDK 检查命令 | [SDK 说明](sdk/README.md) |
| 理解 Edge、Core、Host 和权限的边界 | [架构说明](docs/architecture.md) |
| 运行回归与设备验收 | [验收说明](docs/acceptance.md) |
