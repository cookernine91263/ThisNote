# Changelog

## 2.4.1

### 局域网互传

- 接收端默认使用固定端口 `47821`，手动填写地址时可以省略端口；端口被占用时自动退回系统分配的端口。
- 自动发现除了全局广播和定向广播，还会逐个探测同网段的地址，减少路由器过滤广播导致的「扫不到设备」。
- 连接失败时会同时显示目标地址和本机地址，并明确提示三种常见原因：两台设备不在同一网段、路由器开启了 AP / 客户端隔离、手机开着 VPN 或代理。
- 接收页增加「用手机浏览器打开地址」的自检提示，以及 Windows 防火墙 / 安全软件的放行说明。

## 2.4.0

### 编辑

- 正文里按 Tab 增加一级缩进，Shift + Tab 退回一级；选中多行时整段一起缩进，列表项也会升降层级。之前 Tab 插入的制表符在 Flutter 里只占一个空格宽，看起来像没有反应。

### 手写墨迹

- 落笔时把笔画固定在纸面上：之后在正文里增删文字、换字号或调整窗口宽度，已经画好的涂鸦都不会再被排版推着走。旧笔记首次打开时会就地冻结，之后同样不受影响。
- 墨迹层改为按正文内容坐标绘制，滚动只是整层平移；已完成的笔画缓存成矢量图，视口外的笔画直接跳过。擦除、撤销 / 重做同样基于冻结坐标，正文变化不再触发墨迹重绘，长文里批注多也不会拖慢输入。

### 局域网互传

- 设置 → 数据 → 局域网互传：Windows 与 Android 在同一 Wi-Fi 下互相传送笔记，正文里的图片一起带走。
- 接收端每次开启生成 6 位配对码，只有输入正确配对码的设备才能写入；离开互传页或关闭应用即停止接收。
- 自动发现同一 Wi-Fi 下的设备；路由器禁止广播时，也可以手动填写接收端显示的 `IP:端口`。
- 收到的笔记作为新副本落盘，不会覆盖接收端已有的同名笔记；文件夹、历史版本与 AI 对话不随笔记传输。
- Android 端允许与局域网设备进行明文 HTTP 传输（仅用于同一 Wi-Fi 内的点对点互传）。

## 2.3.0

### AI 引用与对话

- 选区引用有了独立的气泡与输入框上方的引用条：问题和引用分开显示，不再把「选中的文字：……我的问题：……」这串协议文本贴进对话。
- 引用可以一键取消；发送动作（润色、扩写、压缩、翻译等）时只显示动作名和引用，不再把整篇正文当作一条聊天消息。
- 「替换引用」只在改写类动作上出现；引用所在位置漂移时会按原文重新定位，原文已改掉则明确提示改用「插入」。
- 写入正文后焦点回到编辑器；AI 对话的英文提示与隐私说明同步补全。

### 白板深化

- 拖动卡片时与其它卡片的边、中线吸附，出现朱砂参考线；按住 Alt 暂时关闭。
- 撤销 / 重做覆盖移动、涂鸦、擦除、连线、加入 / 移出、换纸色、置顶与整理排布。
- 卡片右键、长按与悬停「⋯」菜单：打开、移到最上层 / 最下层、换纸色（5 种纸色）、移出白板。
- 新增小地图、整理排布的落位动画，以及整块白板导出 PNG（含纸边与「此记 · 区名」落款）。
- 键盘：V / L / P / E 切换工具，Ctrl/⌘ + Z、Ctrl/⌘ + Shift + Z 撤销重做，Delete 删除连线，+ / - / 0 缩放与适应屏幕，Esc 关闭展区或面板。
- 移动端长按菜单与轻触感反馈；命令面板新增「打开白板」。

## 2.2.0

### 白板与手写

- 在白板上摆放笔记卡片、添加连线和涂鸦，也可以把笔记归入不同展区。
- 编辑器支持手写墨迹，在正文旁保留批注和标记。

### 外观

- 应用图标换为「开卷」。全新安装默认浅色，之后随应用主题切换，选择「跟随系统」时响应系统外观。

### 写作与整理

- 编辑器「更多」按写作、笔记管理、版本与模板、复制格式分组。手机菜单可滚动，桌面可用键盘操作。
- 双栏分别保存和重试。写盘失败时保留草稿，历史版本恢复后仍能保存正文与格式修改。
- 本地和 WebDAV 恢复共用备份校验与回滚流程。笔记列表直接导出指定笔记，不会切走当前稿件。
- 文件夹计数与字数批量计算，搜索、导入和全局替换后刷新相关列表缓存。

### 长文性能

- 编辑器按段落缓存渲染结果：只有真正改动的段落会重新排版，2000+ 段的长篇输入不再每次按键重建整篇文档。
- 保存状态、活跃度统计和列表刷新不再触发编辑器整页重建；自动保存改为更轻的通知，长文输入时不再周期性卡一下。
- 搜索复用全文小写缓存，列表摘要不再对每篇长文反复做 `toLowerCase`；搜索输入只在防抖结束后重建列表。
- 字数统计合并为一次正则扫描；大纲、文风检查加缓存 / 防抖，打开侧栏时输入不再被拖慢。
- 自动保存改用 rename 备份旧文件，长文落盘少一次全量复制；崩溃草稿延长到 10 秒并跳过未变化的写入。
- 本地修补 flutter_quill（`app/packages/flutter_quill/PATCHES.md`），功能与视觉效果不变。

### 细节

