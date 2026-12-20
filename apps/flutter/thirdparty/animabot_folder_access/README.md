# animabot_folder_access

主应用目录选择的统一入口（单选和多选）：

```dart
final folder = await AnimaBotFolderAccess.pickDirectory();
final folders = await AnimaBotFolderAccess.pickDirectories();
```

两者均支持 `initialDirectory`。取消分别返回 `null`、空列表；权限或平台不支持错误向调用方传播，不伪装成取消。

- Android：普通目录选择委托 file_selector，工作区目录可以通过 SAF 持久化授权。
- Windows：通过 file_selector 选择原生目录。
- 主应用不判断操作系统或发行渠道，也不直接调用 file_selector 的目录接口。文件输入同样复用这一注册实例；普通文件保存继续使用 file_selector。
- 返回值保留底层路径/URI，不进行 VFS 路径映射，也不代表远程主机拥有该路径或权限。

文件输入由同一个 `AnimaBotFolderAccessPlatform` 提供：

```dart
final inputs = await SelectedFileInput.pick(imagesOnly: false);
final input = await SelectedFileInput.fromXFile(file);
final snapshot = await SelectedFileInput.pickSnapshot();
```

主应用只读取名称、大小、可选持久来源及最多 1 MiB 的块，并负责关闭 owner。Android 适配器复用现有文件/快照输入通道；其来源描述只能由保留了 URI 授权的原生选择器返回。Windows 的选择委托已注册的 file_selector。URI/Blob 等没有可持久化来源的输入返回 `sourceJson == null`，上层按流式输入策略处理，不猜测原生路径。快照选择和释放复用 `openFileWithProgress`、`releaseFile`。
