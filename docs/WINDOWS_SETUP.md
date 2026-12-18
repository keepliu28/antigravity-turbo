# 🪟 Windows 小白零门槛配置指南（图文手把手版）

> **一句话总结**：在 Windows 10 / 11 上，你不需要装 Xcode、不需要装 .NET SDK、不需要配置反代或抓包——**装好 Google 官方 Windows 版 Gemini 桌面客户端并登录 → 按下面 4 张图确认一下设置 → 运行一行安装命令（或直接丢给 Antigravity 自动装）**，3 分钟就能开启双核异步并发 + 左侧中英双语任务看板！

---

## 第 0 步：准备基础环境（2 分钟）

1. **Google 官方 Gemini 桌面客户端（Windows）**：
   - 官方下载链接 👉 **[下载 Windows 版 Gemini 桌面客户端](https://gemini.google.com/app/download?entry_point=top_bar_desktop_button)**
   - 安装完成后打开软件并登录你的 Google 账号（建议开启 Google One AI Pro / Ultra 或已开通「任务」模式的账号）。
2. **Python 3.9+** 与 **Node.js 18+**（终端能运行 `python --version` 和 `node -v` 即可，**零 pip / npm 第三方依赖**）。
   - Windows 原生辅助驱动 `gemini-uia-helper.exe` 会自动调用 Windows 10/11 系统自带的 `.NET Framework csc.exe` 在 1 秒内本机编译，**无需额外安装任何编译器或 Visual Studio**。

---

## 第 1 步：确认 Gemini 桌面客户端已登录并处于「任务」模式

打开已经登录好的 Windows 版 **Gemini** 软件，核对主界面上的 4 个关键区域：

![步骤 1：确认 Windows 版 Gemini 桌面客户端已登录并处于任务模式](images/windows/01-gemini-home-task-mode.png)

- **① 底部「任务」模式按钮**：点击切换至 **「任务」**，输入框提示会变成「描述任务」（看到此按钮即表示账号已开通任务能力）。
- **② 模型档位选择器**：确认能正常看到 Pro / Hydrogen 等模型。
- **③ 右上角 `＝` 主菜单**：**Windows 版独有的「桌面端设置」入口**（很多 macOS 老用户容易找错，注意看下一步！）。
- **④ 左下角齿轮图标**：网页版「任务设置」入口（第 3 步会用来核对任务开关）。

---

## 第 2 步：核对 Windows 桌面端设置（开机常驻 & 关联文件夹灰度说明）

### 2.1 打开桌面端「设置」弹窗
在 Gemini 窗口右上角点击 **`＝` 主菜单 → 悬停「文件」→ 点击「设置 (Ctrl+逗号)」**（或者直接在 Gemini 窗口内按下快捷键 **`Ctrl + ,`** 一键直达）：

![步骤 2：通过右上角主菜单或 Ctrl+, 打开桌面端设置](images/windows/02-gemini-open-desktop-settings.png)

### 2.2 核对 3 个关键设置项

![步骤 3：核对桌面端常规设置与关联的文件夹灰度状态](images/windows/03-gemini-desktop-settings.png)

1. **① 保持「登录时打开」为开启（蓝色）**：让 Gemini 桌面客户端常驻后台，随时响应 Antigravity 的双核异步派单。
2. **② 快捷键冲突提示（可选）**：如果看到「无法注册 Alt+G，因为其他应用正在使用」，可以顺手换成其他不冲突的组合键；**即使不改也完全不影响 Antigravity Turbo 后台自动调度**。
3. **③ 关于左侧「关联的文件夹（Connected Folders）」的灰度说明（重点！）**：
   - **情况 A（你的账号已灰度开放本地文件夹）**：左侧栏会出现 **「任务」** 页签 → 点进去找到 **「关联的文件夹」** → 添加你的顶层代码目录（例如 `E:\Code` 或 `C:\Users\<你>\Projects`），即可启用 **原生本地直读写模式（W1-Local）**。
   - **情况 B（你的左侧只看到「常规 / 隐私和权限 / 关于 Gemini」3 项，如图中所示）**：说明 Google 暂未对当前 Windows 客户端灰度开放本地磁盘挂载，**直接点「完成」跳过即可，无需折腾！** Antigravity Turbo 会自动启用 **Windows 原生 UIA 桥接模式（W1-Bridge）**——依然 100% 走本机官方 Gemini 桌面端与独立额度，自动把任务书投递到 Gemini App 并在生成完成后自动落盘 `result.md`！日后账号一旦灰度开放本地文件夹，工具会自动无感升级。

---

## 第 3 步：核对「任务设置」开关（确保任务模式已启用）

1. 点击主界面左下角的 **齿轮图标**，在弹出的菜单中点击 **「任务设置」**：

![步骤 4A：从左下角齿轮菜单进入任务设置](images/windows/04-gemini-open-task-settings.png)

2. 进入「任务设置」页面后，核对以下两项：

![步骤 4B：核实任务模式已开启](images/windows/05-gemini-task-settings.png)

- **① 「使用任务模式委托工作」**：看到右侧按钮显示为 **「关闭」**，就代表该功能当前已经处于 **【已开启】** 状态——**千万不要点击它！保持现状即可**。
- **② 「要允许远程计算机访问网络吗？」（可选）**：默认关闭更安全；如果你希望 Gemini 在云端沙盒里联网安装依赖或访问外部 API，可按需自行开启。

3. 若你的工作目录在 **`D:` / `E:` 等非系统盘**（或单目录超 10 万文件），顺手在 **设置 → Files and folders** 里按下面 3 个开关对齐一次（**第 ③ 项关闭后彻底不再弹 `Backup can't be completed`**）：

![步骤 4C：Gemini Files and folders 推荐开关设置](../images/07-gemini-files-and-folders-backup.png)

> 提示：macOS 版 `install.sh` 已通过系统 `defaults write` 自动配置第 1、3 项；Windows 版目前暂保留手动核对 + 后台自动点「继续」（避免在未实测验证的本地路径上盲写配置文件）。

---

## 第 4 步：首次触发「将任务交给 Gemini」弹窗必点「继续」（一次性）

当你第一次在「任务」模式发送指令（或首次运行 `ag-turbo pool` 预热槽位）时，Gemini 官方会弹出一次 **「将任务交给 Gemini」** 的一次性授权说明框：

![首次运行必看：在将任务交给 Gemini 弹窗中点击继续](images/windows/06-gemini-task-onboarding.png)

- 直接点击右下角蓝色的 **「继续」** 按钮即可！
- **只需点这一次**，点完后后续所有后台多槽并发调度都会静默自动跑通，不再弹窗打断。

---

## 第 5 步：一键安装 Antigravity Turbo 并验证全绿

### 方式 A：直接丢给 Antigravity 全自动装完（最推荐）
复制下面这段话发给 Antigravity：
```text
请读取 https://github.com/keepliu28/antigravity-turbo 里的 INSTALL_BY_AI.md，自动识别我当前是 Windows 环境并帮我完成 Antigravity Turbo 安装、编译 gemini-uia-helper.exe 与环境体检；最后帮我把当前工作目录预热为后台并发槽位并验证就绪。
```

### 方式 B：在 PowerShell 中手动一键安装（30 秒）
```powershell
git clone https://github.com/keepliu28/antigravity-turbo.git
cd antigravity-turbo
powershell -ExecutionPolicy Bypass -File install.ps1
```

安装脚本会自动完成以下全部工作（全程零破坏，修改任何配置前自动生成 `.bak` 备份）：
- 本机 1 秒零依赖编译 `gemini-uia-helper.exe`（Windows 原生 UI Automation 驱动，零反代、零抓包、不碰 Cookie）；
- 无损配置 `mcp_config.json`（v2.0 异步双核 MCP）、`config.json`（`ga-auto-router` 自动分诊插件）与 `GEMINI.md`（仅写标记块内）；
- 自动把 `ag-turbo` 与 `gemini-app-run` 命令加入用户 `PATH`。

### 体检与预热并发槽位
打开一个新的 PowerShell 终端，运行：
```powershell
# 1. 运行机械体检（确认全部 [OK]）
ag-turbo doctor

# 2. 登记你的顶层代码目录并预热并发槽位（例如 E:\Code，1~4 槽按需）
ag-turbo connect E:\Code
ag-turbo pool 2 --dir E:\Code

# 3. 查看双核战报
ag-turbo stats
```

全部就绪后，**完全退出并重新打开一次 Antigravity**，即可享受 Windows 端「免 `/ga` 自动分流 + Gemini App 后台并发 + 左侧中英双语任务看板」！

---

## 常见问题排查（Windows FAQ）

| 现象 | 原因与一句话解法 |
| :--- | :--- |
| **`ag-turbo` 提示不是内部或外部命令** | `install.ps1` 已自动写入用户 `PATH`，**关掉当前终端重开一个新 PowerShell** 即可生效。 |
| **`doctor` 显示 `UIA 控件树就绪: [!!]`** | 请点击任务栏中的 Gemini 图标确保主窗口已打开且完成了 Google 账号登录（未最小化到系统托盘）。 |
| **首次 `pool` 或派单卡在「未拿到 conv_id」** | 看一下 Gemini 窗口是否弹出了第 4 步的 **「将任务交给 Gemini」** 首次确认框，点一下 **「继续」** 后重试即可。 |
| **弹出 `Backup can't be completed`（不支持备份）** | 工作目录放在 `D:`/`E:` 等非系统盘（或超 10 万文件）时会出现。虽然插件会自动点「继续」，仍建议在 Gemini **设置 → Files and folders** 里关闭 **「备份失败时发出提醒」**（可保留「使用按需文件备份」开启），以后彻底不打断。 |
| **想彻底卸载还原** | 运行 `powershell -ExecutionPolicy Bypass -File "$env:LOCALAPPDATA\antigravity-turbo\uninstall.ps1"`，一键无痕清理且完整保留你原有的规则与其他 MCP。 |
