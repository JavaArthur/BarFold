# 安装与更新 BarFold

预编译的 `arm64.dmg` 适用于 Apple Silicon（M 系列）Mac，最低系统版本为 macOS 14。Intel Mac 可按下方步骤从源码构建。不同 macOS 版本能提供的菜单栏图标信息有所不同，具体限制见同版本 README。

## 安装或覆盖更新

1. 从 [BarFold Releases](https://github.com/JavaArthur/BarFold/releases) 下载与你的 Mac 芯片匹配的 DMG。
2. 如果正在使用旧版，右键点击菜单栏里的 BarFold 按钮，选择“退出 BarFold”。
3. 打开 DMG，将 `BarFold.app` 拖到 `Applications`。覆盖更新时选择“替换”。若旧版装在个人的“应用程序”文件夹，请在原位置替换，避免留下两份。
4. 推出磁盘映像，从“应用程序”启动 BarFold。入口位于屏幕顶部的菜单栏，右键可打开设置。

设置里的“看 10 秒演示”会用示例图标教你整理。点“开始整理”或按住 ⇧ 点击入口，按住 ⌘ 把图标拖到“← 折叠 ┃”左侧。有虚线时，放到两条线之间。点“✓ 完成”收起。虚线只在开启“始终隐藏”并进入整理时显示。

此构建使用 ad-hoc 签名，未经 Apple 公证。如果系统阻止首次打开，请先确认下载来源与校验值。确认可信后，可在“系统设置 → 隐私与安全性”中针对 BarFold 选择“仍要打开”。无需关闭系统安全保护。

配置文件位于 `~/Library/Application Support/BarFold/config.json`。更新时保留该文件即可。若升级后某项操作不可用，可在“隐私与安全性”检查 BarFold 的对应授权。

## 可选权限

- **辅助功能**用于识别图标、打开原菜单和移动图标。仅在需要这些操作时授权。
- **屏幕录制**仅用于单个图标窗口的缩略图。截图保存在内存中。修改授权后，按系统提示重新启动应用。

## 校验下载文件

将同一版本的 DMG、`BarFold-source.zip`、`INSTALL.md` 和 `SHA256SUMS.txt` 放在同一目录。在该目录打开终端，运行以下命令。三个文件均应显示 `OK`。

```sh
shasum -a 256 -c SHA256SUMS.txt
```

## 从源码构建

需要 Apple Command Line Tools 和 Swift 5.9 或更新版本。可用 `swift --version` 检查。下载发布附件 `BarFold-source.zip` 后，在下载目录执行以下命令。

```sh
unzip BarFold-source.zip
cd BarFold
swift run BarFoldCoreChecks
bash scripts/build-app.sh
```

将生成的 `dist/BarFold.app` 复制到“应用程序”后启动。若已有旧版本，请先退出再替换。
