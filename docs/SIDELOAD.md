# 无 Mac 自签名安装指南

这份文档说明怎么把改好的代码变成 iPhone 上能打开的 App，全程不需要 Mac。

## 你需要准备

| 东西 | 说明 |
| --- | --- |
| GitHub 账号 | 免费账号即可，用来跑云端编译 |
| Windows 电脑 | 用来推送代码和签名 |
| iPhone + 数据线 | 装 App |
| Apple ID | 免费账号即可，签出来的 App 有效期 7 天 |

## 第一步：把改动放进你自己的仓库

代码改动已经在本地仓库里了，需要推到你自己 fork 的仓库：

1. 打开 <https://github.com/chentyke/iNod>，点右上角 **Fork**，创建你自己的副本。
2. 在本地仓库目录执行（把 `<你的用户名>` 换成实际值）：

```bash
git remote add mine https://github.com/<你的用户名>/iNod.git
git add -A
git commit -m "个性化排版：气泡密度、卡片内容开关"
git push mine main
```

> 推送时会要求登录。GitHub 已不支持密码，需要在
> <https://github.com/settings/tokens> 生成一个 Personal Access Token（勾选 `repo` 权限），
> 在密码位置粘贴 token。

## 第二步：云端打包

1. 打开你 fork 的仓库页面，点 **Actions** 标签。
2. 左侧列表选 **Build unsigned IPA**，右侧点 **Run workflow**。
3. 参数保持默认即可：

   | 参数 | 默认值 | 说明 |
   | --- | --- | --- |
   | `runner` | `xcode-27` | GitHub 官方镜像，自带 Xcode 27 |
   | `bundle_id` | 空 | 留空沿用 `com.mie.nodeseek` |
   | `xcode_path` | 空 | 留空自动选最新 Xcode |

4. 点绿色的 **Run workflow**，等 10～20 分钟。
5. 编译成功后，进入这次运行记录，页面底部 **Artifacts** 里下载
   `iNod-<版本>-unsigned`，解压得到 `.ipa` 文件。

## 第三步：签名并安装

### 方式 A：Sideloadly（推荐，全程可控）

1. 从 <https://sideloadly.io> 下载安装。
2. 电脑上装好 **iTunes**（微软商店版即可，主要提供苹果驱动）。
3. 手机连电脑，手机上点「信任此电脑」。
4. 打开 Sideloadly，把 `.ipa` 拖进窗口，`Apple account` 填你的 Apple ID，点 **Start**。
5. 输入 Apple ID 密码（如开了双重认证，需要填收到的验证码或专用密码）。
6. 装好后在手机上进入 **设置 → 通用 → VPN 与设备管理**，点你的 Apple ID，
   选 **信任**。
7. 回到桌面打开 App。

### 方式 B：AppDrop

官方 README 推荐的方式，国内网络更顺。流程与上面一致：
上传 IPA → 用 Apple ID 签名 → 安装 → 到「VPN 与设备管理」信任开发者。

## 免费账号的限制

- **7 天过期**：到期后 App 打不开，用 Sideloadly 再点一次 Start 重签即可，
  不需要重新打包，数据不会丢。
- **同时最多 3 个**自签名 App。
- 想长期免续签：加入 Apple Developer Program（99 美元/年，签名有效期 1 年），
  或用 AltStore / SideStore 配置自动续签。

## 常见问题

**Actions 报 runner 不可用**
重新运行 workflow，把 `runner` 参数改成 `macos-latest`。

**报 SDK 版本过低**
说明该镜像的 Xcode 太旧，撑不起工程的 iOS 26 要求。换一个更新的 `runner`，
或用 `xcode_path` 指定具体 Xcode 路径（日志里会列出已安装的版本）。

**编译报错**
把失败的步骤日志贴出来，通常 1～2 轮就能修好。

**装完打开闪退**
多半是签名不完整，重新签一次；如果手机里还装着官方版 iNod，
两个包的 Bundle ID 相同会互相覆盖，可在运行 workflow 时用 `bundle_id`
参数改成 `com.mie.nodeseek.custom` 之类。

**升级到新版本**
重新跑一次 workflow，下载新 IPA 直接覆盖安装，账号登录状态和草稿都保留。
