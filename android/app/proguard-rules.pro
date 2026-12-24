# ML Kit 文本识别插件同时引用了未打包的印地语/日语/韩语可选模型类，
# 本项目只用中文 OCR，忽略这些未使用脚本的 R8 缺失警告。
-dontwarn com.google.mlkit.vision.text.devanagari.**
-dontwarn com.google.mlkit.vision.text.japanese.**
-dontwarn com.google.mlkit.vision.text.korean.**