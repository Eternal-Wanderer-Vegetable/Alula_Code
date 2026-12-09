# parity-cfg-17 工作区信任判定

Issue #195。应用级 `workspace-trust.json` 存放用户明确授予的本地文件 URI。判定按完整路径段计算继承，返回最具体的可信祖先。已保存工作区要求所有当前根与清单文件都可信，未保存多根工作区只检查当前根。根变化用新的根集合重算，授予和撤销通过独立的存储 API 写入。

## 用例

| 用例 | 复测步骤与预期 |
| --- | --- |
| 父目录、嵌套和同名根 | 授权 `trusted parent` 和其中的 `project/nested`。`project` 继承父目录，嵌套内的文件取更具体的授权。同名前缀 `trusted parent extra` 与另一目录下的同名 `project` 均不可信。 |
| 本地路径变体 | 用重复的尾部分隔符、点段、URI 编码、查询和片段访问同一资源。Windows 加测驱动器和路径大小写、localhost、普通及扩展 UNC 写法，以及不同 UNC 共享。相对路径、畸形 URI 和非本地资源不会获得授权。 |
| 根变更和清单位置 | 逐一加入、移除和重排同名的不可信根。工作区结果依次为可信、不可信、移除后可信。把有相同根的清单放到未授权目录，已保存工作区为不可信。 |
| 撤销与重启 | 独立 Dart 进程读取授予结果，另一进程撤销可信父目录。随后改写工作区清单的设置，再启动新进程，工作区及仅靠继承的根变为不可信，显式授权的嵌套根仍可信。 |
| 并发写入与失败 | 两个独立进程及当前进程的两个存储实例分别提交授权。写失败时重新加载已提交的授权，重试后检查撤销结果。遇到格式损坏或未知版本时按空授权读取，遗留临时文件与备份不参与判定。 |

## 固定参考

Code OSS 1.145.0，提交 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。参考探针调用该版本编译后的 `WorkspaceTrustManagementService`。Windows 实测五个资源及其授权来源，整工作区状态按未授权、授权、增加不可信根、移除该根的顺序得到 `false → true → false → true`。移出授权目录的清单返回 `false`。撤销父目录并用已保存的授权初始化新的参考服务，工作区、继承根、显式嵌套根得到 `false / false / true`。 [固定版服务和存储](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/workspaces/common/workspaceTrust.ts) · [本地文件提供程序大小写口径](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/files/node/diskFileSystemProvider.ts)

## 运行方式

```text
node tools/vscode-parity/parity-cfg-17-workspace-trust.mjs <已构建的固定 Code OSS 工作树>
bash scripts/build_core.sh
cd app
flutter test test/parity_cfg_17_workspace_trust_test.dart
```

授权按本地路径身份匹配。启动文件、信任管理交互及运行限制分别随 CFG-17 的后续消费路径验收。

## 本机验证

Windows 快速基线通过，Flutter 2,618 项通过、8 项跳过。增量专项及相邻配置、文件操作回归 41 项通过、1 项跳过。首轮专项发现通用路径比较键会折叠 UNC 的服务器边界，改用保留服务器与共享名的 URI 转换后复跑通过。

Windows 完整 `bash init.sh` 通过，Flutter 2,624 项通过、8 项跳过，Rust 工作区测试、Clippy 和核心库构建通过。`cargo fmt --check`、`flutter analyze --no-pub` 与仓库 harness（100/100）通过。

存储读取最多 1 MiB 和 4,096 条授权，按需异步读取。窗口可以按当前根集合求值，后台无需常驻的文件监控。macOS 实机路径行为留待平台复验。

GitNexus 全范围扫描覆盖 8 个文件，评级为 `CRITICAL`，扫描未报告 `partial` 或 `truncated`。新私有路径函数被关联到搜索结果、标题栏等现有流程。使用带文件路径的上游查询并核对 Dart 源码后，实际直接调用点都位于信任模块，跨文件引用位于专项测试。
