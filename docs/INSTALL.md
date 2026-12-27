# 安装与更新 BarFold

预编译的 `arm64.dmg` 适用于 Apple Silicon（M 系列）Mac，最低系统版本为 macOS 14。Intel Mac 可按下方步骤从源码构建。不同 macOS 版本能提供的菜单栏图标信息有所不同，具体限制见同版本 README。

## 安装或覆盖更新

1. 从 [BarFold Releases](https://github.com/JavaArthur/BarFold/releases) 下载与你的 Mac 芯片匹配的 DMG。
2. 如果正在使用旧版，右键点击菜单栏里的 BarFold 按钮，选择“退出 BarFold”。
3. 打开 DMG，将 `BarFold.app` 拖到 `Applications`。覆盖更新时选择“替换”。若旧版装在个人的“应用程序”文件夹，请在原位置替换，避免留下两份。
4. 推出磁盘映像，从“应用程序”启动 BarFold。入口位于屏幕顶部的菜单栏，右键可打开设置。

右键点击入口，选“管理图标”。悬停查看名称，直接拖到目标池。也可切换到左上角的列表，从左侧图标或名称拖到目标列。点“完成并收起”退出整理。

macOS 27 的首次跨区拖放或选择分区会弹出系统文件选择器。选择「com.apple.MenuBar.plist」，BarFold 会继续同步这一次操作。若没有定位到文件，可在选择器按 ⇧⌘G 输入 ~/Library/Group Containers/com.apple.MenuBar/Library/Preferences/com.apple.MenuBar.plist。只需这一份布局文件，不需要完全磁盘访问，也无需允许发送操作事件。

取消选择仍会保留 BarFold 内的分组，可在权限页重新连接。图标上的 ⓘ 表示实际菜单栏位置与分组不同，点选当前分区可以再次同步。时钟、控制中心等固定项目仅在 BarFold 中分组。macOS 14 至 26 可以在 BarFold 保存分组，需要改变系统位置时使用 ⇧ 点击入口进入手动整理。

此构建使用 ad-hoc 签名，未经 Apple 公证。如果系统阻止首次打开，请先确认下载来源与校验值。确认可信后，可在“系统设置 → 隐私与安全性”中针对 BarFold 选择“仍要打开”。无需关闭系统安全保护。

配置文件位于 `~/Library/Application Support/BarFold/config.json`。更新时保留该文件即可。若升级后某项操作不可用，可在“隐私与安全性”检查 BarFold 的对应授权。

## 可选权限

- **辅助功能**用于识别图标、打开原菜单和核实位置。仅在需要这些操作时授权。
- **已开启却没有生效**时，在“管理图标”里点“重新检测”。若仍未生效，点“定位应用”核对运行版本和路径。更换 ad-hoc 签名后，macOS 可能仍按旧签名校验。若移除再添加后仍然无法读取，先确认没有运行其他副本。
- **屏幕录制**仅用于单个图标窗口的缩略图。截图保存在内存中。修改授权后，按系统提示重新启动应用。

## 重置单项授权

仅在确认辅助功能旧记录失效时，由本人决定是否重置。先安装要使用的最终版本，再在终端执行下面的命令。此操作会撤销当前用户对 BarFold 的辅助功能授权，之后需要本人在系统设置重新允许。不清除其他应用或屏幕录制记录。

```sh
/usr/bin/tccutil reset Accessibility cn.aichanning.BarFold
```

在“隐私与安全性 → 辅助功能”点加号，选取当前安装的 BarFold，开启后返回应用。若应用安装在个人“应用程序”文件夹，可以在文件选择框按 ⇧⌘G，输入 `~/Applications/BarFold.app`。无需开启屏幕录制来列出图标。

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
