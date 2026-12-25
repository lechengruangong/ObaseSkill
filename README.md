# ObaseSkill

为 AI 编码助手准备的 **Obase 对象数据模型（ODM）配置技能包**。

Obase 是一款开源的存储抽象层框架中间件（ORM），使用它的第一步是把领域模型翻译成写在
`ContextConfigProvider.CreateModel(ModelBuilder modelBuilder)` 里的配置代码。这份配置有一套自己的
术语、推断规则和完整性检查，写错一处往往要到运行时才报 `IntegrityCheckFailException`。

本 Skill 由 **Obase 官方开源发布**，为的是让社区更简单地用上 Obase。
它把官方文档与源码里分散的配置知识蒸馏成一个 **Agent Skill**。任何支持 `SKILL.md` 约定的 AI 工具
装上它之后，都能按 Obase 的推断规则正确地写出、审阅和修复这份配置，不必逐个翻文档、反复试错。

## 内容

```
ObaseSkill/
├── skills/
│   └── obase-odm-config/            # 技能本体，一个目录一个技能
│       ├── SKILL.md                 # 入口与索引（精简版）：停走判据、硬约束速览、工作流骨架
│       └── references/              # 按需加载的完整资料（渐进披露）
│           ├── preconditions.md               # 第 0 步/附则完整版：编译前置、A/B 类、B 类确认
│           ├── hard-constraints.md            # 四条硬约束 + 同等级规则完整版
│           ├── domain-analysis.md             # 第 1 步完整版：类型判定、联合主键实体化、外部包层次
│           ├── configuring.md                 # 第 2 步：基础配方、分段验证、关联引用、三个必查项
│           ├── constructors.md                # 构造器与构造参数、Map 用法、HasConstructor 三写法
│           ├── ordering-and-decisions.md      # 配置顺序、写前决策与继承对齐等
│           ├── review-mode.md                 # 审阅已有配置（R1–R6）
│           ├── output-conventions.md          # 输出约定完整版：拆分、项目、校验工程、版本
│           ├── delivery-report.md             # 交付报告完整版（含 ③-ter/③-quater 与检查脚本）
│           ├── api-reference.md               # 配置建造器 API：签名/默认值/何时必须显式配置
│           ├── inference-and-validation.md    # 推断规则、建模流程、完整性检查错误速查
│           ├── advanced-configs-modeling.md   # 继承、多隐式关系、自关联、显式化、序列化
│           ├── advanced-configs-runtime.md    # 逻辑删除、多租户、并发、通知、DI、事务、扩展点
│           ├── worked-examples.md             # 从领域类到配置的完整推演范例
│           └── post-generation-checklist.md   # 交付前自检清单 + OdmValidator 校验法
├── examples/
│   ├── README.md                    # 样例说明
│   └── validation-sample/           # 可运行的最小工程：不连数据库校验一份 ODM 配置
├── install.ps1                      # Windows 一键安装到本机各 AI 工具
├── MAINTAINING.md                   # 维护者说明：设计取舍、更新流程、内容纪律
├── LICENSE
└── README.md
```

`SKILL.md` 是精简的**入口与索引**（约 170 行）：只保留任务分派、停走判据、硬约束速览、工作流骨架与输出速览；
完整规则、配方、示例和报告模板都在 `references/` 下按主题拆分（`preconditions.md`、`hard-constraints.md`、`domain-analysis.md`、`configuring.md`、`constructors.md`、`ordering-and-decisions.md`、`review-mode.md`、`output-conventions.md`、`delivery-report.md` 以及原有的 6 个深入资料）。模型命中技能时先读 `SKILL.md`，再按索引只读当前任务相关的 reference——既不会因入口过长被分块加载，也能查到完整细节。

技能适用于 **Obase 6.5+、.NET 平台**。Java 平台暂未覆盖。

## 这个技能解决什么

把 C# 领域模型翻译成 Obase 的对象数据模型配置，或反过来审阅、修复一份已有的配置。产物是写在
`protected override void CreateModel(ModelBuilder modelBuilder)` 里的一段 C# 代码。

**不覆盖**：查询（LINQ / `CreateSet`）、上下文的增删改、领域建模本身的设计。

