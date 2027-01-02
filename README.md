# 词根地图 · WordRoot

词根地图是一款面向中文零基础成人的 100 天 iPhone 英语课程。第 1 天从喝水的 `drink` 起步，第 2 天学习表示帮助的 `help`。课程随后从日常交流延伸到旅行和其他生活场景。当前源码版本为 **1.0（构建 61）**。

打开「课程」，点「跟我学第一课」。先听完整单词、看中文意思，再把它拆开记。例如 `portable` 是「便携的」，`port` 表示携带，`-able` 表示能够。点某一部分的喇叭，会先听到完整单词，再听到这个词里刚刚亮起的那段原声。学完后可以一眼看全这个词族，再听单词、选中文意思。答错的词会在本轮再出现，到期卡会回到首页。

第 22 天先听懂「按门边的按钮」，从 `press` 连到 `button` 和 `door`，再学完这个词族。第 41 天你当住客，练习把预订改到周五。课后点「换个条件试一句」，隔天首页会给一个新条件。可以先自己想，再按需听示范，写下的英语会随学习备份保存。

- 100 天从日常生活逐步进入旅行和其他表达。63 个词族与 850 个常用词穿插教学，按词义标识合并后一共 1,333 个学习条目。
- 学习页顶部保留本课词根及其读音。点音标旁的喇叭就能留在当前页听发音，还可以展开中文近音和重音提示。
- 英文单词、例句和卡片默认由 Heart 美式女声朗读。在「设置」里可以换成另外 9 种美式声音：女声 Bella、Sarah、Kore、Aoede、Nova、Alloy，男声 Michael、Fenrir、Puck。普通话讲解使用晓晓。所有朗读都能离线播放。
- Heart 的整句和每种声音的单词是提前录好的；其他声音的整句由手机现场合成，第一次听某一句可能要等一两秒，合成过的存在手机里（最多 100 MB）。点词根时播放的整词和那一小段、讲解里夹着的英文，还有所选声音读不清的个别短词，由 Heart 朗读。
- 例句下面的「逐段看意思」按短语列出中文，在「设置」里可以选直接显示或点击显示（默认点击显示）。设置页最下面写着版本号和构建号。
- 学习记录在本机保存，支持导入和导出备份。
- 学完 100 天可以接着往 B2 学：「第二阶段」165 课补齐牛津 3000 的 A1–A2、B1、B2 词（共 1,951 词），「语法」20 课（B1、B2 各 10 课），「读一读，说一说」20 篇短文，「听一听，写一写」20 段听力和写作，「水平测」B1、B2 各一套。学什么、怎么排、验证到了哪一步、还没做什么，见[进阶方案](docs/进阶方案.md)。

## 全部课程直接可学

词根地图不设开通、订阅或购买：100 天课程、词根地图、第二阶段、语法、短文和听力，装好就能全部学习，也没有任何上锁的课。

## 在 iPhone 使用

此版本以完整源码发布。开发者可用 Xcode 签名安装。目前本项目没有发布面向普通用户的 App Store 或 TestFlight 安装链接。

## 从源码运行

