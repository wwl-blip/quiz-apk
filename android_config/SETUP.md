# Android 工程初始化说明

本目录不附带 `gradle-wrapper.jar` 等二进制文件。请用本机 Flutter SDK 生成标准 Android 脚手架后，再套用本工程代码：

```bash
# 1. 在 quiz_app 目录生成 Android 脚手架（不会覆盖已有 lib/ 与 pubspec.yaml）
flutter create --platforms=android --org com.example --project-name quiz_app .

# 2. 修改 android/app/build.gradle 中的 defaultConfig
#    minSdkVersion 23   （或 minSdk = 23，满足 ML Kit OCR 要求）
#    targetSdkVersion 35（或沿用 flutter.targetSdkVersion，需 >= 34）

# 3. 用下面的 AndroidManifest.xml 覆盖 android/app/src/main/AndroidManifest.xml

# 4. 安装依赖并运行测试
flutter pub get
flutter test
flutter run
```

## AndroidManifest.xml

```xml
<manifest xmlns:android="http://schemas.android.com/apk/res/android">
    <!-- 仅用于首次下载 ML Kit 端侧 OCR 模型；题库数据不上传任何服务器 -->
    <uses-permission android:name="android.permission.INTERNET"/>
    <application
        android:label="刷题背诵"
        android:name="${applicationName}"
        android:icon="@mipmap/ic_launcher">
        <activity
            android:name=".MainActivity"
            android:exported="true"
            android:launchMode="singleTop"
            android:taskAffinity=""
            android:theme="@style/LaunchTheme"
            android:configChanges="orientation|keyboardHidden|keyboard|screenSize|smallestScreenSize|locale|layoutDirection|fontScale|screenLayout|density|uiMode"
            android:hardwareAccelerated="true"
            android:windowSoftInputMode="adjustResize">
            <meta-data
              android:name="io.flutter.embedding.android.NormalTheme"
              android:resource="@style/NormalTheme"/>
            <intent-filter>
                <action android:name="android.intent.action.MAIN"/>
                <category android:name="android.intent.category.LAUNCHER"/>
            </intent-filter>
        </activity>
        <meta-data
            android:name="flutterEmbedding"
            android:value="2"/>
    </application>
</manifest>
```

## 注意事项

- `google_mlkit_text_recognizer` 不需要 `google-services.json`，模型由 Google Play services 按需下载并缓存，之后可离线识别。
- 若目标设备无 Google Play services（部分定制 ROM），OCR 会不可用；此时文本型 PDF/DOCX/HTML 解析仍全部可用，界面会给出提示。
- 首次 `flutter pub get` 若个别依赖版本解析冲突，按 pub 提示放宽对应版本号即可；核心解析引擎为纯 Dart，不依赖原生插件。
