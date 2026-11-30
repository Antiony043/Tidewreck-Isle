# 中文字体来源

字体为 Google Fonts 提供的 Noto Sans SC，使用 SIL Open Font License 1.1；保留 [原始许可证](OFL-NotoSansSC.txt)。文件内容未修改，仅本地文件名简化为 `NotoSansSC.ttf`；字体内部名称和版权信息不变。

- 固定来源提交：`google/fonts@fbe81817505e8aeadc53cc7a38a2b76fb57c333e`。
- [原始字体](https://github.com/google/fonts/blob/fbe81817505e8aeadc53cc7a38a2b76fb57c333e/ofl/notosanssc/NotoSansSC%5Bwght%5D.ttf)、[元数据](https://github.com/google/fonts/blob/fbe81817505e8aeadc53cc7a38a2b76fb57c333e/ofl/notosanssc/METADATA.pb)、[许可证](https://github.com/google/fonts/blob/fbe81817505e8aeadc53cc7a38a2b76fb57c333e/ofl/notosanssc/OFL.txt)。
- 字节数：17772300。
- 字体 Git blob SHA1：`fb0637bafbcd804fe32152370a1225990745b4bc`，与官方 API 元数据一致。
- 本地 SHA256：`a3041811a78c361b1de50f953c805e0244951c21c5bd412f7232ef0d899af0da`；这是实际文件校验值，未冒称官方发布的 SHA256。
- 许可证 Git blob SHA1：`1c9f43281b8f216c5461fe9ac729afbade7724e4`，与官方元数据一致。

下载于 2026-11-05，经固定提交 HTTPS 地址获取，并核对文件大小、Git blob 和本地哈希。二进制通过用户已授权的 aria2 获取，来源和许可文本经 fetch-mcp 获取。

实际字体的 `wght` 轴范围为 100—900、默认值为 100。[常规字体资源](noto_sans_sc_regular.tres) 以 OpenType 数字标签 `2003265652`（`0x77676874`）选用 400，作为 [游戏界面主题](../ui/game_theme.tres) 的 24 像素默认字体。

实际 GPU 对照发现，当前 Godot 4.7.2 将字符串 `"wght"` 配置的三个字重归为同一字体 RID，呈现均为默认极细体；[引擎源码](https://github.com/godotengine/godot/blob/4.7.2-stable/scene/resources/font.cpp) 的 `FontFile::find_variation` 使用数字标签或标准轴名进行缓存匹配。改为数字标签后，100/400/600 字重使用不同 RID，同一文字像素墨量分别约为 811/1798/2431。回归测试读取实际 TextServer 变体坐标，避免仅验证资源字典里写了 400。字体原文件不变，许可和哈希仍如上。

字体已接入游戏菜单和会话界面；完整 UI 字符覆盖与最终显示矩阵继续随界面任务验收。
