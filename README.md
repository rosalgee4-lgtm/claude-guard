# Claude Guard

Claude Guard 为 macOS 上的 Claude Desktop（及 Claude Code CLI）提供专用代理入口，并用 LuLu / `sandbox-exec` 限制应用出站。服务持续核验 Clash Verge Rev / Mihomo 的代理出口，菜单栏提供启动、状态和自检入口。

支持两种 Clash Verge Rev 运行模式（均需开启 **TUN**）：
- **全局模式（Global）**：所有流量走 `GLOBAL` 策略组。
- **严格伪全局规则模式（Rule，推荐配合网易 UU 远程使用）**：仅放行局域网与网易 UU 远程（进程/域名）直连，其余流量全部走顶部 `伪全局代理` 策略组，并实时核验 Mihomo `/rules` 白名单，确保 Claude 隔离安全不降级。

---

## 安装与更新

目前仓库提供的是**已有环境的更新包**。首次部署还需要配置专用 Clash 入口、LuLu 规则、统一服务和菜单。仓库里的 `source/legacy/` 用于追溯旧安装流程，当前没有验证过的全新安装命令。

更新前确认这几项：

- 在 macOS 的当前桌面账号下操作，使用系统 Ruby（`/usr/bin/ruby`）。
- 已安装 Claude Desktop、Clash Verge Rev 和 LuLu，现有 LuLu 规则能通过保护服务的核验。
- 已有 Claude Guard 统一服务和自检入口，通常位于 `~/.claude-unified/service.rb` 和 `~/.claude-unified/selfcheck.rb`。
- **保存 Claude 中的工作，完全退出 Claude**，并先等菜单自检结束。更新会重载 Claude Guard 统一服务。

### 首次克隆并更新

```sh
git clone https://github.com/rosalgee4-lgtm/claude-guard.git ~/claude-guard
cd ~/claude-guard
/usr/bin/ruby source/install-claude-native.rb
```

### 已有仓库拉取更新

```sh
cd ~/claude-guard
git switch main
git pull --ff-only origin main
/usr/bin/ruby source/install-claude-native.rb
```

[更新器](source/install-claude-native.rb)会自动完成以下操作：
1. 核验 LuLu 规则与现有服务、自检文件，安装最新模块（含 `claude-uu-pseudo-global.rb`）。
2. 在检测到 `~/.claude-clash-guard/extension.json` 时，自动更新 Clash Verge Rev 的全局扩展脚本 `Script.js`：**原封不动保留底部 `ClaudeGuard-Local` 托管入口**，并追加 UU 远程严格伪全局规则（支持幂等更新；若原托管块曾被误覆盖也会自动恢复）。
3. 写入前使用系统 Ruby 与 `osascript` 做完整语法检查；文件一致时跳过重载；任意步骤失败会自动回滚原文件并恢复原服务。

> 如果看到「缺少现有统一服务或自检」，说明当前机器尚未完成基础部署。

---

## 配合网易 UU 远程使用（严格伪全局教程）

原生 `Global` 模式会跳过所有分流规则，导致网易 UU 远程也走代理节点（局域网或外网手机/电脑远控延迟高、P2P 打洞失败甚至断连）。运行上面的更新器后，按以下 4 步切换即可同时兼顾 **Claude 安全隔离** 与 **UU 远程（局域网 + 外网动态 IP）直连**：

### 1. 在 Clash Verge Rev 中切换为严格伪全局

1. 打开 **Clash Verge Rev** → 左侧点 **订阅（Profiles）** → 重新点击一下当前正在使用的订阅卡片，让更新后的 `Script.js` 加载生效。
2. 点左侧 **代理（Proxies）** → 在页面顶部把运行模式从 **全局（Global）** 切换为 **规则（Rule）**，并保持 **TUN 开启**。
3. 在 **代理（Proxies）** 最顶部找到 **`伪全局代理`** 策略组，选择你要用的代理分组或单个节点（例如主节点选择组、自动选择或具体节点；**不要选负载均衡**）。
4. 点左侧 **连接（Connections）** → 点击右上角 **关闭全部**，清理此前在 `GLOBAL` 模式下建立的旧长连接，让 UU 远程按新规则重新建连。

### 2. 验证是否生效

