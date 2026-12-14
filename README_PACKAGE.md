# DeskSaw / Sakura 桌面宠物项目

这是一个 Godot .NET 项目。压缩包包含完整源代码、场景、脚本、素材和插件。

## 运行环境

- Windows 电脑
- Godot **4.7.2 .NET / Mono 版**
- .NET SDK **8.0.30**（项目要求的版本）

请下载并安装 Godot 的 .NET 版本，不要使用普通 Standard 版本：

https://godotengine.org/download/archive/4.7.2-stable/

## 运行项目

1. 解压整个 ZIP 到一个普通文件夹，例如 `D:\DeskSaw`。
2. 打开 Godot 4.7.2 .NET。
3. 点击 **Import / 导入**，选择解压后的 `project.godot`。
4. 等待项目扫描完成。
5. 点击右上角运行按钮，或按 `F6` / `F5` 运行项目。

## 操作方式

- 左键点击小樱：互动、抚摸
- 按住左键拖动：移动小樱
- `F2`：打开聊天窗口
- `F3`：切换休眠 / 唤醒
- `F1`：打开原有控制台

## 可选：启用 Ollama 对话

如果需要使用聊天功能，请另外安装 Ollama，并在终端执行：

```text
ollama pull llama3.2
ollama serve
```

默认服务地址是 `http://127.0.0.1:11434`，默认模型是 `llama3.2`。不使用聊天功能时，项目仍可直接运行。

## 导出 EXE

在 Godot 中打开 **Project > Export**，选择 `Windows Desktop`，安装对应的 Windows Export Templates 后导出即可。

本压缩包是完整工程源码包，不要求另一台电脑安装本项目的 NuGet 缓存；首次打开时 Godot 可能需要等待导入和 C# 项目初始化。

## 说明

- 不要只复制 ZIP 内的单个文件，运行时请保留整个项目目录结构。
- `.godot` 缓存目录不在压缩包中，Godot 会在另一台电脑首次打开时自动重新生成。
