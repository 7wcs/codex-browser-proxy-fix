# Codex Windows 浏览器代理修复工具

本工具为 Windows 上 Codex 浏览器自动化连接问题提供一个可回滚的用户级代理启动器。适用于已有可用本机 HTTP 代理、但 Codex 的 Node REPL 浏览器连接没有正确使用该代理的情况。

它不是所有浏览器错误的通用补丁。尤其是 IAB 标签归属、浏览器会话绑定、账号授权或客户端自身缺陷，不保证能通过本工具修复。

## 已验证范围

在一台 Windows 电脑的 Microsoft Store 版 Codex **26.1120.6357.0** 上，修复后已完成真实工坊页面的读取、点击及再次读取。验证覆盖该机器和该版本，不代表所有 Windows、Codex 版本、浏览器环境或网络均适用。

修复机制是通过用户环境变量 `CODEX_NODE_REPL_PATH` 指向启动器，为其启动的官方 Node REPL 设置 HTTP 代理和 `NODE_USE_ENV_PROXY`。启动器保留原有调用参数和权限；转发标准输入时按换行刷新，避免等待整段输入结束而造成握手超时。它不修改 Codex 程序文件，不自行替换官方 Node REPL，不打开 TUN，不扩大系统权限。

## 使用前准备

- Windows x64、Windows PowerShell 5.1 或 PowerShell 7，以及系统自带的 .NET Framework 4.x C# 编译器。
- 本版自动发现仅支持 Microsoft Store/MSIX 安装的 Codex；非 Store 和 ARM64 未适配。
- 已安装、可以正常启动的 Codex；其官方 Node REPL 组件可被诊断脚本定位。
- 一个已经启动、可以使用的本机 **HTTP 代理**。请填写真实 HTTP 监听地址，不要把 SOCKS 端口当作 HTTP 端口。
- 在资源管理器解压整个工具目录，保留 `Repair.ps1` 及同目录配套文件；不要只复制本说明。

下例中的 `http://127.0.0.1:7897` 是示例地址，需按自己的代理软件实际设置调整。它不表示工具会安装或启动代理服务。

## 推荐操作

先保存工作并**完全退出 Codex**，再从独立的 PowerShell 窗口进入本工具目录。已有 Codex 进程不会自动重新读取用户环境变量。

```powershell
.\Repair.ps1 -Action Diagnose -ProxyUrl http://127.0.0.1:7897
```

查看诊断结果，确认代理可用、官方组件已找到，且当前问题符合工具范围。再安装：

```powershell
.\Repair.ps1 -Action Install -ProxyUrl http://127.0.0.1:7897
```

默认安装位置为 `%LOCALAPPDATA%\CodexBrowserProxyFix`。需要指定其他位置时：

```powershell
.\Repair.ps1 -Action Install -ProxyUrl http://127.0.0.1:7897 -InstallDir "$env:LOCALAPPDATA\CodexBrowserProxyFix"
```

运行自检：

```powershell
.\Repair.ps1 -Action Test -ProxyUrl http://127.0.0.1:7897
```

随后重新打开 Codex，并执行真实浏览器验收。自检通过不能代替真实页面操作验收。

若已存在其他 `CODEX_NODE_REPL_PATH`，默认拒绝覆盖。审查旧值后，确实需要替换时给 Install 增加 `-ReplaceExisting`；旧值会被备份，回滚时恢复。不得在 Codex 正在使用的安装目录中覆盖编译运行中的启动器。

`Test` 使用安装时保存的代理地址，测试/回滚时不需要重新传 `-ProxyUrl`。`Diagnose` 的地址参数只用于 TCP 端口探测，不验证 HTTP 协议或 TLS。安装目录应是本用户管理的空目录；失败安装保留 staged 记录和源码，环境变量不启用，可用 Test 诊断或改用新空目录重试。

工具只持久修改用户级 `CODEX_NODE_REPL_PATH`，不持久修改 HTTP_PROXY、HTTPS_PROXY 或全局 Codex 配置。安装记录保存旧覆盖路径；它属于本机数据，不要随分享包分发。

如果本机执行策略阻止脚本，优先核对下载来源、文件内容及组织策略；不要永久放开整机执行策略。若设备由组织管理，应遵守其脚本策略。

## 重启后如何验收

1. 在新启动的 Codex 中打开一个允许访问的普通页面，先确认能读到页面文字。
2. 点击一个可逆、低风险的页面控件，例如切换栏目或展开说明。
3. 再次读取页面，确认文字或状态与实际点击一致。
4. 如原故障发生于特定站点，在普通页面通过后，再验证该站点；登录和身份认证仍由本人完成。

不要仅凭“浏览器窗口出现”“代理端口能连接”或“脚本自检通过”判断问题解决。仍有归属或会话错误时，参阅 [TROUBLESHOOTING.md](TROUBLESHOOTING.md)。

## 回滚

先完全退出 Codex，然后在工具目录运行：

```powershell
.\Repair.ps1 -Action Rollback
```

安装时指定过 `-InstallDir` 的，回滚也传入同一目录：

```powershell
.\Repair.ps1 -Action Rollback -InstallDir "$env:LOCALAPPDATA\CodexBrowserProxyFix"
```

查看脚本给出的回滚结果，再重新启动 Codex。不要在运行回滚之前直接删除安装目录，否则可能留下指向不存在启动器的用户环境变量。若工具提示原值无法恢复，请按故障排查文档检查，不要覆盖其他人或其他工具设置的环境变量。

## 分享与维护边界

- 分享工具源文件和说明即可；不要分享个人安装目录、账号信息、Cookie、登录令牌、代理订阅或未经脱敏的诊断输出。
- 只使用自己有权使用的网络、账号及页面。本工具不提供账号代理、共享登录，也不用于绕过平台认证、访问限制或组织策略。
- 不需要向工具提供账号密码。平台登录、验证码、实名与授权仍在官方界面完成。
- 代理停止或端口变更时，已配置启动器也可能失效；更新配置或回滚后再验证。
- Codex 升级后须重新运行诊断和真实页面验收；官方组件路径、启动方式与所用 Node 的环境代理支持均可能变化。
- 本工具不是 OpenAI 官方发布或支持的产品，不保证长期兼容。保留原程序并提供回滚路径，比直接修改 Store 应用文件更便于维护。

## 参考资料

以下为相关问题讨论和官方接入文档，供排查背景使用；问题编号本身不是本工具适用于所有故障的证明。

- [openai/codex issue #62219](https://github.com/openai/codex/issues/62219)
- [openai/codex issue #44364](https://github.com/openai/codex/issues/44364)
- [openai/codex issue #52898](https://github.com/openai/codex/issues/52898)
- [openai/codex issue #42454](https://github.com/openai/codex/issues/42454)
- [Codex 官方 MCP 文档](https://developers.openai.com/codex/mcp/)

MCP 配置与本工具的 Node REPL 启动代理属于不同层面；安装任意 MCP 服务器并不自动修复浏览器连接。
