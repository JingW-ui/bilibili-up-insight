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
| `DEBUG_TOKEN` | 访问 `/debug/*` 接口所需的 `x-debug-token`；未配置时调试接口返回 404 | 空（关闭） |
| `ZHIPU_API_KEY` | 仅启用了 `/ai/summary` 时需要 | 空（该接口返回 503） |

## 访问控制说明

- 浏览器请求受 Origin 白名单保护：仅允许 `https://jingw-ui.github.io`、`https://jingweb.me` 与本地开发地址；其他网站无法热链中继
- 原生 App 不发送 Origin；配置 `RELAY_APP_KEY` 后，App 需在构建时通过 `--dart-define=RELAY_APP_KEY=...` 携带 `x-relay-key`
- 单 IP 限流在函数实例内存中计数，用于降低被滥用风险；更高强度的配额建议在阿里云 FC 或 API 网关上配置
- `/debug/fp` 与 `/debug/upstream` 默认关闭，避免暴露指纹状态与调试信息
- `/bili/cdn` 仅允许 `*.hdslb.com` 的 HTTPS 资源；`/resolve` 仅允许 `b23.tv` 短链

## 安全提醒

- `RELAY_APP_KEY` 会随客户端一起分发，只能阻挡普通扫描与未授权客户端，不等同于强认证；公开使用时请配合限流与云厂商配额
- 中继不保存、不打印用户 Cookie；Cookie 仅在单次请求内存中透传给 B 站
- 不要将 `config.local.json`、阿里云密钥或 `ZHIPU_API_KEY` 提交到 Git 仓库