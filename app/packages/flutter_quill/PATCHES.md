# flutter_quill 本地补丁

上游：`flutter_quill 11.6.0`（MIT，见 LICENSE）。

这是为了长文性能而做的本地副本，通过 `app/pubspec.yaml` 的
`dependency_overrides` 使用。升级上游时请把这些改动重新应用一遍。

## 改了什么

- `lib/src/document/nodes/line.dart`
  - 新增 `Line.renderRevision`。每次段落内容 / 样式真正变化时自增。
  - 在 `insert`、`retain`、`delete`、`_format`、`applyStyle`、`clearStyle`
    中维护版本号；块级样式变化时同时标记同一 Block 里的兄弟行。

- `lib/src/editor/raw_editor/raw_editor_state.dart`
  - 新增按 `Line` 缓存的段落 widget（含 `Directionality` 与
    `EditableTextLine`）。
  - 未改动的段落直接返回上一帧的同一个 widget 实例，Flutter 的
    `updateChild` 会跳过整棵子树的 build / layout。
  - 段落缓存会在主题、输入法组字范围、选区进入/离开段落、焦点、
    readOnly、自定义样式等情况下正确失效。
  - 只对真正变化的段落重新构建，删除/合并后的旧段落按需清理。
  - 构建时顺序累计段落偏移，用于选区与输入法组字的缓存判定，避免从每段向前回查。

## 为什么

Quill 默认在每次按键时重建整篇文档的所有段落。2200 段、23000 字的
长文里，单次按键会重建 2000+ 个段落；上面的缓存把每次按键的重建量
降到 1 个段落，长文输入从约 40–54ms 降到约 21–38ms（Windows release
实测，2530 段）。功能与视觉不变。
