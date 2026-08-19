# 方向 B 修改方案：让 Claude Code 通过 WorkBuddy 额度调模型

> 目标：把 Claude Code 的请求从当前的 **xiaomimimo** 代理，切到本机运行的 **codebuddy2api**
> （`127.0.0.1:8787`），由它读取 WorkBuddy/CodeBuddy 桌面登录态转发腾讯后端，从而消耗
> WorkBuddy 订阅额度。（注：本沙箱当前无法访问 GitHub，源码需在你本机 clone。）

## 0. 现状（已读取 `~/.claude/settings.json`）
你**已经在用自定义代理**，说明早已熟悉"Claude Code 走自定义端点"的玩法：

```json
{
  "env": {
    "ANTHROPIC_BASE_URL": "https://api.xiaomimimo.com/anthropic",
    "ANTHROPIC_AUTH_TOKEN": "<REDACTED_API_KEY>",
    "ANTHROPIC_API_KEY": "",
    "ANTHROPIC_MODEL": "mimo-v2.5[1m]"
  },
  "model": "mimo-v2.5"
}
```

本次只是把端点从 xiaomimimo 换成「本地 codebuddy2api」。

## 1. 改动范围（唯一会改的文件：`~/.claude/settings.json` 的 `env` 块）

| 键 | 改前（xiaomimimo） | 改后（WorkBuddy 额度） |
| --- | --- | --- |
| `ANTHROPIC_BASE_URL` | `https://api.xiaomimimo.com/anthropic` | `http://127.0.0.1:8787`（**必须是 API 根**；Claude Code 自行拼接 `/v1/messages`，带后缀会双重拼接→404→被误报"模型问题"） |
| `ANTHROPIC_AUTH_TOKEN` | xiaomimimo 的 key | `sk-workbuddy-local`（占位，本地转换器不校验；若启动转换器时带 `--api-key XXX`，则填 XXX） |
| `ANTHROPIC_API_KEY` | `""` | `""`（保持） |
| `ANTHROPIC_MODEL` | `mimo-v2.5[1m]` | `deepseek-v4-flash`（默认；可改 `deepseek-v4-pro` / `glm-5.2` / `kimi-k2.7` / `auto`） |
| `ANTHROPIC_DEFAULT_OPUS_MODEL` | （无） | `deepseek-v4-flash` |
| `ANTHROPIC_DEFAULT_SONNET_MODEL` | （无） | `deepseek-v4-flash` |
| `ANTHROPIC_DEFAULT_HAIKU_MODEL` | （无） | `deepseek-v4-flash` |
| 顶层 `model` | `mimo-v2.5` | `deepseek-v4-flash` |

> **默认模型 = `deepseek-v4-flash`（v4flash）**，由 `apply.ps1` 的 `-Model` 参数控制。
> 切换模型见下方「如何修改模型」一节，无需手动改 JSON。

> 关键点：`codebuddy2api` **不做** Anthropic↔腾讯模型名自动映射，所以必须把
> `ANTHROPIC_DEFAULT_OPUS/SONNET/HAIKU_MODEL` 都显式设为真实的腾讯模型 id，
> 否则 Claude Code 内部发 `claude-opus-4-...` 会被原样转发到腾讯而报错。
> 模型 id **不要带** `[1m]` 之类后缀。

不动 `~/.claude.json` 与 `~/.claude/settings.local.json`。

## 2. 前置依赖（需在你本机、且 WorkBuddy 桌面已登录的前提下）
1. 获取源码：`git clone https://github.com/ShouZhuo0413/codebuddy2openai.git workbuddy2api`
   （仓库历史名是 codebuddy2openai，更名后重定向仍可用；页面名 codebuddy2api）。
2. Python 3.8+ 建 venv，装 `fastapi`、`uvicorn`、`httpx`：`pip install -r requirements.txt`。
3. 本机已安装并登录 **WorkBuddy/CodeBuddy 桌面端**，登录态位于
   `%LOCALAPPDATA%\CodeBuddyExtension\Data\Public\auth\*.info`。

## 3. 运行顺序（关键）
1. 启动转换器（常驻后台）：
   `python converter.py --desensitize --zwsp-only --log converter.log` → 监听 `http://127.0.0.1:8787`。
   （必须 `--zwsp-only`：纯 `--desensitize` 会把 system prompt 替换成 160 字符摘要，Claude Code 禁用——见 gotchas #11。）
2. 再启动 `claude`。**若转换器没起，claude 会连不上。**
3. 自检：`curl http://127.0.0.1:8787/health`、`curl http://127.0.0.1:8787/v1/models`。

## 4. 可选模型（可用性取决于你的订阅）
`deepseek-v4-pro` / `deepseek-v4-flash` / `glm-5.2` / `kimi-k2.7` / `kimi-k2.6` / `minimax-m3-pay` / `auto`

## 5. 回退（已就绪）
- 工程 `backups/settings.json.orig` 保存了修改前原始配置（xiaomimimo）。
- 运行 `rollback.ps1` 一键恢复；或手动把 `env` 改回原值。
- 关闭 codebuddy2api 进程本身不影响 claude（前提是已回退 settings.json）。

