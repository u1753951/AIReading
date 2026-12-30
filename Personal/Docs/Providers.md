# 名录与授权适配

## 版本化名录

以下命令从个人版工程目录执行。涉及外部输入、输出和备份的命令使用环境变量 `AUTHOR_DATA`，请预先将它设为仓库之外的专用私有目录。

维护文件 `AIReading/People/AuthorDirectory.json`，随应用构建发布。无后台名单服务。开机从包内校验加载，无下载、无远程执行。`schema` 为结构版本 1，`version` 为递增整数，`reviewed` 是最近核实日期。改名、换岗、增加来源时沿用原 `id`，不回收退役 ID。关注记录按 ID 存在独立文件，名录下架作者只暂时隐藏。重新加入同一 ID 会恢复选择。渠道绑定变更会在读入时排除旧内容，避免误归给新账号。

1. 在源码树外复制名录作为候选。核验机构资料、姓名和别名、账号持有者、主题相关性、使用许可与至少两条单条来源样本。姓名相同不足以建立关联。按月或职位、账号变化时复核。不能确证归属时删除渠道，保留作者 ID 历史。
2. `evidence` 对应作者身份，`proof` 对应该来源。每人每种平台至多一个渠道。`site` 只有主页。`blog` 必须是同站作者 RSS/Atom，固定标题及锚定路径表达式，混合署名源须提供严格 `byline`。`essays` 当前仅支持已核验的 Dario 本人站点。`mastodon` 从实例公开 lookup 核对稳定账号 ID、主页地址和公开索引选择，固定 `limit=40&exclude_replies=true&exclude_reblogs=true`。不得添加通用搜索或媒体提及。
3. 提高版本号、改核查日期。运行以下命令。`install` 和 `rollback` 均要求人工复核、源码树外的全新备份路径。回退将旧内容作为更高版本发布。先在新副本操作，并核对工具打印的增删 ID 和绑定变更。
   
```sh
python3 -B Tools/People/directory.py validate
python3 -B Tools/People/directory.py validate "$AUTHOR_DATA/authors-next.json"
python3 -B Tools/People/directory.py install "$AUTHOR_DATA/authors-next.json" --backup "$AUTHOR_DATA/authors-before.json" --reviewed
(cd Tools/People && python3 -B -m unittest -v test_provider)
```

若需要回退，在同一副本执行以下命令。

```sh
python3 -B Tools/People/directory.py rollback "$AUTHOR_DATA/authors-before.json" --backup "$AUTHOR_DATA/authors-withdrawn.json" --reviewed
python3 -B Tools/People/directory.py validate
```

4. 按 [构建与集成](Integration.md) 回归 冷启动、PeopleTests 及真源测试，确认每条署名、回链和错误状态后重新构建。新版工程发布或安装后，名录才会生效。工具只能校验结构，人工须阻止把旧 ID 交给不同作者、构造过于宽泛的正则、私网地址或不可信网站。提供方数目变动时应同步调整明示许可和验收基线。

## 扩充公开镜像

1. 保留作者稳定 ID。用个人站、机构资料或可核对账号的原始记录交叉核实本人，确认 RSS 可公开使用。缺席、无内容、无法辨认的账号只标注 `mirrorIssue`。同名与用户名相似不能作为依据。
2. 在该作者的 `sources` 中登记准确大小写的 `x` 主页和一条 `mirror`。后者 `page` 必须为 `https://nitter.gq/<handle>`，`feed` 必须是该主页加 `/rss`，`title` 逐字固定为实际频道标题，`proof` 给出账号归属依据。禁止把镜像登记为获准快照。标题、域名或用户变更时必须复核再发布。继续执行上面的校验、版本递增、备份和回退步骤。
3. 匿名请求不带 Cookie 或凭据，不跟随重定向。先核对频道标题、主页及 Atom self，再逐条校验 dc:creator、RFC 发布时间、账号和十进制帖号。兼容数字 GUID 与完全等于该镜像单帖链接的旧式 GUID。按帖号合并，时间倒序，每人保留最多 60 条，按最近一次在源里检出的时间最多展示 24 小时。改动绑定会使旧缓存失效；删除原帖不一定会立刻反映在缓存中。
4. 同站最多两路并发。RSS 的 TTL 以分钟计，缺省 40，最少 10。成功后自动与手动都等待该期限。普通失败等待 10 分钟，429 服从重试时间，同站未发出的请求暂停。遇到禁止访问时不切站，按服务要求停用或复核。应用只在前台检查、用户刷新或系统授予的后台窗口内运行。
5. 合成测试使用 `MirrorTests`，离线界面回归使用 `PeopleFlowTests/testMirrorConsentAndOfflineFailure`。只在本人决定访问这些公开源后，用独立设备在 Xcode 测试环境中设置 `ALLOW_PUBLIC_MIRROR_TEST=1`，单独运行 `AuthorLiveTests/testPublicMirrorFeeds`。与上一次应用或工具的抓取至少间隔频道声明的 TTL。测试按下载数据做本地重放，不提交抓取结果。

