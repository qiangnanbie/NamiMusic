# NamiMusic 内置试听专辑《三幕风景》— 素材来源与说明

本目录是 NamiMusic 的**内置离线试听专辑**，包含 3 首原创器乐小曲、3 张原创封面，
以及供播放器读取的 `tracks.json`。所有素材均为本项目原创生成，**不含任何采样、
第三方音乐、第三方图片或真实人物肖像**。

## 目录清单

| 文件 | 说明 |
| --- | --- |
| `tracks.json` | 曲目数组（见下），供播放器解析 |
| `coast-sunset.mp3` / `.jpg` | 第 1 首《海岸日落》（海岸日暮暖色调） |
| `night-tram.mp3` / `.jpg` | 第 2 首《雨夜电车》 |
| `valley-morning.mp3` / `.jpg` | 第 3 首《雾谷晨光》 |
| `../Tools/Demo/build_audio.py` | 音频合成脚本（numpy 加法/FM 合成，无采样） |
| `../Tools/Demo/build_covers.py` | 封面绘制脚本（numpy + Pillow 程序化绘制） |
| `../Tools/Demo/pack_demo.py` | 编码 MP3（ID3 + 内嵌封面）、写 `tracks.json`、完整校验 |

> 生成脚本放在 `NamiMusic/Tools/Demo/`，不进入应用包；本目录只保留媒体文件、
> `tracks.json` 与这份说明。

## tracks.json 结构

文件内容是一个 JSON 数组，每条为：

```json
{
  "id": "demo-coast-sunset",
  "title": "海岸日落",
  "artist": "Nami Studio",
  "album": "三幕风景",
  "audio": "coast-sunset.mp3",
  "cover": "coast-sunset.jpg",
  "lyrics": "[00:01.50]潮声把黄昏推近\n…"
}
```

- `audio` / `cover` 均为本目录（`NamiMusic/Demo/`）内文件名，不含路径。
- `lyrics` 为带 `[mm:ss.xx]` 时间戳的 LRC 文本（原创中文短诗 + 段尾「器乐渐远」）。
- 三条 `id`：`demo-coast-sunset`、`demo-night-tram`、`demo-valley-morning`；
  同一专辑 `三幕风景`，艺人 `Nami Studio`，`track` 编号 1–3 已写入 MP3 的 ID3。

## 音频：原创合成，无采样

三首曲子全部由 `Tools/Demo/build_audio.py` 用 numpy 逐样本合成，44.1 kHz 立体声，
经自定义卷积混响、频域均衡（切低频泥、抬临场与空气感）、Mid/Side 轻微加宽、
轻度软限幅后，按 −16 LUFS 目标响度母带处理（真峰值 ≤ −1.5 dBTP，峰值上限保护）。
没有任何外部音频采样、循环素材或第三方音源。

| # | 曲名 | 时长 | 速度/调性 | 编曲与结构（与 LRC 时间轴对应） |
| --- | --- | --- | --- | --- |
| 1 | 海岸日落 | 86.0 s | 80 BPM · F 大调 | 前奏（0–12 s：海浪 + 铺底 + 稀疏电钢琴）→ A 段（12–36 s：电钢琴主题、贝斯、轻鼓、沙锤）→ B 段（36–60 s：加弦乐长音、钟琴、完整鼓组）→ 分解（60–78 s：铺底 + 电钢琴慢旋律 + 海浪）→ 尾奏淡出（78–86 s）。乐器：FM 电钢琴、锯齿波铺底、低音、毛毡打击、钟琴、海浪噪声。 |
| 2 | 雨夜电车 | 77.5 s | 96 BPM · A 小调 | 前奏（0–10 s：雨声 + 铺底 + 琶音）→ A 段（10–30 s：电钢琴和弦、16 分拨弦琶音、四拍鼓、八分贝斯）→ B 段（30–50 s：主旋律锯齿合成器 + 延迟、开镲）→ 间奏（50–65 s：雨声变大、电钢琴旋律、低频电车隆隆）→ 回归淡出（65–77.5 s）。乐器：拨弦琶音、FM 电钢琴、贝斯、合成主音、鼓组（底鼓/军鼓/踩镲/沙锤）、雨声/滴水/电车隆隆噪声。 |
| 3 | 雾谷晨光 | 82.5 s | 72 BPM · 降 E 大调 | 3 个 8 小节循环：晨雾前奏（0–13.3 s：铺底 + 钢琴分解 + 钟琴 + 风声）→ 钢琴主题（13.3–53.3 s 四个乐句，逐句加弦乐与大提琴）→ 高潮（53.3–66.7 s：弦乐高声部、钢琴八度叠加）→ 回归淡出（66.7–82.5 s）。另有稀疏鸟鸣。乐器：毛毡钢琴、锯齿弦乐铺底、大提琴式低音、钟琴、风声、鸟鸣。 |

