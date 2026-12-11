<!-- 翻译自 README.md(2026-12-11 版)。只翻 "For AI agents" 以上的章节，英文版更新时一起改。 -->

<div align="center">

<h1>carrel-auth</h1>

<p><strong>Carrel 主站 carrel.zyx.tw 的 Compose stack。</strong></p>

[![CI](https://img.shields.io/github/actions/workflow/status/zyx-tw/carrel-auth/ci.yml?branch=main&style=flat-square&label=CI)](https://github.com/zyx-tw/carrel-auth/actions)
[![License](https://img.shields.io/github/license/zyx-tw/carrel-auth?style=flat-square)](LICENSE)

[English](README.md) | [繁體中文](README.zh-TW.md) | **简体中文**

</div>

`https://carrel.zyx.tw` 是 [Carrel](https://github.com/zyx-tw/carrel) 的主站：一个没有机器的控制面，让各实验室站点回报。它用自己的 Carrel 帐号让管理者登录。

## 功能

- **固定版本**：`site/Dockerfile` 下载一个 Carrel release，并检查它的 SHA-256。
- **没有机器**：`site/config.json` 设置 `no_machines` 与 `no_gateway`。
- **自己的帐号**：站点本身就是授权服务器，在 `https://carrel.zyx.tw/accounts`，只有一个管理者帐号 `root`。

## 快速开始

```sh
cp .env.example .env
docker compose up -d carrel
```

站点监听 `CARREL_SITE_BIND:CARREL_SITE_PORT`。在前面放一个有 TLS 的反向代理，服务 `carrel.zyx.tw`，并关闭 `/internal/*`。

## 设置

| 参数 | 作用 |
|------|------|
| `CARREL_AUTH_VERSION` | `ghcr.io/zyx-tw/carrel-site` 的映像 tag |
| `CARREL_SITE_BIND`、`CARREL_SITE_PORT` | 站点 port 公开的位置 |

要换到另一个 Carrel release，改 `site/Dockerfile` 里的 `CARREL_VERSION` 与 `CARREL_SHA256`。

## 历史

到 2026-12-10 为止，这个 stack 还在 `auth.carrel.zyx.tw` 跑一个 Keycloak(realm `carrel`，用 Google 或 GitHub 登录)，主站与实验室站点都信任它。现在每个站点都在别处登录，所以它已退役。它的代码在移除它的那个 commit 之前的历史里，最后的备份放在这个 repo 之外。

## 其他

给 AI agent 的结构化信息与开发说明在[英文版](README.md#for-ai-agents)。

## 授权

[MIT](LICENSE)
