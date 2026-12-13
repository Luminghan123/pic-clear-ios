# 图片变清晰 · iOS 版

把模糊照片变清晰的 iPhone App。Real-ESRGAN CoreML 模型，**完全在手机本地运行**，不上传图片，保护隐私。

## 安装（巨魔 TrollStore）

1. 手机需已安装巨魔（TrollStore），支持 iOS 14.0β2–16.6.1、16.7 RC、17.0。
2. 用 Safari 打开本项目 Release 里的 `pic-clear-unsigned.ipa`（固定标签 `ipa-latest`）。
3. 在「文件」App 里点 IPA → 共享 → 用 TrollStore 打开 → Install。
4. 系统要求：**iOS 15.0 及以上**（Core ML ML Program 的最低要求）。
   - 注意：若你的系统低于 15.0，虽在巨魔支持范围内，但 CoreML 模型无法运行。

## 使用

- 点「选图」挑一张照片
- 点「变清晰」开始处理，界面显示实时百分比进度
- 处理完点「对比」左右滑动看原图/结果，或点「保存到相册」

## 技术说明

- 模型：`LocalMuseAI/coreml-realesrgan-x4plus`（VincentGOURBIN 镜像），约 33 MB，4 倍放大，Float16，输入 256×256
- 推理：256×256 分块 + 羽化融合避免接缝；输入最长边限制 800 px 防止内存溢出
- 构建：GitHub Actions（macos-15）云端编译，ldid 假签名，无需 Mac、无需苹果开发者账号
- 代码：纯 SwiftUI + CoreML，零第三方依赖

## 边界说明

超分是「重建合理细节」，无法凭空还原丢失的人脸五官，请勿期待过度。未上架 App Store。