**领域类不一定在你要配置的那个项目里。**被要求配置的项目常常本身就是一个基础设施（Infrastructure）项目，
里面只有 `ContextConfigProvider` 子类、配置骨架、DI 注册，领域类全在它引用的 NuGet 包里。
技能会先判定这一点，并**要求调用方确认"为引用的哪个包做配置"之后再动手**（列出全部候选包与包内的领域类型），
不会自行挑一个包开配。判定方法与提问格式见 `references/preconditions.md`「第 0 步附则」与 `references/post-generation-checklist.md` A0-2 / D3。

**交付的工程引用哪个 Obase 版本**：项目/解决方案**已经引用** Obase 就**沿用它的版本**（同一解决方案内保持一致）；
**没有引用**时，取**官方 NuGet 上的最新正式版**（在 `api.nuget.org` 上查，跳过 `-rc` / `-beta` 这类预发布版），
并在交付报告里写明每个 Obase 包的版本与取值依据。查不到（离线、私有源没有）就向调用方要版本号，不猜、不留占位符。
判定依据见 `references/output-conventions.md`「引用哪个 Obase 版本」与 `references/post-generation-checklist.md` A10.1。

references 里的所有配置示例都已用 `Obase.Core` 实际跑过 `OdmValidator`（不连数据库即可建模型）。
与官方文档仍存在的差异（含无法编译的写法）记在 `references/api-reference.md` 的「与文档的出入」里。

## 安装

三种方式，任选其一。

> 本仓库已发布在 GitHub：<https://github.com/lechengruangong/ObaseSkill>（当前版本见 `version.txt`，变更记录见 `ChangeLogs/`）。
> 方式一、方式二可直接使用下面的命令；只想本地试用或不方便访问 GitHub 时，用方式三把 `skills/obase-odm-config` 目录放到工具的 skills 根目录即可。

### 方式一：跨工具 CLI

