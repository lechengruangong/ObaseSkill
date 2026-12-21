# 维护者说明

本文件面向维护本技能包的人，不是给 AI 读的。AI 读的是 `skills/obase-odm-config/SKILL.md`
及其 `references/`。

## 设计取舍

### 为什么是「精简入口 + 按主题拆分的 references」而不是一份大文档

技能目录下的内容遵循**渐进披露**：`SKILL.md` 是每次命中都会加载的入口，必须短、必须能直接指导行动；
细节放在 `references/` 下，模型**只在需要时**才去读对应的一两个文件。

> **现状（2026-12-19 重构）**：`SKILL.md` 原有约 160 KB / 1482 行，命中时会被不少客户端分块加载。现改为约 24 KB / 170 行的**入口与索引**：只保留适用范围、停走判据、硬约束速览、工作流骨架、输出与交付速览、溯源；原正文的完整规则**逐字迁移**到 9 个核心流程 reference（`preconditions.md`、`hard-constraints.md`、`domain-analysis.md`、`configuring.md`、`constructors.md`、`ordering-and-decisions.md`、`review-mode.md`、`output-conventions.md`、`delivery-report.md`），与原有 6 个深入资料共 15 个 reference。**没有删减内容**；后续新增规则优先放入对应主题的 reference，`SKILL.md` 不再堆长段落（软上限约 25 KB / 200 行）。

这带来两条硬性维护约束：

1. **`SKILL.md` 里必须有索引，让模型知道每个 reference 装了什么、什么时候读它**——否则 references 就等于不存在。改动 references 的文件划分或主题时必须同步更新 `SKILL.md` 的索引表。
2. **拆分/移动章节后必须同步更新所有交叉引用**：正文与 reference 之间用「文件名 + 小节名」互相指路（例如 `delivery-report.md` ③-quater、`configuring.md`「三个必查项」），不要留下只写「见本节」「见 SKILL.md 某节」的悬空引用；改完跑一次全目录链接/小节存在性检查。

### 为什么 references 是自包含的

技能会被复制、被 CLI 安装、被放进别人的仓库。如果正文里写「详见 `D:\某台机器上的\ObaseDoc\...`」，
换一台机器就失效了。因此所有规则、API、示例都**完整写进 references**，
官方资料只以**远程仓库地址**的形式作为溯源信息出现在 `SKILL.md` 末尾、各文件开头的引导段与各节的「原文」标注里。

