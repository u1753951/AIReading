# AI 拾读 · 国区版 1.3（6）

[AIReading.xcodeproj](AIReading.xcodeproj) 中的 `AIReadingCN` 用于开发运行。选择 iOS 17 或以上的 iPhone 模拟器后按 ⌘R。默认标识由 `CN_BUNDLE_ID` 设置，与个人版分开。本版已交付源码，尚未上架。

## 使用

选择「暂不联网」即可查看六篇手册和两节微课。选择联网后，可在「设置 → 订阅来源」调整论文与讲座的开关，在「人物订阅与出处」管理作者更新。关闭联网后保留本机缓存。

名录在 [AuthorDirectory.json](AIReading/People/AuthorDirectory.json)。新增作者时应核对署名、原始链接、来源许可和域名，沿用已有作者编号，更新名录版本和审核日期。图标和两段微课已随工程提供，生成工具位于 [Design](Design/)，正常构建无需重新生成。

## 构建与测试

在本目录下可以只编译通用模拟器产品。

```sh
xcodebuild -project AIReading.xcodeproj -scheme AIReadingCN -configuration Release \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath .local/DerivedData -jobs 1 build
```

开发测试使用 AIReadingCN 的 Debug 配置。可选 -only-testing:AIReadingTests -skip-testing:AIReadingTests/LiveTests 进行确定性测试。ChinaRelease 的 Release UI 分项需要空白的专用模拟器，名称必须包含「AIReading CN 1.3」。三项测试分别使用独立设备与状态，不能连续在同一存档上运行。testChineseFlow 会访问实源和外部原站，testHandbookScreens 使用离线手册，testRevoke 测试同意后撤回。任何实测都不要选用现用试用实例。

仓库不含发布签名、商店提交资料和设备记录。发布前仍需完成正式授权、合规与设备验证。