如果本机有 Node.js，[skills CLI](https://github.com/vercel-labs/skills) 能识别 80 多个工具并自动装到各自的目录。执行：

```bash
# 查看有哪些技能
npx skills add lechengruangong/ObaseSkill --list

# 装到所有检测到的工具（用户级）
npx skills add lechengruangong/ObaseSkill -g

# 只装到指定工具
npx skills add lechengruangong/ObaseSkill -g -a claude-code -a cursor -a codex
```

本项目路径已经是 CLI 默认识别的 `skills/<name>/SKILL.md` 布局，无需任何额外配置。

### 方式二：本仓库的安装脚本（Windows）

先克隆本仓库：

```powershell
git clone https://github.com/lechengruangong/ObaseSkill.git
cd ObaseSkill

# 先看看会装到哪些目录（不改动任何文件）
.\install.ps1 -WhatIfTargets -Target all

# 装到 DSH
.\install.ps1

# 装到一批工具
.\install.ps1 -Target claude,cursor,agents -Force

# 装到自定义目录
.\install.ps1 -Dest 'D:\my-tool\skills'
```

脚本会**创建目录联接（Junction）**而不是复制，因此 `git pull` 一次，所有已安装的工具同时拿到最新内容。
加 `-Copy` 则改为复制副本（适合无法创建联接的环境，但不会自动更新）。

> 首次运行若提示「running scripts is disabled」，用
> `powershell -ExecutionPolicy Bypass -File .\install.ps1` 绕过，或先执行
> `Set-ExecutionPolicy -Scope CurrentUser RemoteSigned`。

### 方式三：手动放置

技能发现的一般规则是「扫描某个根目录下**一层**的 `<name>/SKILL.md`」。因此无论用哪种工具，
只要把 **`skills/obase-odm-config` 这个目录本身**放到该工具的 skills 根目录下即可：

| 工具 | 项目级目录 | 用户级（全局）目录 |
|---|---|---|
| DSH | `.dsh/skills/` | `~/.dsh/skills/` |
| Claude Code | `.claude/skills/` | `~/.claude/skills/` |
| Cursor | `.agents/skills/` | `~/.cursor/skills/` |
| GitHub Copilot | `.agents/skills/` | `~/.copilot/skills/` |
| Cline | `.agents/skills/` | `~/.agents/skills/` |
| Codex | `.agents/skills/` | `~/.codex/skills/` |
| Gemini CLI | `.agents/skills/` | `~/.gemini/skills/` |
| OpenCode | `.agents/skills/` | `~/.config/opencode/skills/` |
| Windsurf | `.windsurf/skills/` | `~/.codeium/windsurf/skills/` |
| Kiro CLI | `.kiro/skills/` | `~/.kiro/skills/` |
| Qwen Code | `.qwen/skills/` | `~/.qwen/skills/` |

可以看到**项目级**目录高度收敛。除 Claude Code、Windsurf、Kiro、Qwen 外，其余工具都读 `.agents/skills/`。
**用户级**目录则各用各的，所以脚本里的 `agents` 目标只对应 Cline 的全局目录，
其它工具请按上表用 `-Dest` 指定，或直接用方式一的 CLI。

> 目录对应关系取自 skills CLI 的[支持清单](https://mintlify.wiki/vercel-labs/skills/guides/supported-agents)（40+ 个工具，本表只列常用项）。
> 各工具可能调整约定，拿不准时以该工具自己的文档为准。

> 注意：**不要**把整个仓库目录直接放到 skills 根目录下，那样会多出一层 `skills/`，技能不会被发现。
> 要么用上面的脚本/CLI，要么手动复制 `skills/obase-odm-config` 这一层。

### 验证

装好后确认目标路径下能读到 `SKILL.md`：

```powershell
Get-ChildItem "$env:USERPROFILE\.dsh\skills\obase-odm-config"
```

然后在 AI 工具里问一句与 Obase 配置相关的问题（例如「用 Obase 配置一下这个领域模型」），
或直接用 `/obase-odm-config`（支持斜杠命令的工具）显式调用。技能命中时，模型会先读 `SKILL.md`，
再按需打开 `references/` 下的文件。

## 更新

- **联接安装**（脚本默认）：`git pull` 即可，所有工具下次读取时就是新内容。
- **`-Copy` 或手动复制**：重新执行一次安装，或 `npx skills update`。
- 技能**目录内文件**的改动会被工具的文件监视自动捕获，无需重启；
  只有**新增/删除技能目录本身**时才需要重启工具。

## 版本与变更记录

- 当前版本号见仓库根目录的 `version.txt`（当前为 `1.0.1`，`101DEV` 开发中，待 Obase 6.6.1 发布后合并 `main` 正式发布）；各版本的变更记录在 `ChangeLogs/<版本>.md`，同时作为对应 GitHub Release 的正文。
- 发布新版本：更新 `version.txt` 并新增/完善 `ChangeLogs/<版本>.md`，推送到 `main`。GitHub Actions（`.github/workflows/release.yml`）会先校验技能结构、版本与变更记录并运行校验样例，通过后自动创建与版本号同名的 Tag 和标题为「正式版+版本号」的 Release（已存在则跳过）。
- 本地可先运行 `python .github/scripts/validate_skill.py` 与 `dotnet run --project examples/validation-sample/validation-sample.csproj` 自查。

## 定制

技能目录下全是纯 Markdown，直接改就行。用**联接安装**（脚本默认）时改完即生效，无需重装；
用 `-Copy` 或手动复制安装的，改完要重新执行一次安装（见「更新」）。常见定制点如下（前两条改动最小，越往后动得越多）：

| 想定制什么 | 看哪一节 |
|---|---|
| 改内容前先明确哪些能改 | 先记住一条边界 |
| 团队自己的表名/主键/命名约定 | 定制团队约定 |
| **哪些外部包类型要配进模型、展开多深** | 定制外部包的导入规则 |
| 交付的代码放哪、报告长什么样 | 定制输出 |
| 技能在什么情况下被触发 | 收窄触发范围 |
| 给不同团队各留一份 | 改成团队专属变体 |
| 补充深度资料、加新技能 | 扩充深度资料 / 新增技能 |

### 先记住一条边界

`SKILL.md` 与 `references/` 里的内容分两类，**只改前一类**：

| 类别 | 例子 | 能不能改 |
|---|---|---|
| **团队约定 / 输出要求** | 表名前缀、主键命名规则、代码放哪个项目、报告要几张表 | **随便改**，这正是定制的地方 |
| **Obase 的客观事实** | 推断规则、建造器签名、完整性检查报错、关联端语义 | 别改。要改说明你比源码更准，那是[维护](MAINTAINING.md)的事，不是定制 |

改第二类会让技能与它自己声称对齐的版本脱节，后面每次升级都难核对。

> 这条边界问的是"**改的是范围，还是机制**"。下一节「定制外部包的导入规则」
> 就是最典型的一例：同一节附则里，"配哪些包"可以改，"关联端必须注册"不能改。

### 定制团队约定（最常见）

推荐在 `references/` 下新建 `team-conventions.md` 放团队约定，并在 [SKILL.md](skills/obase-odm-config/SKILL.md) 的「资源索引与按需加载」表里加一行、注明**每次任务开始前必读且优先于其余内容**；如果只有三五条，也可以直接写在 `SKILL.md` 的「开始前的停走判据」之前（同样标注优先）。`SKILL.md` 已精简为入口，**不要再把几十条约定堆进 `SKILL.md`**。用短句写成硬规则即可：

```markdown
## 本项目约定（优先于本文件其余部分）

- 所有表名统一加前缀 `t_`，即 `ToTable("t_" + nameof(User))`。
- 主键一律命名为 `Id`；已有历史表用 `<类名>Id` 的，保持原样并在配置里显式 `HasMapping`。
- 禁止自增主键，一律 `HasKeyIsSelfIncreased(false)`，主键由业务侧生成。
- 配置类统一放 `<领域项目>.Infrastructure`，文件名固定 `OdmConfiguration.cs`。
```

写法上注意两点：

- **写成可判定的规则**（"表名加 `t_` 前缀"），不要写成偏好（"表名尽量清晰"），模型只能执行前者。
- 与文件其余部分**冲突时要明确说谁优先**，照上面那句「优先于本文件其余部分」。否则模型可能两边各听一半。

改动量大到几十条、或与官方蒸馏内容频繁打架时，只放 `references/team-conventions.md`
（在 `SKILL.md` 的索引表里加一行，说明装了什么、什么时候读，并声明优先级）。
索引不加，这个文件等于不存在。若团队约定改变了包范围等流程，也请同时核对
`domain-analysis.md`「第 1 步附则」中的默认口径是否需要加一句"以 team-conventions.md 为准"。

### 定制外部包的导入规则

技能里管"哪些外部包类型要配进模型"的是 [domain-analysis.md](skills/obase-odm-config/references/domain-analysis.md) 的
**「第 1 步附则：外部包类型默认配到哪一层」**（四条：只配直接引用的包 / 传递展开 / 列出配了什么 /
优先取 XML 注释）。**这几条最常需要按团队情况改写**。尤其"包从哪来"这件事，各家的依赖管理差别很大。

改之前先分清这个附则里**哪部分是你的规则、哪部分是 Obase 的机制**：

| 附则里的内容 | 性质 | 能不能改 |
|---|---|---|
| 配哪些包、展开到几层、范围外怎么办 | **你的规则**（默认口径） | 随便改，前提是写成可判定的 |
| 关联端类型必须已注册、`Ignore<T>()` 会移除已注册类型、`XX未在模型中注册.` 的触发条件 | **Obase 机制** | 不能改。改口径只能改"配不配"，改不掉"配了就得注册全" |

#### 常见改法

**① 用包白名单代替"直接引用"。** 默认口径是"项目直接引用的包内的类型都按同样逻辑处理"。若依赖树里混着
大量与分析无关的包（工具包、日志包、测试辅助包），按"直接引用"放行会连带配进一堆类型，改成白名单更可控：

```markdown
## 本项目约定（外部包部分，优先于本 Skill 其余部分）

- 只有下列包内的类型可以配进模型，其余包内类型一律不配：
  - `Company.Shared.Domain`（领域基类与共享实体）
  - `Company.Shared.Contracts`（枚举与复杂类型）
- 判断依据是**包名**，不是"是否被直接引用"。直接引用但不在此列的包，照样不配。
```

白名单要按**实际会出现的包名**写，定稿前先用下面「先看清依赖范围」里的命令把直接引用与传递依赖都列出来，
免得名单里写的是 `Company.Shared.Domain`、实际包名却是 `Company.Shared.Domain.Abstractions`。

**② 关掉传递展开。** 默认口径是"被引用的外部类型又引用别的包时，逐层展开直到没有新类型"。若你希望
外部包的边界**由人决定而不是由依赖图决定**，就明确关掉它，并把缺的类型报出来让调用方拍板：

```markdown
- **不做传递展开**：外部类型若还引用了第三个包内的类型，**停在那里**，
  把"缺哪个类型、来自哪个包、为什么必须配"列进报告的"未配的外部包类型"一节，
  由调用方决定是否扩大范围。
```

代价要写清楚：不展开就可能在建模型时报 `XX未在模型中注册.`。**这是你选择的边界**，
报告里必须能一眼看出是哪一段范围没覆盖（见本节末尾第 3 条）。

**③ 给类型打标记，而不是按包判。** 依赖包里的类型往往只有一部分该进模型，按包放行会过宽。
若对方包内的类型可控（自家包），改成按标记判最省事：

```markdown
- 外部包类型**只配**标注了 `[OdmEntity]` 的类型，不按包名放行。
- 标注了 `[OdmEntity]` 却没有可用主键的类型，按"未配"处理并在报告中列出。
```

这条的前提是**标记真的存在**且能在源码里查到。包不是自己的、给别人的类型加不了标记，就退回白名单。

**④ 注释来源与"拿不到就停"。** 默认口径是"优先取本地包目录里的 XML 文档文件，取不到就硬判并告知"。
若你们不接受硬判，可以把口径收紧成"取不到注释就停下来问"：

```markdown
- 外部包类型的关键判定（是不是主键、实体型还是关联型）**必须**有注释直接支撑；
  取不到注释时**不硬判**，把待确认清单交给调用方，等确认后再写配置。
```

收紧的代价是交付会卡在等待上；放宽（"允许硬判但必须逐条列出"）是技能默认，也是更常见的取舍。

**⑤ 加一个包名到版本的对照表。** 依赖树里同一个包可能有多个版本并存，只写包名会让人对不上号。
默认报告格式（`post-generation-checklist.md` 的 D2）里，**直接引用的包**那节带版本，**传递展开**那节只写包名。
来源包不止一两个时，建议统一带版本，并要求版本取自**解析后的结果**：

```markdown
- 外部包类型一律按"包名 + 版本"列出；版本取解析后的实际版本，不是 `PackageReference` 里写的范围。
```

#### 先看清依赖范围，再定规则

默认口径里的"**直接引用**的包"是 `PackageReference` / `ProjectReference` 那一层，不是依赖树里的全部包。
定规则前把这三样跑一遍（在**领域类项目**目录下执行），避免把传递依赖当成直接引用、或把包名写错：

```powershell
# 1. 项目直接引用的包——默认口径放行的就是这一层
dotnet list package

# 2. 连传递依赖一起看——"传递展开"实际会走到哪儿、有没有意外的包
dotnet list package --include-transitive

# 3. 最终解析出的依赖项与版本——传递展开的上界，即"实际会被看到的包"
(Get-Content .\obj\project.assets.json -Raw -Encoding UTF8 |
    ConvertFrom-Json).libraries.PSObject.Properties.Name
```

三者的关系：**1 ⊆ 2 ⊆ 3**，范围逐层放大。第 1 条决定默认口径从哪起步。第 3 条是传递展开的天花板。
展开到第 3 条之外不会有新类型（它连项目引用也列出来，看到 `项目名/1.0.0` 这种没有版本范围的项即项目引用）。
需要给报告带版本时用第 3 条的结果，别用 `PackageReference` 里写的版本范围。

#### 改哪儿、改完要守什么

| 改动规模 | 放哪儿 |
|---|---|
| 三五条口径 | `SKILL.md` 顶部的「本项目约定」一节（见上一节、放在停走判据之前）写明"外部包部分"；或统一放 `references/team-conventions.md` 并在索引注明每次必读 |
| 包白名单有几十行、或各家项目各一份 | `references/` 下建 `external-package-rules.md`（或 `team-conventions.md`），**并在 `SKILL.md` 索引表加一行**；同时在 `references/domain-analysis.md` 的「第 1 步附则」第 ① 条加一句"范围以 `references/external-package-rules.md` 为准" |

不管哪种改法，下面三件事**不能一起改掉**，否则"配了哪些外部类型"就没法复核了：

1. **每个关联端类型仍必须注册**（机制，不可绕过）。你的规则只能决定"要不要用它当关联端"，不能决定"当了端却不注册"。
2. **`Ignore<T>()` 仍会移除已注册的同名类型**。把某包改为"不配"时，若它已经是某个关联端，先解决"谁当端"，别指望靠 `Ignore` 收场。
3. **报告仍要说明"配了哪些、没配哪些、依据是什么"**。对应 [delivery-report.md](skills/obase-odm-config/references/delivery-report.md)「交付时要报告什么」的 ④，以及
   [post-generation-checklist.md](skills/obase-odm-config/references/post-generation-checklist.md) 的 A11 / A12 与 D2 报告格式。
   自定义范围时改的是"范围有多大"，不是"要不要交代范围"。另外 [inference-and-validation.md](skills/obase-odm-config/references/inference-and-validation.md) §1.3 也有一句"外部包类型按同一张表处理"。若你改了展开口径，回头核对该处表述是否还成立。

### 定制输出

`references/output-conventions.md`（输出约定）与 `references/delivery-report.md`（交付时要报告什么）定义的是**产物长什么样**，这些最常被改：

| 想改什么 | 改哪儿 | 怎么改 |
|---|---|---|
| 配置代码放在哪个类/项目 | `references/output-conventions.md`「输出约定」的「交付形态」「新建 `.Infrastructure` 项目」 | 直接替换成你项目的既有分层；**保留**「独立静态类 + 静态方法」这个形态，自检校验器要靠它直接调用 |
| 变量命名风格 | `references/output-conventions.md`「其余约定」第一条 | 把 `<类型名>Configuration` 换成你的风格（如 `_userCfg`） |
| 注释语言或格式 | `references/output-conventions.md`「其余约定」末条 | 默认中文；要求英文注释、或要求注释带 Jira 号，都写在这里 |
| 交付报告的字段 | `references/delivery-report.md`「交付时要报告什么」的 ① ② ③ ③-ter ③-quater ④ ⑤ | 报告的两张表（结构化类型 / 关系与关联端映射）是自检的产物，**别删**；可以增列（如"负责人""是否遗留"），也可以把 ④ 外部包类型那节按团队情况收紧或放宽。⑤ 只在目标项目是 B 类（自身没有领域类、只引用领域包）时才要写。③-ter 忽略项清单的列可以按团队审阅习惯增删，但**"对象 / 原因 / 影响"三列和"关系数守恒"那一行别删**——它们是审阅者判断"关系有没有被悄悄丢掉"的唯一依据。③-quater 冗余配置清单同理：**"实际后果"那列和审计输出别删**，它们是审阅者判断"模型和你以为的是不是同一个"的唯一依据。注意 ③-quater 的机械审计依赖 **Obase 6.6.0 起**的配置项快照 API，目标工程是 6.5.x 及更早时按 `references/api-reference.md` §7.5 的代码层做法，报告口径也要跟着改 |
| 表名/字段名的推断兜底 | `references/domain-analysis.md`「第 1 步」列名优先级的第 3 条 | 有固定命名规范时，把兜底规则换成你的规范，能省掉每次"向调用方确认" |

**别动的一条**：交付前必须跑 `OdmValidator` 并贴出真实输出。这是这个技能区别于"直接问模型"的核心，
定制输出格式时很容易顺手砍掉，砍掉就等于放弃了验证。

### 收窄触发范围

`SKILL.md` 顶部的 YAML frontmatter 决定技能什么时候被命中。只有两个字段，改法都是"调措辞"：

| 位置 | 什么时候改 |
|---|---|
| `description` 开头的能力清单 | 你只用到一部分能力（例如只做审阅、不做新写），把用不上的部分删掉，减少无关命中 |
| `description` 末尾的「触发词：」 | 补上团队内部叫法（如"对象映射配置""建模配置"），让口头描述也能命中 |

改完注意：`name` 必须与目录名一致，`description` 必须是**单行**（YAML 里换行会截断，
触发词也写在这一行里），否则工具直接不识别这个技能。改完照「定制后自检」第 1 步看一眼。

### 改成团队专属变体

要给不同团队/不同 Obase 大版本各留一份，别在原目录里加条件分支，复制成新技能目录：

```powershell
Copy-Item -Recurse skills\obase-odm-config skills\obase-odm-config-<你的变体名>
```

然后改新目录里的 frontmatter `name`（必须与新目录名一致）、`description` 与那节「本项目约定」。
`install.ps1` 与 `npx skills` 都会自动发现它，不需要改脚本。

> **代价是失去上游更新。**变体不再随 `git pull` 演进。适合团队约定与官方内容差异极大的情况；
> 差异不大就用前面「定制团队约定」的做法，只加一节，其余照常跟随上游。

### 扩充深度资料

给 `references/` 加内容时：

- **优先加到已有主题的 reference 中**（核心流程：`preconditions.md`/`hard-constraints.md`/`domain-analysis.md`/`configuring.md`/`constructors.md`/`ordering-and-decisions.md`/`review-mode.md`/`output-conventions.md`/`delivery-report.md`；深入资料：原有 6 个文件）；只有全新主题才新建文件，并在 `SKILL.md` 索引表里注册（索引是 references 生效的前提）。
- **不要往 `SKILL.md` 堆长内容**：入口保持精简（约 170 行），只放索引、判据、速览与骨架。
- **不要写本机绝对路径**（`D:\...`），一律用仓库内相对路径、正斜杠。技能会被复制到别的机器。
- **示例要么完整可编译，要么明确标注为片段**。完整示例改完照
  [examples/validation-sample](examples/validation-sample) 的方式跑一遍，别只做肉眼校对。

### 定制后自检

改完跑一遍这几项，确认技能仍然可用：

```powershell
# 1. frontmatter 能被解析（name 与目录名一致、description 是单行）
#    文件是 UTF-8 无 BOM，控制台默认编码可能读出乱码，故显式指定 -Encoding UTF8
Get-Content .\skills\obase-odm-config\SKILL.md -Encoding UTF8 -TotalCount 5

# 2. 索引表没漏（新增的 references 文件都在表里）
Select-String -Path .\skills\obase-odm-config\SKILL.md -Pattern 'references/'

# 3. 内容没跑偏：适用版本声明、B 类项目的确认流程、包版本规则这几处都还在
#    （入口与拆分后的参考文件要一起查）
Select-String -Path .\skills\obase-odm-config\SKILL.md,
                    .\skills\obase-odm-config\references\preconditions.md,
                    .\skills\obase-odm-config\references\output-conventions.md `
    -Pattern '适用于 Obase 6\.5\+|第 0 步附则|引用哪个 Obase 版本'

# 4. 配置示例仍然成立
cd .\examples\validation-sample
dotnet run
```

然后在 AI 工具里问一句与 Obase 配置相关的问题，看它是否按你的新约定输出。

### 新增技能

在 `skills/` 下建一个新目录，放入带 `name` 与 `description` YAML frontmatter 的 `SKILL.md` 即可。
[install.ps1](install.ps1) 与 `npx skills` 会自动发现它。新技能的写法、篇幅取舍与内容纪律见
[MAINTAINING.md](MAINTAINING.md)。

## 与官方文档、源码的关系

本 Skill 的内容取自 Obase 官方资料：[ObaseDoc](https://github.com/lechengruangong/ObaseDoc)（文档）
与 [Obase4DotNet](https://github.com/lechengruangong/Obase4DotNet)（.NET 实现源码）。
用法、API 与推断规则都已自包含进 `references/`，**用技能时不需要联网、也不需要本机有这两个仓库**。
需要核对原文时按下面的方式在线查：

- **文档**：`references/` 各节末尾的「原文（ObaseDoc）：`Obase进阶使用/Obase如何配置XX_dotNet.md`」
  就是仓库内相对路径，拼在 `https://github.com/lechengruangong/ObaseDoc/blob/main/` 之后即可打开
  （中文文件名需 percent 编码，直接从浏览器地址栏复制即可）。
- **源码**：正文里的 `Xxx.cs:12-34` 指该文件在源码仓库中的行号，按标签取版本以免与主分支漂移：
  `https://github.com/lechengruangong/Obase4DotNet/tags`，例如
  `Src/Obase/Obase.Core/Odm/Builder/`。

`references/api-reference.md` 的末尾有一节「与文档的出入」，记录**以下内容文档与源码有些许差别**的
条目：API 与签名细节，以及个别措辞与源码不完全一致之处（含源码文件名与行号）。
**两者冲突时以源码为准。**

## 免责

- 本技能适用于 Obase **6.5 及以上版本**（6.5+）。Obase 的次版本升级可能引入不兼容的配置改动
  （例如 6.4→6.5 的继承配置），从 6.4 及更早版本升级上来时请先查
  [Obase4DotNet 的 ChangeLogs](https://github.com/lechengruangong/Obase4DotNet/tree/main/ChangeLogs)。
  技能内容依据的是 Obase 6.5+ 的源码，版本之间若出现出入以源码为准。
- 技能只负责**生成与审阅配置**。它给出的配置仍需编译并实际建一次模型才能确认无误。
  `references/post-generation-checklist.md` 里的 `OdmValidator` 用法就是为这一步准备的。
- 本 Skill 由 **Obase 官方开源发布**，用于帮助社区更简单地使用 Obase。Obase 本身由
  武汉乐程软工科技有限公司开发并以 LGPL-3.0 发布。

## License

MIT