**不要在任何交付文件里写本机绝对路径**（`D:\...` 之类）。仓库里的路径一律用仓库内相对路径、
**用正斜杠**，例如 `Src/Obase/Obase.Core/Odm/Builder/`；对官方资料的引用一律给
[ObaseDoc](https://github.com/lechengruangong/ObaseDoc) /
[Obase4DotNet](https://github.com/lechengruangong/Obase4DotNet) 的仓库地址加相对路径
（文档名是中文，链接里需 percent 编码）。
本机真实路径只应出现在你临时执行的维护命令里，不写进仓库。

> 上面这条只管**仓库内的引用写法**。例外是 `install.ps1` 的 `-Dest 'D:\my-tool\skills'`——它是
> 贴给用户改的命令行**示例值**，不是文件路径，保留即可。

### 版本口径：对外说「适用于 6.5+」，具体版本号只作核对记录

Obase 的次版本升级会引入**不兼容的配置改动**（6.4→6.5 的继承判别器就是例子）。
技能不声明适用版本，就会在用户升级 Obase 后悄悄给出错误配置。

因此分两层写，别混：

| 写给谁看 | 写什么 | 写在哪儿 |
|---|---|---|
| **使用者**（模型、读者） | **「本 Skill 适用于 Obase 6.5+」**——只给适用区间，不给某个小版本号 | `SKILL.md` 标题下、各 reference 开头、README |
| **维护者**（你） | **核对时依据的版本与源码依据**——留在维护侧，不写进技能正文 | 本文件「更新流程」的核对记录、`api-reference.md` §9 的「与文档的出入」、提交信息 |

理由：对外声明某个具体的小版本号，会让用更新版本的用户以为技能不适用，或以为必须锁到那个小版本；
而维护侧又必须记清"这一版是照哪个版本核对的"，否则下次升级无从比对。
**技能正文（`SKILL.md` 与 `references/`）里不出现具体核对版本号；核对依据记在维护侧。**

### 例外：新 API 的「起用版本」必须写，并给旧版本替代做法

上一条管的是**核对基线**（"这一版是照哪个版本核对的"），**不是** API 可用性。某能力只在较新版本才有、且旧版本有实质不同的做法时，**必须**在正文标出起用版本并给替代路径，否则用旧版本的用户照抄会编译不过或拿到错误的审阅结论。

- 现状：**③-quater 冗余配置清单**及其检查脚本依赖 **6.6.0 起**的配置项快照 API（`OdmValidator.ValidationResult.Model`/`Configuration`、`ModelBuilder.CreateConfigurationSnapshot()`）；入口版本说明写在 `SKILL.md` 顶部，完整内容在 `references/delivery-report.md` ③-quater、`references/review-mode.md` R4，6.5.x 及更早的做法放在 `references/api-reference.md` **§7.5**（代码层核对 → 反射读私有成员 → 自行 `Build()` 遍历模型）。
- 写法：用「X.Y.Z 起 / X.Y.Z 之前」描述，不给"核对基线"版本号；`SKILL.md` 顶部、`delivery-report.md`、`review-mode.md` 与 `api-reference.md` 必须互相能对上，改 API 或改版本门槛时一起改。
- 报告口径：目标工程版本低于起用版本时，交付报告要写明「按代码层核对（X.Y 无快照 API）」，别把人工核对冒充成机械审计。

## 交付工程的包引用版本

技能生成的项目里 `Obase.Core`（及提供器/扩展包）填什么版本，规则与"技能适用版本"是两件事：

| 场景 | 用什么版本 |
|---|---|
| 调用方项目/解决方案**已引用** Obase | **沿用它的版本**——查 `PackageReference`、`Directory.Packages.props`、`Directory.Build.props`、`obj/project.assets.json`；同一解决方案内必须一致 |
| 调用方项目**没引用** Obase | 取**官方 NuGet 的最新正式版**：`https://api.nuget.org/v3-flatcontainer/<包名>/index.json` 的 `versions` 里**最后一个不含 `-`** 的版本号 |
| 查不到（离线/私有源无包） | 让调用方给版本号；**不要**把版本写成"最新版"之类的占位符，也不要凭记忆编一个 |

维护时注意：技能正文里不写具体核对版本号，这样不论用户用 6.5 的哪个修订版，都不会以为技能不适用；
版本之间确有行为差异时，用「6.5.5 之前 / 6.5.5 起」这类相对说法描述，不写核对基线的那一个版本。
样例工程 `examples/validation-sample` 里引用的包版本按核对时实际用的最新正式版填，升级核对基线时同步更新它，并重跑一次确认退出码为 0。

## 更新流程

Obase 发布新版本时：

1. **升级核对基线**：技能正文不再记录具体核对版本号，所以这一步只确认推断规则与 API 有没有变化；
   （`SKILL.md` 与 README 的「适用于 6.5+」通常不用动——除非新版本跨了 6.5 这条线）。
2. **读变更日志**：拉到本机的 `Obase4DotNet/ChangeLogs/<新版本>.md`。注意这些文件是 **GBK 编码**，
   用 `Get-Content` 直接读会乱码（下面的路径按你本地的克隆位置替换）：

   ```powershell
   [System.Text.Encoding]::GetEncoding(936).GetString(
       [System.IO.File]::ReadAllBytes('<你本地的 Obase4DotNet>\ChangeLogs\6.6.0.md'))
   ```

3. **只挑配置相关条目**：`Obase.Core` 里涉及 `Odm.Builder.*`、`ModelBuilder`、
   完整性检查消息、`SerializationEntity` 之类的改动会影响本技能；查询/保存/连接池的改动通常不影响。
4. **对照源码核对**：以本地克隆里 `Src/Obase/Obase.Core/Odm/Builder/` 下的实际签名为准，
   把出入记进 `references/api-reference.md` 的「与文档的出入」小节（要带文件名与行号）。
5. **跑一遍样例**：`cd examples/validation-sample && dotnet run`，确认退出码为 0。
6. **改完检查结构与引用**：新增/移动内容后确认 `SKILL.md` 仍只保留入口与索引（未被堆长）、索引表覆盖全部 reference；全目录搜索 `references/<文件名>.md` 与 `「...」` 小节引用是否存在，避免留下指向 `SKILL.md` 旧章节的悬空引用。

> 各 reference 里「实测通过」的表述指的是**核对时实际跑过**，不是「适用于某个版本」的意思；
> 具体核对时的版本号记在提交信息与维护记录里，不写进技能正文。

## 发布与版本

- **单一版本号来源**：仓库根目录的 `version.txt`（三段式正式版号，如 `1.0.0`）。
- **变更记录**：`ChangeLogs/<版本>.md`，第一行必须是 `# <版本>`，正文即对应 GitHub Release 的内容；`ChangeLogs/README.md` 记录约定。
- **自动发布**：推送到 `main`（或对 `main` 手动运行 `Validate and Release`）后，`.github/workflows/release.yml` 依次：
  1. `validate`：运行 `.github/scripts/validate_skill.py`（检查版本号、变更记录、frontmatter、references 索引/引用/代码围栏与 `SKILL.md` 入口预算）与 `examples/validation-sample`；
  2. `release`：读取 `version.txt`，用 `gh release create` 创建同名 Tag 与标题「正式版<版本>」的 GitHub Release，正文取 `ChangeLogs/<版本>.md`；Release 已存在则跳过（幂等）；Tag 已存在但 Release 不存在时在该 Tag 上补建。
- **发布新版本的步骤**：
  1. 更新 `version.txt`（如 `1.1.0`）；
  2. 新增 `ChangeLogs/1.1.0.md`（第一行 `# 1.1.0`，写清变更）；
  3. 本地运行 `python .github/scripts/validate_skill.py` 与 `dotnet run --project examples/validation-sample/validation-sample.csproj`；
  4. 推送到 `main`，等待 Actions 完成并核对 Tag/Release。
- **手工补发**：若 Actions 不可用，可在本地打同名 Tag 并推送，再在 GitHub 上手工发布 Release，正文粘贴 `ChangeLogs/<版本>.md`；或修复 Actions 后手动运行 `Validate and Release`。

## 内容纪律

- **不要编造 API**。每个方法名都要能在源码或官方文档里找到出处；找不到就不写。
- **区分「文档说的」和「源码的确如此」**。两者冲突时以源码为准，并把冲突记进「与文档的出入」。
- **不要为了完整性而牺牲可用性**。技能是给模型执行的工作流，不是 API 大全——
  冷门、极少用到的重载可以只在 `api-reference.md` 里列签名，不要往 `SKILL.md` 里塞。
- **保持入口精简、细节进 references**。`SKILL.md` 只放索引、不可跳过的判据、硬约束速览、流程骨架与输出速览；新增/扩写大段规则、示例、脚本时放进对应主题的 reference，并在 `SKILL.md` 索引说明"何时读"。
- **示例必须能编译**。references 里的代码块要么是完整可编译的，要么明确标注为片段。
  凡是给了完整示例的地方，最好实际编译验证过。
- **改完 references 要重新验证**。本技能建立时，`SKILL.md` 与 `references/` 里的每一个完整 C# 示例
  都放进过临时工程（只引用 `Obase.Core`，版本取当时的最新正式版）实际编译并跑过 `OdmValidator`；
  一个漏掉变量保存的 `AssociationEnd<T>()` 就是靠这一步抓出来的（见 `advanced-configs-modeling.md` §1 的说明）。
  改动示例后请照 `examples/validation-sample` 的方式再跑一遍，别只做肉眼校对。
- **官方文档是会变的，第 9 节要跟着变**。`api-reference.md` 第 9 节的「与文档的出入」写的是
  **以下内容文档与源码有些许差别**；每轮核对时，先在官方文档里复查每一条，**把已经对上的条目删掉**，
  再回头同步别处受影响的表述——
  `post-generation-checklist.md`、`inference-and-validation.md` §10.3 这类交叉引用，
  以及 `advanced-configs-modeling.md` 里"某写法文档里是错的"之类的判断，都会因为文档更新而失效。
  这一节不是历史档案，读者只会拿它当"现在哪儿和文档不一样"来看。
  能直接改官方文档的场合（本机有 ObaseDoc 仓库时），更好的做法是**先把文档改对**，再从第 9 节删掉那一条。

## 新增技能

`skills/` 下的每个子目录只要含有效的 `SKILL.md`（YAML frontmatter 里有 `name` 和 `description`），
就会被 `install.ps1` 与 `npx skills` 自动发现并一并安装，不需要改脚本或改 README 的安装步骤
（但建议在 README 的目录树里补一行）。

## 已知缺口

- **只覆盖 .NET**。Java 平台的 API 命名与用法不同（官方文档有 `_java` 版本），尚未覆盖。
  将来若补齐，建议做成**独立的技能目录**（如 `skills/obase-odm-config-java/`），
  而不是在当前技能里塞双平台分支——`SKILL.md` 的篇幅预算撑不住。
- **不含查询与上下文增删改**。本技能只负责「把领域模型翻译成 ODM 配置」这一段。
  查询（`CreateSet` / `Include` / `SelectMany`）与上下文管理是另一件事，将来可作为独立技能。