## 四类需授权来源

当前个人包无可用令牌或代管服务，四类官方授权自动渠道都关闭。X 镜像与获准接口单独配置。`Tools/People/provider.py` 是运营端工具，未嵌入 App。联网模式只使用提供方官方域名，拒绝重定向和环境代理，不读取浏览器或用户私人会话。下列步骤仅在取得对应平台的读取、展示、缓存、快照分发、撤稿和删除许可后使用。

1. 维护者审核作者与稳定账号，将 `kind` 设为 `x`、`facebook`、`weibo` 或 `red`。登记 HTTPS 主页 `page` 和身份凭据链接 `proof`。独立核验 `account`，X、Facebook 页面及微博为数字字符串，小红书为 24 位小写十六进制值。`grant` 是内部非敏感审核记录编号，禁止写入凭证，`feed` 指向运营者可控且经批准的独立 HTTPS JSON 地址，禁止带口令、查询参数或个人标识令牌。没有该地址和发放许可时，保留主页条目，省略 `feed` 与 `grant`。
2. 可离线导入已获准的提供方原始 JSON。X 使用 `data[]` 和 `includes.users[]`，Facebook 使用页面 `data[]`，微博使用 `statuses[]`。小红书只允许已审核的合作导出 `notes[]`，每条含 `author_id`、`type=original`、`public=true`、`sensitive=false`、`note_id`、`url`、`text` 和 ISO 8601 `created_at`。完整字段样本见 `Tools/People/test_provider.py`，其测试 ID 和模拟数据不随应用发布。

```sh
python3 -B Tools/People/provider.py "$PERSON_ID" "$KIND" "$AUTHOR_DATA/result.json" \
  --directory "$AUTHOR_DATA/approved-directory.json" --approved-export "$AUTHOR_DATA/approved-input.json"
```

3. 只有已批准、已核实用途及预算的 X、Facebook 页面和微博接口才可使用 `--authorized-live`。凭证由运营者安全地注入单个进程的 `SHIDU_PROVIDER_TOKEN`，勿在源码、命令行、公开日志或客户端中提供。X 读取 v2 user tweets 并复核 author_id 与用户名，过滤 referenced_tweets。Facebook 仅保留 v27.0 页面 posts 返回中作者一致、原文明确的文本状态，只接受固定 permalink 形式。微博只对已授权作者调用 user_timeline，过滤转发、回复、长文截断与非公开状态。微博接口使用查询字段传令牌，部署时禁止记录请求 URL。未验证的字段、权限版本或链接格式变化需先修订适配器再启用。

```sh
python3 -B Tools/People/provider.py "$PERSON_ID" "$KIND" "$AUTHOR_DATA/result.json" \
  --directory "$AUTHOR_DATA/approved-directory.json" --authorized-live
```

4. 工具原子写入 `schema=1`、`platform`、`account`、`person`、`generated`、`items`。每条有 `authorID`、`id`、`link`、`text`、`relation=original`、`published`、`sensitive`。未通过核验的非空批次若全部被过滤则失败，保留先前输出。服务端还须依据实际平台许可补充适用的安全分级、展示格式、限流、撤销和删帖同步。若平台只允许分发 ID 或禁止当前摘录长度、存储周期、链路，则此模式不应启用。
5. 经单独授权后才可配置发布位置和周期任务。iOS 对源端点使用系统 HTTPS 验证，会复核渠道绑定、内容 ID 与原始链接、作者 ID、时间及敏感标记，拒绝生成超过 1 小时、来自未来或超过 100 条的快照。快照服务必须可信，当前没有离线签名更新或通用用户口令托管。应用不会上传关注列表。遇 401/403 标为受限，404/410 标为失效，429 尊重 Retry-After 或重置时间。没有任何已部署的定时任务。本次只验证转换逻辑、API 请求构造和 App 对测试数据的拒收条件，未验证受限平台的真实授权返回。
