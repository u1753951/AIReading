# 构建与测试

以下命令从个人版工程目录执行。请单独打开 [AIReading.xcodeproj](../AIReading.xcodeproj)，无需安装其他工程或下载外部依赖。

## 只编译模拟器产品

```sh
xcodebuild -project AIReading.xcodeproj -scheme AIReading -configuration Release \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath .local/DerivedData -jobs 1 build
```

## 可选的本地检查

名录和授权适配器的合成测试仅需 Python 3 标准库。

```sh
python3 -B Tools/People/directory.py validate
(cd Tools/People && python3 -B -m unittest -v test_provider)
```

使用空白的专用模拟器执行单元测试。先将环境变量 `DEVICE` 设为该模拟器的标识，再从个人版工程目录运行以下命令。`Tools/Isolated.xcconfig` 仅为隔离测试设置应用标识，请勿用于正式产品。

```sh
: "${DEVICE:?请先设置专属模拟器的 UDID}"
DEST="platform=iOS Simulator,id=$DEVICE"
DD=$(mktemp -d)
xcodebuild -project AIReading.xcodeproj -scheme AIReading -configuration Debug \
  -destination "$DEST" -derivedDataPath "$DD/tests" -jobs 1 \
  -parallel-testing-enabled NO -maximum-concurrent-test-simulator-destinations 1 \
  -xcconfig Tools/Isolated.xcconfig test -only-testing:AIReadingTests \
  -skip-testing:AIReadingTests/LiveTests -skip-testing:AIReadingTests/AuthorLiveTests
```

上述命令排除 `LiveTests` 和 `AuthorLiveTests`。完整套件还会访问真实来源，打开外部网页，并在测试容器中修改状态。运行界面测试前请先核对所选设备和网络环境。

## 资源与工具

[名录维护](Providers.md) 和 [来源说明](Sources.md) 对应本工程的 `AIReading/People`。`Tools/local_guide.py` 仅在自行准备本地模型及运行器后使用。`Tools/package_personal.py` 可从当前个人版目录导出独立源码包。将输出文件放在整个仓库之外，避免把私人资料或历史输出带入源码树。