- 导入 txt / Markdown 时识别 UTF-8 BOM、UTF-16LE/BE 与 GBK：老式中文 txt 不再整篇乱码。
- 标签、心情、体裁等标题区元数据在保存后立即刷新，不再等下一次列表重建。
- 替换整篇文档（恢复历史版本）时，字数 / 大纲缓存会正确失效。

## 2.1.0

### 文件夹导出

- 文件夹卡片菜单新增「导出为 ZIP」：手机和电脑端都能把整个文件夹（含子文件夹）打包，解压后保留原有层级。
- 支持 Markdown、纯文本、EPUB、PNG 四种格式；PNG 会按内容自动分页成长图，EPUB 每篇一本。
- Markdown 会带走正文引用的图片，并按笔记所在层级改写相对路径；重名笔记自动加序号。
- 电脑端保存为 ZIP，手机端走系统分享。

### 修复

- 数据目录被删除时，已排队的 settings 写入不再抛出 PathNotFound。
- Linux CI 不渲染 Windows 标题栏，专注测试只在 Windows 上断言它。

## 2.0.0

### 发布前修复

- 手机端：修复搜索结果在防抖后不刷新、从搜索结果返回后搜索状态丢失，以及切到其他标签后仍残留旧关键词的问题。
- 手机端：搜索时收起范围筛选与排序条，结果区不再被挤占；修复「更多」菜单被屏幕裁切，所有入口可滚动到达。
- 手机端：标题改为单行，回车直接进入正文；横屏阅读列收窄并居中；底部导航字号略微增大。
- 英文界面：设置卡片副标题和新建模板说明完整换行显示；字数按单复数显示（1 word / 145 words）；引导页语言切换不再压住状态栏。

### 文件夹、多选与时间视图

- 文件夹与笔记卡片合并到同一列表：文件夹以卡片形式出现，可以把笔记直接拖进文件夹，也能在列表里上下拖动排序。
- 把笔记拖到列表的上下边缘时会自动滚动，长列表里拖动不再需要先滚动再拖。
- 列表支持多选，可对选中的笔记批量置顶、收藏、固定、移动或删除。
- 右侧「固定」让笔记不参与列表排序，始终停在原位。
- 新增「时间」视图，按时间线浏览笔记。
- 修复在文件夹中新建笔记时，笔记没有进入该文件夹的问题。

### 细节打磨

- 文件夹卡片也支持置顶、固定和多选，可以和多篇笔记一起批量处理。
- 文件夹里的笔记可以拖到顶部「移出」条，回到上一层。
- 拖出列表上方或下方时不再弹回原处，而是落到首位或末位。
- 编辑器的标签栏会随打开数量等分整条宽度，标签可以直接拖动排序。
- 多选支持按住滑动，滑过的卡片连续选中。
- 修复表格编辑弹窗溢出、常用颜色无法删除、选区右键菜单不在指针处的问题。
- 固定卡片只锁住自己的位置，其它卡片仍可自由移动、跨过它排序。
- 标签栏直接拖动卡片就能实时换位，并带动画滑动。
- 分屏窄栏自动收起次要信息，不再出现黄黑溢出条。
- 「全部笔记」侧栏可以收起和展开。
- 表格编辑器改为可见的单元格网格，支持增删行列和表头。
- 常用色删除改为明确的「取消常用」按钮，去掉容易误触的小叉。

### Writing

- Typewriter mode and paragraph focus.
- Per-note word goals, writing-time stats, and a clearer daily progress.
- Offline Chinese style check: filler words, repetition, long sentences, punctuation and spacing.
- Outline follows the caret; version history can be compared before restoring.
- Favorites view, full tag list, note links (`[[Title]]`) and backlinks.
- User templates with `{{date}}` / `{{weekday}}` variables and a one-command daily diary.
- Desktop tabs and split view; each pane saves independently.
- Table blocks with TSV editing and DOCX/PDF/HTML/Markdown export.
- EPUB export, DOCX import, and print-to-system-PDF.
- Shortcut sheet and Alt+↑/↓ note navigation.
- Android share target: send text/links from other apps straight into a new note.
- Mobile swipe: left to trash with undo, right to favorite.
- API key and WebDAV password moved to the OS keystore, with a plaintext fallback only when the keystore is unavailable.
- `library.json` now keeps only metadata and excerpts; full text lives in `notes/` and `index/text/`, with a one-time, backed-up migration.
- Backup/restore compression runs in an isolate.
- Crash journal: drafts newer than the file on disk are offered for recovery on the next launch.
- 25-minute writing sprint with live countdown and words written.
- Outline can insert a plain table of contents at the caret.

### Data and performance

- Fonts are subset to the common Chinese charset; rare glyphs fall back to the system CJK font.
- Saving no longer encodes the whole document on every keystroke; the library index is written lazily.
- Startup shows the paper first and loads the library afterwards.
- PDF fonts are loaded only when the document needs them; embedded images decode at display size.
- WebDAV is now honestly called a backup: full archive upload/restore, no automatic sync claim.
- Backups carry a `backup-manifest.json`; the PIN lock is documented as a UI lock, not disk encryption.

### Release

- Android arm64-only builds with ABI filters; split debug symbols and obfuscation.
- CI runs analyzer and tests; release workflow builds Windows and Android artifacts.
- Removed unused `flutter_animate` / `collection` dependencies and unused brand assets.

## 1.3.1

- Restored the Android launcher icon.

## 1.3.0

- Mobile navigation, code-block highlighting, AI chat and export upgrades.

## 1.2.0

- PNG pagination, custom fonts, writing time and AI thinking levels.