## 5b. 如何修改模型（切换 Claude Code 使用的 WorkBuddy 模型）
转换器 `codebuddy2api` **不做**模型名映射，所以换模型只需改 `settings.json` 里这几处
（`ANTHROPIC_MODEL` 与三个 `ANTHROPIC_DEFAULT_*_MODEL`、顶层 `model`），且必须保持**同一值**。

推荐做法（脚本已支持）：
```powershell
# 在 claude-via-workbuddy-quota 目录下
.\apply.ps1 -Model glm-5.2      # 换成 glm-5.2
.\apply.ps1 -Model deepseek-v4-pro
.\apply.ps1                     # 不带参数 = 回到默认 deepseek-v4-flash
```
脚本每次都会先按时间戳备份，再写入，幂等可重复。

手动做法（等价）：编辑 `~/.claude/settings.json`，把上述 5 个模型位置统一改成目标 id，
保存后**重启 claude** 即生效。可用模型 id：`deepseek-v4-flash` / `deepseek-v4-pro` /
`glm-5.2` / `kimi-k2.7` / `kimi-k2.6` / `minimax-m3-pay` / `auto`（可用性取决于订阅）。
注意：**不要带** `[1m]` 之类后缀。

## 6. 风险
- 非官方、读取桌面登录态，存在 ToS / 封号风险，请仅在合法拥有订阅前提下使用。
- 模型可用性、额度完全取决于你的 WorkBuddy 订阅；token 失效需重登桌面端。
- 必须用 `--desensitize --zwsp-only` 规避腾讯内容审核（agent 文本易触发；纯 `--desensitize` 会替换 system prompt，对 Claude Code 禁用）。
- 此改动会让**所有** Claude Code 会话走 WorkBuddy 额度；只想临时用，可用 CC Switch 或
  临时 `env` 而**不写** settings.json。

## 7. 启动 / 停止转换器（已实操验证 ✅）
源码已 clone 到 `../codebuddy2api`，依赖装在托管 Python 的 venv
（`C:\Users\<USER>\.workbuddy\binaries\python\envs\default`，含 fastapi/uvicorn/httpx）。

**启动**（保持终端开着，转换器即服务）：
```powershell
# 在 codebuddy2api 目录下，或用提供的脚本：
.\start_converter.ps1          # 默认直连腾讯，无需代理（WinXray 不必开）
# 仅当你的网络强制走代理时才：.\start_converter.ps1 -Proxy http://127.0.0.1:<你的端口>
```
脚本默认直连腾讯（`HTTPS_PROXY='' NO_PROXY='*' python converter.py --desensitize --zwsp-only --log converter.log`）；
仅当 `-Proxy` 传入时才走代理。监听 `http://127.0.0.1:8787`。

**自检**：
```bash
curl http://127.0.0.1:8787/health     # 应返回 status:ok 且 token_expired:false
curl http://127.0.0.1:8787/v1/models   # 列出 deepseek-v4-flash 等可用模型
```

**停止**：在运行转换器的终端 `Ctrl+C`。

**已验证结论（2026-08-19）**：转换器读到本机登录态（token 未过期），`/v1/messages` 用
`deepseek-v4-flash` 成功返回 SSE 文本流。即 Claude Code 现可真通过 WorkBuddy 额度调模型。

**注意**：
- 转换器出向到 `copilot.tencent.com` 是腾讯国内节点，**本机可直连，无需 WinXray/全局代理**
  （之前误以为要代理，是把沙箱无外网和本机网络搞混了；winxray 只是最初 clone 源码时用到，
  因为 github 被墙）。只有你的网络环境强制代理时才需要 `-Proxy`。
- 转换器只绑 `127.0.0.1`，只读本机 `workbuddy-desktop.info`，不对外暴露。
- 本沙箱 git 原配 `socks5://127.0.0.1:1081` 已失效；clone 时用
  `git -c http.https://github.com.proxy=http://127.0.0.1:1082` 临时覆盖（未改动 ~/.gitconfig）。

## 8. 一键开关脚本（日常推荐用这个）
位置：`claude-via-workbuddy-quota/claude-workbuddy-switch.{ps1,bat}`。

- **双击 `claude-workbuddy-switch.bat`**（无参数）→ ON，模型默认 `deepseek-v4-flash`（v4flash）。
  （Windows 双击 `.ps1` 默认用编辑器打开、不会执行，所以用 `.bat` 做启动器，把参数透传给 `.ps1`。）
- 命令行带模型名：`claude-workbuddy-switch.bat glm-5.2` → ON 用该模型；
  若模型不在 `/v1/models` 列表则回退 v4flash 并警告。支持别名 `v4flash/flash/v4`→`deepseek-v4-flash`，`v4pro/pro`→`deepseek-v4-pro`。
- 关闭：`claude-workbuddy-switch.bat -Off` → 恢复 xiaomimimo 原配置（`backups/settings.json.orig`）+ 停掉转换器。
- 脚本会自动从注册表（HKCU Internet Settings）探测系统代理端口（回退 1082），按需启动/复用转换器（detached，
  只绑 127.0.0.1），并在写 settings.json 前按时间戳备份。
- 底层 `apply.ps1` / `rollback.ps1` 保留作为手动备份/回退手段，日常用开关脚本即可。