1. **检查 Claude Guard 服务状态**（切完模式后等 2～3 秒）：
   ```sh
   /usr/bin/ruby "$HOME/.claude-unified/service.rb" status
   ```
   正常应返回：`UP：专用代理就绪；全入口拦截依赖 LuLu 规则`。
2. **检查 Clash 规则**：在 Clash Verge Rev 左侧 **规则（Rules）** 中，应仅看到局域网 + UU 远程直连白名单，以及最后一条 `Match -> 伪全局代理`。
3. **检查 UU 远程连接**：在 Clash Verge Rev 左侧 **连接（Connections）** 中分别搜索 `UURemote`、`uuyc` 或 `nrd.nie.163.com`，确认链路列全部显示为 **`DIRECT`**（不再显示 `GLOBAL / ...`）。

### 3. 严格伪全局放行白名单与安全边界

[claude-uu-pseudo-global.rb](source/claude-uu-pseudo-global.rb) 实时核验 Mihomo `/rules`，**只允许**以下直连规则，其余流量 100% 命中 `MATCH -> 伪全局代理`：

- **局域网与回环 IP**：`127.0.0.0/8`、`10.0.0.0/8`、`172.16.0.0/12`、`192.168.0.0/16`
- **UU 远程进程与路径正则**：
  - `PROCESS-NAME-REGEX,(?i)^(UURemote|GameViewer|UU远程|uuyc).*,DIRECT`
  - `PROCESS-PATH-REGEX,(?i)(UURemote|GameViewer|UU远程)\.app,DIRECT`
- **UU 远程域名与关键字**：
  - `DOMAIN-SUFFIX,uuyc.163.com,DIRECT`
  - `DOMAIN-SUFFIX,uu.163.com,DIRECT`
  - `DOMAIN-SUFFIX,nrd.nie.163.com,DIRECT`（涵盖 `api.nrd.nie.163.com`、`sig-*.nrd.nie.163.com` 等接口与信令域）
  - `DOMAIN-SUFFIX,gameviewer.cn,DIRECT`
  - `DOMAIN-KEYWORD,gameviewer,DIRECT`、`DOMAIN-KEYWORD,uuyc,DIRECT`
- **Fake-IP 排除**：自动向 `dns.fake-ip-filter` 追加 `+.uuyc.163.com`、`+.uu.163.com`、`+.nrd.nie.163.com`、`+.gameviewer.cn`，避免 Fake-IP 干扰 P2P 打洞与信令连接。

**为什么不会漏掉 Claude 流量？**
- Claude Desktop 与 Claude Code CLI 分别受 LuLu 与 `sandbox-exec` 硬限制，只能经 `127.0.0.1:17893` 进入独立的 `claude-guard-local` → `ClaudeGuard-Local` 专用通道，**不走 `rules:` 分流表**，且每条隧道建立前都会实时查 `/connections` 确认 `!chain.include?('DIRECT')`。
- 整机其他流量除上述内网与 UU 远程白名单外全部走 `伪全局代理`（该分组已自动过滤 `DIRECT`、`REJECT`、直连默认组及负载均衡）。
- 一旦在 `Rule` 模式下出现任何非白名单 `DIRECT` 规则（例如切回普通国内分流配置或在单订阅里手动加了其他直连规则），监控会**自动拒绝放行并断流（fail-closed）**。

### 4. 控制端（Windows / 另一台设备）UU 远程直连规则参考

如果远程控制这台 Mac 的另一台电脑也运行了 Clash / Mihomo（未安装 Claude Guard），可在该设备的 Clash `rules:` 顶部加入以下规则：

```yaml
rules:
  - PROCESS-NAME-REGEX,(?i)^(UURemote|GameViewer|UU远程|uuyc).*,DIRECT
  - PROCESS-PATH-REGEX,(?i)(UURemote|GameViewer|UU远程)\.app,DIRECT
  - DOMAIN-SUFFIX,nrd.nie.163.com,DIRECT
  - DOMAIN-SUFFIX,uuyc.163.com,DIRECT
  - DOMAIN-SUFFIX,uu.163.com,DIRECT
  - DOMAIN-SUFFIX,gameviewer.cn,DIRECT
  - DOMAIN,shence-api.mumu.163.com,DIRECT
  - DOMAIN-KEYWORD,gameviewer,DIRECT
  - DOMAIN-KEYWORD,uuyc,DIRECT
```

