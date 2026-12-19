# 聊天表情修复（BetterChat）

解决「聊天区看不到 emoji」的问题：手机端本地没有 emoji 字体时，聊天里的 😀🎉🔥❤️ 会变成方框或空白。BetterChat 把内置的 **Twemoji 彩色字体** + **Noto Emoji 兜底字体** 作为聊天区字体的 fallback，中文/英文仍用游戏原字体，emoji 走内置字体。另可选 **聊天弹幕模式**：把玩家聊天消息也飘成弹幕。作者：CPY。适配版本：0.70 及以上。

## 1.1.0 新增：聊天弹幕（可选，默认关）

- 入口：**设置 → 显示 → 勾选「聊天弹幕（玩家消息变弹幕）」**；
- 开启后：聊天区里**玩家发的消息**（`玩家名 : 内容` 格式）会额外以弹幕从屏幕上方飘过；聊天记录本身照常保留；
- **系统消息不做弹幕**：没有玩家名前缀的系统提示、命令回执、Mod 加载提示等不飘（游戏里它们本来就是无名字格式）；
- 弹幕样式：28px、白名 + 内容颜色 + 黑描边（描边 alpha 0.50）、顶部 5 轨、从右往左、渐入渐出、**不透明度 0.10（和 BetterQuickChat 弹幕一致，90% 透）**；同一玩家同内容在屏幕上会先移除旧条再显示新条；
- 弹幕里的 emoji 同样走 Twemoji/Noto 回退，所以手机没 emoji 字体也能看到；
- 默认关闭；配置 `user://BetterChat.json` 的 `danmaku_mode`；关闭开关会清掉当前弹幕；
- 只做本机显示；快捷发言气泡仍由快捷发言（/BetterQuickChat）负责，不归这里。

## 功能

- **聊天区 emoji 显示**：`PlayerMessageBox` 里所有聊天行自动套用「原字体 + 内置 emoji 字体」回退；新消息、历史消息都生效。
- **输入框**也套用同样的字体回退，输入时能看到 emoji。
- **彩色 emoji**：Twemoji（COLR）优先；Twemoji 没有的新 emoji 用 Noto Emoji 兜底（单色）。
- **不需要设置**：mod 加载即生效，不改快捷发言气泡、不改游戏本体/网络协议/聊天内容。
- 纯本地显示：只修“本机能不能画出 emoji”；消息本身没变，别人装不装都能正常收到文字。

## 谁能看到

- 装了这个 mod 的客户端：聊天区能显示 emoji（包括别人发的、自己发的，以及没装 mod 的人发的 emoji 字符，只要对方输入法真的发出了 emoji 字符）。
- 没装的客户端：还是老样子（手机缺 emoji 字体就看不到）；**每个看不到 emoji 的玩家各自装**即可，不需要所有人都装。
- 不提供 emoji 输入法/表情面板；只在“消息里已经有 emoji 字符”时把它画出来。

## 注意

- 只处理**聊天区**（`PlayerMessageLabel` 的聊天记录 + 输入框）和**可选的聊天弹幕**；不处理快捷发言气泡（快捷发言是另一个系统）。
- 字体来自 mod 自带文件，不依赖系统字体；手机没有 emoji 库也能显示。
- Twemoji 覆盖到 Unicode 14/15 左右；更新的 emoji 会落到 Noto Emoji（单色），再没有就是缺字。
- 如果某条聊天行已经被别的 mod 改过字体，BetterChat 会在其基础上加 fallback；不会改字号/颜色/聊天内容。
- 关闭/禁用 mod 会恢复原字体。

## 字体与许可

| 文件 | 来源 | 许可 |
|---|---|---|
| `fonts/Twemoji.Mozilla.ttf` | Twemoji Mozilla v0.7.0（mozilla/twemoji-colr） | 图形 CC-BY 4.0；构建代码 Apache-2.0；见 `fonts/Twemoji-LICENSE.md`、`fonts/Twemoji-README.md` |
| `fonts/NotoEmoji[wght].ttf` | Google Fonts Noto Emoji | SIL Open Font License 1.1；见 `fonts/NotoEmoji-OFL.txt` |

## 版权

| 项 | 内容 |
|---|---|
| 作品名 | 聊天表情修复（BetterChat） |
| 作者 | CPY |
| 适配 | Steam 0.70.3；0.70.4 静态兼容 |
| 版本 | 1.1.0（2026-12-20） |