音量与格式（校验脚本 `Tools/Demo/pack_demo.py` 实测）：

| # | 文件 | 时长 | 格式 | 集成响度 | 真峰值 |
| --- | --- | --- | --- | --- | --- |
| 1 | coast-sunset.mp3 | 86.05 s | MP3 44.1 kHz 立体声 VBR (~q0) | −16.0 LUFS | −1.9 dBTP |
| 2 | night-tram.mp3 | 77.53 s | MP3 44.1 kHz 立体声 VBR (~q0) | −16.3 LUFS | −1.5 dBTP |
| 3 | valley-morning.mp3 | 82.55 s | MP3 44.1 kHz 立体声 VBR (~q0) | −16.0 LUFS | −8.3 dBTP |

每首曲目均带淡入（0.8–1.2 s）与较长淡出（5–6 s），首尾 100 ms 内电平趋近 0，
适合播放器里直接点播、循环或与下一曲交叉淡化。MP3 内嵌了各自的封面
（ID3 APIC，900×900 JPEG），并写入了标题、艺人、专辑、曲序号。

## 封面：原创程序化绘制

三张封面由 `Tools/Demo/build_covers.py` 程序化绘制（numpy 生成渐变、云/雨/雾噪声、
海面波纹、山脊、湖面与倒影，Pillow 绘制剪影、电车、文字等图层），均为原创艺术
插画/摄影感合成，未使用任何第三方图片、图库素材或真实照片。

| 封面 | 画面 | 主色调 |
| --- | --- | --- |
| `coast-sunset.jpg` | 海岸日暮：暖橙到深紫的晚霞、落日与海面光柱、岬角与灯塔剪影、海鸟、浪沫与湿沙、镜头光斑 | 暖橙 / 玫紫 |
| `night-tram.jpg` | 雨夜电车：深蓝夜色、亮窗电车与受电弓、霓虹招牌「夜行」、城市窗灯与散景、湿路面倒影、雨丝与涟漪 | 冷蓝 / 暖黄 |
| `valley-morning.jpg` | 雾谷晨光：淡金到粉蓝的晨空、层叠山脊与雾带、湖面与小舟、松林剪影、飞鸟 | 青绿 / 淡金 |

- 尺寸：900×900，JPEG（质量 93，渐进式）。
- 字体：标题使用系统自带的 **Noto Serif CJK SC**，副标题使用 **Noto Sans CJK SC**
  （SIL Open Font License 1.1，允许自由使用/嵌入渲染），仅用于封面文字排版。
- 三张封面统一在左下角署名「NAMI STUDIO · 三幕风景」，形成系列感。

## 版权与使用

- 音频、封面画面、曲名与歌词均为本项目原创生成（署名 Nami Studio），随 NamiMusic
  工程一起提供并用于其内置试听专辑；不包含任何第三方版权内容。
- 唯一涉及的第三方资产是封面排版所用的 Noto CJK 系统字体（OFL 1.1，非嵌入分发，
  仅输出渲染后的像素）。

## 复现方法

生成环境：Android 手机上的 Ubuntu 24.04（Python 3、numpy 2.5.5、Pillow 13.0.0、
ffmpeg 6.1.1），无需 Xcode / Java。

```bash
cd NamiMusic/Tools/Demo
python3 build_audio.py all     # 合成 3 首 WAV 到 /tmp/nami-build（约 80 秒）
python3 build_covers.py all    # 绘制 3 张 900×900 封面 JPG 到 Demo/
python3 pack_demo.py           # 编码 MP3（内嵌封面）、写 tracks.json、自动校验
python3 pack_demo.py --verify-only   # 仅重新校验
```

合成随机种子固定，音频与封面可重复生成（MP3 的 LAME 编码在同一 ffmpeg 版本下一致）。

## 校验项（`python3 Tools/Demo/pack_demo.py --verify-only` 全部通过）

- `tracks.json` 为 3 条数组，字段恰为 `{id,title,artist,album,audio,cover,lyrics}`，`id` 不重复。
- 音频文件存在，`ffprobe`：MP3 / 44100 Hz / 2 声道 / 时长 40–120 s，内嵌 900×900 封面流。
- `ffmpeg -v error -i <mp3> -f null -` 全量解码无错误。
- 封面存在且为 900×900 JPEG。
- LRC 每行匹配 `[mm:ss.xx]文本`，时间戳严格递增，末行早于音频结束时间（留 ≥1 s 余量）。
- 响度实测在 −16 LUFS 附近（−16.0 / −16.3 / −16.0 LUFS），真峰值 ≤ −1.5 dBTP。