*(若开启了 TUN + Fake-IP，可同步在 `dns.fake-ip-filter` 中加入 `+.nrd.nie.163.com`、`+.uuyc.163.com`、`+.uu.163.com`、`+.gameviewer.cn`。)*

### 5. 注意事项与常见排查

- **不要手动清空或覆写 Clash Verge Rev 的 `Global Extend Script (Script.js)`**：其中包含 Claude Guard 必需的 `/* BEGIN Claude Guard managed listener */` 代码块；如不慎覆盖，重新执行 `/usr/bin/ruby source/install-claude-native.rb` 即可自动恢复。
- **不要编辑 `Global Extend Config (Merge.yaml)` 来粘贴 JS 脚本**：`Merge.yaml` 是 YAML 文件，粘贴 JS 会触发 YAML 语法错误。
- **切完模式仍看到 `GLOBAL / ...`**：说明 Clash 还在 `Global` 模式，或旧连接未断开——先确认已切到 **规则（Rule）** 模式，再在 **连接（Connections）** 页点 **关闭全部**。

---

## 从图标启动

1. 打开 Clash Verge Rev，确认 **TUN 已开启**，并处于以下任一状态：
   - **全局模式（Global）**：`GLOBAL` 组选中单一代理节点（或可解析为单一节点的分组）。
   - **严格伪全局规则模式（Rule）**：已加载最新 `Script.js`，`伪全局代理` 组选中有效代理节点（不要选负载均衡）。
2. 等待菜单栏 Claude 状态显示专用代理就绪。
3. 点击 Dock、Launchpad 或 Finder 中的 **Claude** 应用图标。保护服务会接管这次普通启动，并以专用代理参数重新打开 Claude，因此窗口可能短暂消失再出现。

如果在代理尚未就绪时点击图标，保护服务不会排队重开。若普通窗口仍在，等代理恢复就绪后先退出该窗口，再手动点图标启动。也可以使用已部署菜单中的受保护启动项。

---

## 自检与单元测试

### 菜单/终端一键自检

保存工作并退出 Claude，然后在菜单栏 Claude 项目里点击 **一键自检（会关闭 Claude）**。自检会尝试关闭 Claude、运行测试并恢复专用代理。如果自检前 Claude 正在运行，恢复阶段可能尝试重新打开应用，正在运行的任务无法随之恢复。

结果会在菜单弹窗中显示，最近一次报告保存在 `~/.claude-unified/selfcheck-last.json`。也可在终端运行同一个入口：

```sh
/usr/bin/env -u RUBYOPT -u RUBYLIB /usr/bin/ruby -EUTF-8:UTF-8 "$HOME/.claude-unified/selfcheck.rb"
```

逐项查看「通过」「失败」和「未验证」。现有自检的进程清理项仍使用旧的故障终止判据，可能显示未验证。该项无法代替对当前 Clash 终止条件的验证。

### 本地单元测试（更新前后可选运行）

```sh
cd ~/claude-guard
/usr/bin/ruby source/test-claude-uu-pseudo-global.rb
/usr/bin/ruby source/test-install-claude-native.rb
/usr/bin/ruby source/test-clash-only-stop.rb
```

---

## 什么时候只断流，什么时候关闭 Claude

这些是**已经受保护运行**的 Claude 的处置规则：

| 情况 | 处置 |
| --- | --- |
| 节点超时、HTTP 或 TLS 探测失败、出口记录缺失、控制接口暂时读不到 | 关闭专用连接，保留 Claude。重新核验成功后恢复连接。 |
| `Rule` 模式下检测到非白名单规则、未匹配 `MATCH -> 伪全局代理`、或 TUN 关闭 | 关闭专用连接并拒绝放行（专用组切回 `REJECT`），保留 Claude 直到规则恢复或满足终止条件。 |
| 确认 Clash Verge 已退出或 Mihomo 核心进程已消失 | 关闭专用连接并终止 Claude。 |
| 确认 Clash 切到直连模式，或当前模式对应的代理组（`GLOBAL` / `伪全局代理`）实际选中 DIRECT | 关闭专用连接并终止 Claude。 |

图标启动接管会替换刚打开的普通进程。手动运行自检也可能关闭 Claude。这两个操作属于各自的流程。

系统代查 DNS 仍存在未覆盖的例外。专用代理断流的结果只适用于专用连接，系统 DNS 代查需要独立验证。
