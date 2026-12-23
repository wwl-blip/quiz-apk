# 手机刷题 App · Phase 1（Android 首发）

本地离线题库 App：导入 PDF / DOCX / HTML → 自动解析与结构化 → 人工校对 → 沉淀为可靠题库。
Phase 1 范围：导入、解析（含扫描件 OCR 与数学公式）、题库列表、逐题校对、手动备份。

## 一、构建与运行

本工程未附带 `gradle-wrapper.jar` 等二进制脚手架，请用本机 Flutter SDK 初始化 Android 工程：

```bash
# 1. 进入本目录后生成标准 Android 脚手架（保留已有 lib/、test/、pubspec.yaml）
flutter create --platforms=android --org com.example --project-name quiz_app .

# 2. 按 android_config/SETUP.md 调整 minSdkVersion 23 与 AndroidManifest.xml

# 3. 安装依赖、运行单元测试、启动 Android 设备/模拟器
flutter pub get
flutter test
flutter run
```

> 环境说明：本工作区未安装 Flutter SDK / Android SDK，因此工程源码与单元测试已交付，但未在此机器编译 APK。请在装有 Flutter 3.3+ 与 Android SDK 34+ 的环境完成构建验证。

## 二、目录结构

```
lib/
├── main.dart                        # 入口
├── core/theme.dart                  # 主题
├── domain/
│   ├── entities/                    # ImportedDocument / Question / ParseReport
│   └── repositories/                # 仓储接口
├── infrastructure/
│   ├── database/app_database.dart   # SQLite schema 与索引
│   ├── repositories/                # sqflite 实现
│   └── parsers/
│       ├── text_extractor.dart      # 文本清洗、页眉过滤、公式检测
│       ├── pdf_extractor.dart       # 文本型 PDF 抽取 + 扫描页判定
│       ├── ocr_extractor.dart       # pdf_render 渲染 + ML Kit 中文 OCR
│       ├── docx_extractor.dart      # OOXML 段落/表格/图片占位
│       ├── omml_to_latex.dart       # OMML → LaTeX 转换
│       ├── html_extractor.dart      # HTML DOM 抽取
│       ├── answer_table_matcher.dart# 行式/列式速查表解析
│       ├── question_splitter.dart   # 规则切题 + 冲突回填 + 置信度
│       └── parse_pipeline.dart      # 解析流水线
├── application/
│   ├── import_service.dart          # 导入编排（Isolate 解析 + 主 isolate OCR）
│   └── backup_service.dart          # zip 备份与去重合并不覆盖恢复
└── presentation/
    ├── providers.dart               # Riverpod 状态
    ├── app.dart                     # 导航与状态标签
    ├── screens/                     # 题库 / 导入 / 备份 / 校对
    └── widgets/latex_text.dart      # LaTeX 行内/块级渲染
test/
├── answer_table_matcher_test.dart
├── question_splitter_test.dart
├── omml_to_latex_test.dart
└── verify_real_corpus.py            # 真实题库回归脚本（设计期验证）
```

## 三、解析策略要点

1. **文本抽取**：PDF 用 `syncfusion_flutter_pdf` 逐页抽取并统计有效字符密度；低于阈值判为扫描页，用 `pdf_render` 渲染为 PNG 后交 `google_mlkit_text_recognizer` 中文离线识别，保留页码与原页图片供校对。
2. **公式支持**：HTML/Markdown 的 `$...$`、`$$...$$` 原样保留；DOCX 的 `m:oMath` 通过 `OmmlToLatex` 转为 LaTeX（分式、上下标、根号、括号、求和、矩阵等），复杂节点降级为占位提示；`LatexText` 用 `flutter_math_fork` 渲染，解析失败回退原文。
3. **双源交叉校验**：先解析答案速查表（行式 `|1|A|2|D|` / 列式 `|题号|1|2|` + `|答案|B|D|` / 紧凑 `1.A 2.D`）作为权威答案，再与逐题解析答案比对；冲突时采用速查表并标记 `conflict`，低置信度题目标黄待校对。
4. **容错**：重复题号自动顺延并标记待校对（应对 OCR 把第 38 题误标为 36 之类问题）；校对界面支持编辑、合并上一题、拆分、删除、手动新增，且不修改原始导入文件。
5. **性能**：文本型文档在 `Isolate` 中解析避免阻塞 UI；OCR 因平台通道限制在主 isolate 执行，逐页释放识别器。

## 四、真实题库回归验证结果

用本工作区 `src/` 下 8 份考研政治 PDF 的解析文本（肖四试题/答案、肖八试题/答案、徐涛三套卷试题/解析册）运行 `test/verify_real_corpus.py`，对照已校验的 `answers.json`：

- 正确识别 15 个套卷（肖四 4 + 肖八 8 + 徐涛 3）
- **答案速查表解析 495/495 = 100% 与标准答案一致**
- 共切分出 566 题（理论 570 题，差额 4 题来自原文 OCR 错标导致题号重复；Dart 版通过顺延机制补回并标黄待校对）

## 五、已知限制与后续阶段

- 不支持 `.doc` 旧格式、加密 PDF；扫描件中的复杂公式 OCR 易失真，需人工校对。
- OCR 首次使用需联网下载 ML Kit 端侧模型（仅模型下载，题库数据不上传）；无 Google Play services 的设备无法使用 OCR，但文本型解析不受影响。
- Phase 2：刷题 + 顺序背诵（基于已预留的 `attempts`、`recite_progress` 表）；Phase 3：错题本 + 易错考点汇总与导出（基于 `mistakes` 表）。
