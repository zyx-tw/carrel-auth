<!-- 翻譯自 README.md(2026-12-11 版)。只翻 "For AI agents" 以上的章節，英文版更新時一起改。 -->

<div align="center">

<h1>carrel-auth</h1>

<p><strong>Carrel 主站 carrel.zyx.tw 的 Compose stack。</strong></p>

[![CI](https://img.shields.io/github/actions/workflow/status/zyx-tw/carrel-auth/ci.yml?branch=main&style=flat-square&label=CI)](https://github.com/zyx-tw/carrel-auth/actions)
[![License](https://img.shields.io/github/license/zyx-tw/carrel-auth?style=flat-square)](LICENSE)

[English](README.md) | **繁體中文** | [简体中文](README.zh-CN.md)

</div>

`https://carrel.zyx.tw` 是 [Carrel](https://github.com/zyx-tw/carrel) 的主站：一個沒有機器的控制面，讓各實驗室站點回報。它用自己的 Carrel 帳號讓管理者登入。

## 功能

- **固定版本**：`site/Dockerfile` 下載一個 Carrel release，並檢查它的 SHA-256。
- **沒有機器**：`site/config.json` 設定 `no_machines` 與 `no_gateway`。
- **自己的帳號**：站點本身就是授權伺服器，在 `https://carrel.zyx.tw/accounts`，只有一個管理者帳號 `root`。

## 快速開始

```sh
cp .env.example .env
docker compose up -d carrel
```

站點監聽 `CARREL_SITE_BIND:CARREL_SITE_PORT`。在前面放一個有 TLS 的反向代理，服務 `carrel.zyx.tw`，並關閉 `/internal/*`。

## 設定

| 參數 | 作用 |
|------|------|
| `CARREL_AUTH_VERSION` | `ghcr.io/zyx-tw/carrel-site` 的映像 tag |
| `CARREL_SITE_BIND`、`CARREL_SITE_PORT` | 站點 port 公開的位置 |

要換到另一個 Carrel release，改 `site/Dockerfile` 裡的 `CARREL_VERSION` 與 `CARREL_SHA256`。

## 歷史

到 2026-12-10 為止，這個 stack 還在 `auth.carrel.zyx.tw` 跑一個 Keycloak(realm `carrel`，用 Google 或 GitHub 登入)，主站與實驗室站點都信任它。現在每個站點都在別處登入，所以它已退役。它的程式碼在移除它的那個 commit 之前的歷史裡，最後的備份放在這個 repo 之外。

## 其他

給 AI agent 的結構化資訊與開發說明在[英文版](README.md#for-ai-agents)。

## 授權

[MIT](LICENSE)