使用装有 iOS 模拟器的 Xcode 和 [Git LFS](https://git-lfs.com/)。最低部署目标为 iOS 17。已验证的开发环境为 Xcode 27.2。

```sh
git lfs install
git clone https://github.com/qmw2222-art/WordRoot.git
cd WordRoot
git lfs pull
open WordRoot.xcodeproj
```

在 Xcode 选择 **WordRoot** 和一个 iPhone 模拟器，按 **⌘R**。首次构建时 Swift Package Manager 会获取锁定版本的 SwiftFSRS。按 **⌘U** 可运行 UI 测试。在自己的 iPhone 上运行时，在 Signing & Capabilities 选择自己的开发团队，并调整 App 与测试目标的 Bundle Identifier。

从 Git LFS 拉取离线音库后即可运行课程。当前课程音库包含整词、例句和老师讲解，以及从本词原声提取的 739 段构词示范。仓库保留了早期社区录音及其署名。需要重新生成课程音频时，参见[课程朗读工具](Tools/render_lesson_audio.py)。百日课和之后的 B1、B2 词汇课、语法课、短文、听力、水平测都已配音。`LessonAudio.sqlite` 是 Heart 的全部录音和中文讲解，`WordVoices.sqlite` 是其他 9 种声音的单词。这 9 种声音的整句由手机用 `SentenceVoice.onnx`（Kokoro v1.0 int8）和 ONNX Runtime 合成，手机上没有发音词典，要读的音标都在 `SentenceSounds.sqlite` 里。

改了课程内容以后，在渲染工具的 Python 环境里运行这两条：

- `python Tools/check_lesson_audio.py`：要录的都录了没有，应当输出 `0 missing`；缺的录音用渲染工具补录。
- `python Tools/pack_sentence_sounds.py --voices voices-v1.0.bin`：重新打包句子的音标，应当输出 `0 problems`。没打包的句子只有 Heart 会读。

录音没有人逐条听过，所以靠下面这些不出声的办法修正和检查，都在渲染工具的 Python 环境里运行：

- **读音修正表。** 配音会读错的多音字和同形异音词记在 `Tools/mandarin_readings.txt`（比如「教你」的教、「不可数」的数）和 `Tools/english_readings.txt`（比如 houses、金属的 lead、现在时的 read），渲染前按表改读法。`python Tools/mandarin_readings.py` 和 `python Tools/english_readings.py` 检查表里每一条都用得上，应当输出 `0 problems`；加 `--keys` 列出读法因此改变、需要重录的录音。
- **每种声音的短词读法。** 不到一秒的单词最容易读坏。Heart 的读法记在 `Tools/citation_readings.json`，其他声音另外记在 `Tools/voice_readings.json`；写着 `heart` 的读音这个声音读不清，不录，由 Heart 代读。
- **信号体检。** `python Tools/check_lesson_audio_signal.py` 把每条录音解码出来量一遍：能解码、有声音、音量和峰值在范围内、头尾没有长空白。应当输出 `0 problems`。
- **识别回听。** `python Tools/hear_lesson_audio.py --report heard.jsonl` 让语音识别把录音听写回来（另需 mlx-whisper，Apple 芯片），`python Tools/compare_heard_audio.py heard.jsonl` 把听到的和课文对照。识别模型会按上下文猜字，它列出的是值得人去听的地方，不是结论。
- **读音打分。** 同形异音词改得对不对，听写看不出来：/rid/ 和 /rɛd/ 都会被写成 read。`python Tools/weigh_heard_readings.py --before 改之前的音库.sqlite` 让识别模型给两种写法各打一个分（reed 和 red），再比较改之前和改之后的录音朝哪一边移动。要查的句子记在 `Tools/heard_reading_pairs.json`，应当输出 `0 problems`。

构词示范是在整词录音上手工对过时间的：重录一个带构词示范的单词，要按 `Tools/word_part_times.json` 重新对时间。只有新录音和原来是同一段语音、只是音量不同（长度相同、波形相关度 0.99 以上）时，才可以沿用原来的时间，把记录里的指纹换成新录音的，再重切示范。

## 推送和发布之前

[飞行手册](docs/飞行手册.md)写着这个应用的硬限制（流量、体积、耗电、学习记录）、检查单和出事时怎么办。推送之前运行 `python3 -I Tools/preflight.py`，发布之前加上 `--app <WordRoot.app>`，应当输出 `0 problems`。

## 许可

项目代码采用 MIT 许可，850 常用词数据文件采用 CC BY-SA 4.0。每条真人录音保留各自的署名和许可。[代码许可](LICENSE) · [资源署名与许可](WordRoot/Content/ThirdPartyNotices.txt) · [逐条录音出处](WordRoot/Content/word-audio-credits.json)
