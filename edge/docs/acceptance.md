# Edge 验收

## SDK 与共享协议

在 Windows 的仓库根目录运行：

```powershell
cargo test --locked --manifest-path edge/sdk/Cargo.toml --workspace --all-features
python -X utf8 edge/tools/check-sdk-dependencies.py
cargo test --locked --manifest-path core/Cargo.toml -p animabot-node-runtime -p animabot-peer-link
cargo test --locked --manifest-path hosts/common/animabot-host-native-scheduler/Cargo.toml --no-default-features -- --test-threads=1
```

SDK 测试覆盖设备协议、服务路由、有界场景渲染和本地 agent。依赖检查确认各可选功能不引入完整 Core、SQL、JavaScript 或本地模型引擎。共享测试覆盖配对、空间审批、路由、撤销与持久化。

## Windows 无屏示例

使用 [无屏传感器示例](../boards/headless_sensor/README.md)。先用 `--once` 验证固定传感器读数与本地 agent；再使用本机 Core 验证 TCP 监听、配对和加入空间。重启时应保留设备身份和配对记录。示例使用固定读数与本地模型桩，不验证实际传感器或模型质量。

## Android Edge 应用

按 [Android Edge 说明](../boards/android_phone/README.md)构建并安装 APK。检查设备可与 Core 正常配对、由独立审批加入空间，并在任务开始、完成、取消和断线重连后更新任务猫展示。报告应注明 Android 版本、ABI、构建版本和实际验证场景；SDK 测试或 APK 构建并不能替代真机验收。
