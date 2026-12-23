# 中继部署：阿里云函数计算（FC 3.0 Web 函数）

`server.js` 是一个 Node.js 18+ 的 Web 函数中继，负责代理 B 站接口与字幕/弹幕所需的只读请求，并提供 B 站 WBI、Cookie 与设备指纹所需的请求头处理。

## 部署步骤

1. 阿里云 FC 3.0 控制台 → 创建函数 → Web 函数 → Node.js 18+
2. 上传 `server.js` 与 `package.json`
3. 启动命令：`node server.js`，监听端口 `9000`
4. 开启公网访问，获得 `https://<name>.<region>.fcapp.run` 地址
5. 将地址与访问口令填入 App 的 `config.local.json`

## 环境变量

| 变量 | 说明 | 默认 |
|---|---|---|
| `RELAY_APP_KEY` | 设置后，无浏览器 Origin 的原生 App 请求必须携带 `x-relay-key` 请求头 | 空（不强制） |
| `RATE_LIMIT_PER_MIN` | 单 IP 每分钟请求上限 | `180` |
| `RATE_LIMIT_PER_DAY` | 单 IP 每日请求上限 | `5000` |
| `RELAY_CLIENT_IP_MODE` | 限流与 AI 额度使用的客户端 IP：`last` 取 `X-Forwarded-For` 最右一跳、`first` 取最左、`socket` 忽略该头只用 TCP 源地址 | `last` |
| `DEBUG_TOKEN` | 访问 `/debug/*` 接口所需的 `x-debug-token`；未配置时调试接口返回 404 | 空（关闭） |
| `ZHIPU_API_KEY` | 仅启用了 `/ai/summary` 时需要 | 空（该接口返回 503） |

## 访问控制说明

- 浏览器请求受 Origin 白名单保护：仅允许 `https://jingw-ui.github.io`、`https://jingweb.me` 与本地开发地址；其他网站无法热链中继
- 原生 App 不发送 Origin；配置 `RELAY_APP_KEY` 后，App 需在构建时通过 `--dart-define=RELAY_APP_KEY=...` 携带 `x-relay-key`
- 单 IP 限流在函数实例内存中计数，用于降低被滥用风险；更高强度的配额建议在阿里云 FC 或 API 网关上配置
- `/debug/fp` 与 `/debug/upstream` 默认关闭，避免暴露指纹状态与调试信息；`/debug/upstream` 的 `host` 仅允许 `api.bilibili.com` 与 `passport.bilibili.com`
- `/bili/cdn` 仅允许 `*.hdslb.com` 的 HTTPS 资源；`/resolve` 仅允许 `b23.tv` 短链

## 接口白名单

`/bili/api/*` 与 `/bili/passport/*` 不是通用代理，只放行 `server.js` 中 `API_ALLOWLIST` / `PASSPORT_ALLOWLIST` 登记的精确路径（App 与网页工具实际用到的接口），其余路径返回 `403`。白名单命中前会先做 URL 解码与规范化，含 `..`、`//`、首尾 `/` 或非 `[A-Za-z0-9._/-]` 字符的路径直接拒绝。

- **API**：`x/web-interface/{nav,card,view,wbi/view,search/type}`、`x/space/wbi/{arc/search,acc/info}`、`x/space/upstat`、`x/relation/stat`、`x/player/{v2,wbi/v2,playurl}`、`x/polymer/web-space/{seasons_series_list,seasons_archives_list}`、`x/series/archives`、`x/v3/fav/{folder/created/list-all,resource/list}`、`x/v2/dm/web/seg.so`
- **Passport**：`x/passport-login/web/qrcode/{generate,poll}`

新增功能需要访问新的 B 站接口时，把精确路径加进对应 `Set`，并补一条 `server.test.js` 断言。

## 限流与客户端 IP

`RELAY_CLIENT_IP_MODE` 默认 `last`：取 `X-Forwarded-For` 最右侧一跳（由 FC 网关追加的真实来源），格式不像 IP 时退回 TCP 源地址。若确认 FC 网关会原样透传客户端自带的 `X-Forwarded-For`，请改为 `socket`，避免伪造请求头绕过限流。

## 测试

```bash
node --check relay/aliyun/server.js
node --test relay/aliyun/server.test.js
```

## 安全提醒

- `RELAY_APP_KEY` 会随客户端一起分发，只能阻挡普通扫描与未授权客户端，不等同于强认证；公开使用时请配合限流与云厂商配额
- 中继不保存、不打印用户 Cookie；Cookie 仅在单次请求内存中透传给 B 站
- 不要将 `config.local.json`、阿里云密钥或 `ZHIPU_API_KEY` 提交到 Git 仓库