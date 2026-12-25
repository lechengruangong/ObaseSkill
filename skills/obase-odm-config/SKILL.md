---
name: obase-odm-config
description: 编写、审阅或修复 Obase（.NET）对象数据模型（ODM）配置时使用。覆盖 ContextConfigProvider.CreateModel 中的实体型/显式关联型/隐式关联型/复杂类型配置、主键与自增、关联端映射、反射建模推断规则、完整性检查报错、继承、序列化、逻辑删除、多租户、并发策略、变更通知、依赖注入、事务、映射器与建模管道扩展。触发词：Obase、ODM、对象数据模型、CreateModel、ModelBuilder、Entity<>、Association、HasKeyAttribute、ToTable、HasMapping、IntegrityCheckFailException。不适用于 Java 版、查询（LINQ/CreateSet）与上下文增删改。
---

# Obase 对象数据模型（ODM）配置

**本 Skill 适用于 Obase 6.5+（.NET）**：6.5 及其之后的版本都按这里的写法配，只写 6.5 的写法。6.4 及更早的差异在 references 里用 `> 6.4 差异：` 标注。

> **6.6.0 起才有的能力单独标注**：交付报告里的 **③-quater 冗余配置清单**、以及 `Ignore` 审计/孤儿关联型检查所依赖的配置项快照 API（`OdmValidator.ValidationResult.Model`/`Configuration`、`ModelBuilder.CreateConfigurationSnapshot()` 等）是 **Obase 6.6.0 新增**的。正文里凡用到它们的地方都标了「6.6.0 起」；**目标工程引用的是 6.6.0 之前的版本时**，按 `references/api-reference.md` **§7.5** 的「代码层核对 → 反射读私有成员 → 自行 Build 遍历模型」三级做法审阅，并在报告里注明「按代码层核对（6.5.x 无快照 API）」。同一版本起 `ValidationResult.ToString()` 还会输出含 `issues` 的 JSON 摘要，交付报告可直接附上（字段见 `references/api-reference.md` §7.4）。

> **6.6.1 的 HasValueGetter 委托重载变化**：6.6.1 起移除了 `IEnumerable<TProperty>` 委托重载，单值与多重性元素统一用 `HasValueGetter<TProperty>(Func<TStructural, TProperty>)`；多重性元素返回集合类型即可，如 `HasValueGetter(p => p.Refs)`。目标工程是 6.5–6.6.0 时没有这一行为，需按 `references/api-reference.md` 的版本差异使用 `IValueGetter`（如 `new DelegateValueGetter<...>(...)`）或反射成员重载。

> **本文件是入口与索引**：完整规则、配方、示例、自检清单和报告模板都放在 `references/` 下，按需读取（不要预读全部）。停走判据、关键硬约束速览与工作流骨架保留在本文件。

## 这个 Skill 解决什么

把 C# 领域模型翻译成 Obase 的对象数据模型配置，或反过来审阅/修复一份已有的配置。产物是一段写在
`protected override void CreateModel(ModelBuilder modelBuilder)` 里的 C# 代码。

**不适用于**：查询（LINQ / `CreateSet`）、上下文的增删改、领域建模本身的设计。那些不在本 Skill 范围内。

## 资源索引与按需加载（先看这里）

**核心流程参考（新拆分自本文件，规则完整保留）**

| 文件 | 装了什么 | 什么时候读 |
|---|---|---|
| `references/preconditions.md` | 第 0 步与第 0 步附则完整版：编译前置条件、A/B 类项目判定、B 类确认提问的全部要求 | 开始任何配置生成/审阅任务前；编译失败、目标项目没有领域类、需要确认给哪个包配时 |
| `references/hard-constraints.md` | 「先记住四条硬约束」完整版：每条源码行为、实测依据、例外与反面清单 | 写配置前；判断某条规则是否属于硬约束时 |
| `references/domain-analysis.md` | 第 1 步完整版：领域类型判定、例外一/二、联合主键实体化的限定条件与代价、第 1 步附则（外部包类型默认配到哪一层、传递展开、源码/XML 注释优先级） | 第 1 步判定类型、主键、关联、复杂类型、改判与外部包范围时 |
| `references/configuring.md` | 第 2 步基础配方、分段配置与验证、关联引用概念、三个必查项（构造器 / 关联端注册 / 自关联） | 写基础配置前；遇到构造器缺失、隐式关联未注册、自关联推断失败时 |
| `references/constructors.md` | 构造器与构造参数：推断规则、从注释与参数名推断该绑谁、`HasConstructor` 三种写法怎么选 | 配构造器或构造参数映射时 |
| `references/ordering-and-decisions.md` | 配置顺序（继承/隐式关联端等两类硬依赖、固定写法）与另外三件写配置前要定的事 | 写配置前；拆分静态类决定调用顺序时 |
| `references/review-mode.md` | 审阅已有配置（review 模式）R1–R6 完整版：代码层审计、异常捕获、6.6.0/6.5.x 对照、审阅报告格式 | 审阅或修复已有配置时（本文件只给入口提示） |
| `references/output-conventions.md` | 输出约定完整版：独立静态类、拆分的两条理由与两种方式、`<领域>.Infrastructure`、校验工程落点、Obase 版本选择、命名/注释/别名约定 | 决定配置放哪、要不要拆、校验工程放哪、引用哪个 Obase 版本时 |
| `references/delivery-report.md` | 交付时要报告什么完整版：① 代码清单与版本、② 映射关系表与模型探针、③ 不一致、③-bis 判定依据、③-ter 忽略项清单、③-quater 冗余配置清单（含 6.6.0 快照脚本）、④ 外部包类型、⑤ B 类来源 | 交付前写报告时；需要 ③-ter/③-quater 的完整格式与检查脚本时 |

**既有深入参考资料**

| 文件 | 装了什么 | 什么时候读 |
|---|---|---|
| `references/inference-and-validation.md` | 领域类型判定、注册推断、主键/表名/关联端推断规则、建模流程 14 步、完整性检查与错误速查 | 第 1 步判定类型时（§1）；推导表名/列名时（§4–§6）；遇到 `IntegrityCheckFailException` 时（§8、§10） |
| `references/post-generation-checklist.md` | 生成后机械自检清单 A/B/C/D、不连数据库的 `OdmValidator` 校验做法、PowerShell 驱动校验的坑、报告格式 D1–D5 | 第 4 步交付前自检时；做 B7.9 Ignore 审计、B7.11 关系数守恒、B7.12 重复/冗余检查时 |
| `references/worked-examples.md` | 13 个完整推演范例 + 推演检查表（含“配继承前后”的实测对照，见范例十二） | 遇到多难点叠加、构造器整批缺失、自关联、多包同名、继承链时 |
| `references/advanced-configs-modeling.md` | 继承、多隐式关系、自关联、隐式关联显式化、属性序列化 | 第 3 步命中场景表时 |
| `references/advanced-configs-runtime.md` | 逻辑删除、多租户、并发、依赖注入、事务、映射模块、查看模型映射 | 第 3 步命中场景表时 |
| `references/api-reference.md` | 建造器方法签名速查、易错清单、与官方文档的出入；§7.4（6.6.0 配置快照）/ §7.5（6.5.x 反射审阅） | 某个方法名/参数/默认值拿不准时；6.6.0 或 6.5.x 审阅时 |

**按场景细查（命中才读，不要预读）**

| 场景 | 去哪查 |
|---|---|
| 有基类/子类，或要把子类混合查出（**先判断能不能配**） | `references/advanced-configs-modeling.md` §1、§1.1 继承关系 |
| 两个类之间有多个引用属性（多条隐式关系） | `references/advanced-configs-modeling.md` §2 |
| 类引用自身（树形/层级结构） | `references/advanced-configs-modeling.md` §3 |
| 要配的包不止一个、几个包里有同名类型（`Attribute`/`Sku`/`OrderItem`…） | `references/output-conventions.md`「拆分方式一（多包）」+ `references/worked-examples.md` 范例十 |
| 只有一份领域模型，但类型多到单个 `Configure` 写不下（>120 行 / >10 个类型） | `references/output-conventions.md`「拆分方式二（按主题）」 |
| 用命令行（PowerShell）跑构建/校验，怀疑"到底通过没有" | `references/post-generation-checklist.md` C2.1、C2.2 |
| 关系上要挂属性、要按关系属性筛选 | `references/advanced-configs-modeling.md` §4 隐式关联的显式化 |
| 某属性要以 JSON 等格式整段存一个字段（**含 `string[]`/`List<string>` 集合属性**） | `references/advanced-configs-modeling.md` §5、§6 序列化 |
| 逻辑删除 / 多租户 / 并发策略 / 变更通知 | `references/advanced-configs-runtime.md` §1–§4 |
| 依赖注入、结构映射、连接池、事务、预热器 | `references/advanced-configs-runtime.md` §5–§9 |
| 要扩展 Obase（映射模块、建模管道、兼容 Sql 数据源） | `references/advanced-configs-runtime.md` §10–§12 |
| 要打印/查看当前模型的实际映射关系 | `references/advanced-configs-runtime.md` §13 |
| 某个方法名/参数/默认值拿不准 | `references/api-reference.md` |
| 报 `IntegrityCheckFailException` | `references/inference-and-validation.md` §8、§10 |

## 开始前的停走判据（任一不通过就不进入工作流）

**第 0 步：领域模型必须能编译。** 动手之前先确认目标项目的领域模型可编译——编译不过就没有"之后的步骤"，不要开始判定类型、不要写配置、不要用推断规则去猜编不过的类型。包引用、依赖类型缺失、源码/TFM/using/可见性等问题由模型提供者解决，本 Skill 不代为修复、不绕过（不要写本地桩类型、改 TFM、注释成员）。发现编译不过时，把 `dotnet build` 的具体错误（错误码 + 文件:行号 + 原文）报告给提供者并要求解决，然后停下等；**唯一通过标准是目标项目 `dotnet build` 成功**。完整版见 `references/preconditions.md`。

**第 0 步附则：目标项目里没有领域类时，先问清"给哪个包配"。**
- **A 类**（项目自身源码里有领域类）：按工作流正常执行。
- **B 类**（项目自身只有配置类/空壳，待配置类型全部来自它引用的领域 NuGet 包；命名常为 `<领域>.Infrastructure`，或引用了多个领域包却没有自己的领域类型）：**停在这里，先向调用方确认给哪个包配，等回答后再进入工作流**。
- 判据只有"项目自身源码里有没有具备领域意义的类型"（按 `references/inference-and-validation.md` §1）；有 `ContextConfigProvider` 子类不代表是 B 类。用 `dotnet list package`（含传递依赖）查全部候选包与版本，提问时列出候选包+版本+大致领域类型、是否多个包都配、配置落在哪个项目；已有 `<领域>.Infrastructure` 目录时把它作为默认答案。**不要自行挑一个包先配**；确认之后把它当作"直接引用的包"处理（完整规则和提问模板见 `references/preconditions.md`，模板也在 `references/post-generation-checklist.md` D3）。

## 关键硬约束速览（完整规则与源码依据见 `references/hard-constraints.md`）

违反这些规则会导致建模失败或行为错误；写配置前按需读完整版：

1. **`modelBuilder.Association()` 每次调用返回一个全新建造器**（`Entity<T>()`/`Association<T>()`/`Complex<T>()` 则反复返回同一个对象）；`AssociationEnd<T>()` 每调一次就新增一个关联端——同一个端要复配必须先存变量，不要把多条隐式关联配到同一变量上。
2. **隐式关联至少两个关联端**才能建成。
3. **`HasKeyIsSelfIncreased(true)` 只对单一主键且类型为 `short`/`int`/`long`/`ushort`/`uint`/`ulong` 有效**；联合主键/`string` 不能自增；单个 `int`/`long` 主键未显式设置时会被推断为自增，业务上不自增必须显式写 `false`。
4. **推断只在没有显式配置时生效**，显式配置永远优先——配置目标是只写推断不出来的部分。
5. **继承是显式开关**：只有调用 `DeriveFrom<TBase>()` 才是继承；能逐位对齐构造参数或各有一个参数兼容的构造器时优先配继承，否则各具体类一张表（详见完整版与 `advanced-configs-modeling.md` §1.1）。
6. **基元类型的集合属性**（`string[]`/`List<string>`/`float[]`）默认不进模型、被静默丢弃；要持久化必须显式 `Attribute(...).UseSerializer(...)`。元素是实体型的集合不受影响。
7. **纯 `protected` 无参构造**：推断实测可能选中它，但显式 `HasConstructor(Ctors.Get<T>()).End()` 更稳，首选这种钉住方式。
8. **显式配置构造器一律优先 `HasConstructor(ConstructorInfo)`**（`Ctors.Get<T>(...)`）；不要用委托重载 `HasConstructor(Func<T>)`/`IInstanceConstructor` 等——它们绕过构造参数管道，配错不报错。
9. **类型多/包多时分段配置与验证**（按依赖拓扑逐层放开）；交付前必须在全部放开状态再跑完整验证；分段只调调用顺序，不能借机删配置或 `Ignore` 类型；整批性系统错误（如构造器整批缺失）要一次列全。
10. **显式关联型默认保持显式关联型**，只有两条例外允许改判联合主键实体型：① 除两端外还引用第三个实体型/关联型；② 被非端的第三方属性当引用类型引用。构造器难配、属性只读、多端关联、被自己的端导航、`List<关联型>` 等都不是理由；`Ignore` 不能用来规避例外。
11. **注册顺序两条硬依赖**：隐式关联的端类型必须先 `Entity<T>()` 注册（`AssociationEnd<T>()` 当场校验并抛 `XXX类型还未注册,不能参与构建隐式关联.`）；继承父类必须先配（6.5.5 起顺序反了抛可读 `ArgumentException`）。固定写法：被引用实体型 → 继承链父先子后 → 复杂类型 → 显式关联型 → 隐式关联。
12. **`object` 类型的属性会被静默丢弃，`object` 主键直接报错**：判定类型时必须显式扫一遍 `object` 属性；能用具体类型替代就替代，不能则在报告里说明无法建模。

## 工作流（按顺序执行，不跳步）

**references 已按主题拆分**：每个步骤只在需要时读对应文件（见上面两张索引表）；`hard-constraints.md` 与 `preconditions.md` 是写配置前的必读背景，其余按场景加载。

### 第 0 步：前置条件
先过「开始前的停走判据」；任何一项不通过就停下，不进入后续步骤。

### 第 1 步：读领域模型，不要先写配置
读出所有领域类型并逐个判定（实体型 / 显式关联型（存在两条例外）/ 复杂类型 / 不参与建模），确认每个实体型的主键、自增、表名、每条关系落表与关联端字段映射；领域类在外部包时读已确认的包。**判定规则、联合主键实体化的限定条件、外部包类型的配置层次与传递展开完整版见 `references/domain-analysis.md`**；类型判定的完整规则表见 `references/inference-and-validation.md` §1；外键列名取值优先级与默认推断见 `domain-analysis.md` / `worked-examples.md` 规则一、规则二。遇到拿不准的领域语义先问，不要硬判。

### 第 2 步：只配需要配的
对每个类型自上而下检查：符合推断就不写，不符合才写。三类基础配方（实体型必备：注册/主键/自增/表名；显式关联型必备：注册/每个关联端及主键映射/表名；隐式关联必备：新建建造器/两个关联端及主键映射/表名）与全部细节见 `references/configuring.md`；构造器见 `references/constructors.md`；配置顺序与写前决策见 `references/ordering-and-decisions.md`。

```csharp
// 实体型：注册、主键、自增、映射表
var userEntityConfiguration = modelBuilder.Entity<User>();
userEntityConfiguration.HasKeyAttribute(p => p.Id).HasKeyIsSelfIncreased(true);
userEntityConfiguration.ToTable("User");

// 显式关联型：注册、每个关联端的主键映射、映射表
var userRoleConfiguration = modelBuilder.Association<UserRole>();
var roleEnd = userRoleConfiguration.AssociationEnd(p => p.Role); // 端要复配先存变量
roleEnd.HasMapping("Code", "RoleCode");
roleEnd.AssociationReference(r => r.Users);                      // HasMapping 返回值是基类，不能链式接
userRoleConfiguration.AssociationEnd(p => p.User).HasMapping("Id", "UserId");
userRoleConfiguration.ToTable("UserRole");

// 隐式关联：新建建造器、两个关联端及其主键映射、映射表
var userRoleAssociation = modelBuilder.Association();
userRoleAssociation.AssociationEnd<User>().HasMapping("Id", "UserId");
userRoleAssociation.AssociationEnd<Role>().HasMapping("Code", "RoleCode");
userRoleAssociation.ToTable("UserRole");
```

- 写配置前先定**顺序**与**分段**：顺序见 `references/ordering-and-decisions.md`；类型多/包多时按依赖分层逐层验证，交付前再全量验证。
- 三个必查项（构造器可构造、隐式关联的端已注册、自关联按规范手写）、关联引用只能从关联端发起、`HasConstructor(ConstructorInfo)` 优先等规则在 `references/configuring.md` / `constructors.md` / `hard-constraints.md` 中逐条说明。

### 第 3 步：按需加载进阶能力
仅当领域模型或需求命中上面「按场景细查」中的场景时，才读对应的 `references/advanced-configs-modeling.md` / `advanced-configs-runtime.md` 小节——不要预读。

### 第 4 步：交付前必做自检（完整清单见 references/post-generation-checklist.md）

**不要跳过。** 逐项执行 `references/post-generation-checklist.md`：它包含一份从推断规则和完整性检查反推出来的机械检查清单，以及不连数据库就能校验配置是否成立的做法（`OdmValidator`）。任何一项不通过就改到通过，或明确说明为什么可以例外。

> **若用了分段验证**：这一遍必须是**全部放开**（入口 `Configure` 里所有静态类都调上）之后跑的。**分段时每层都通过，不等于全量通过**——层与层之间的引用、跨层的关联端、整批性的构造器问题，都只在全量时才暴露。把"已在全量放开状态下验证通过"写进交付报告。

> 自检时额外执行 `post-generation-checklist.md` 的「导航 `Ignore` 审计」与「关系数守恒」两项——**`IsValid = True` 不代表关系没丢**。这两项的结论不是自查完就丢，而是交付报告「忽略项清单」（③-ter）的正文。

> 还要再执行一项**重复/冗余配置自检**（`post-generation-checklist.md` B7.12）：同一个类型配了两遍、`modelBuilder.Association()` 块写重了、`Ignore<T>()` 之后又配了同一个类型——**这三类都不会报错**，结果要么是"后写覆盖先写"，要么是"多出一条没人用的隐式关联型"。检查脚本与报告格式见下面的 ③-quater。

自检的校验器**直接调用交付的那个静态方法**（`OdmConfiguration.Configure(modelBuilder)`），不要在校验工程里重抄配置——详见「输出约定」。通过后按「交付时要报告什么」组织交付内容。

### 审阅已有配置（review 模式）
当任务是**审阅或修复已有配置**（不是从领域类生成配置）时，按 `references/review-mode.md` 的 R1–R6 执行（同样从第 0 步编译检查开始）：先做跨文件、去注释、按完全限定名的代码层审计；再在方案外建临时校验工程实际 `Validate()` 并捕获 `CreateModel` 抛出的异常（无 `ValidationResult` 时按 P0 阻塞处理）；6.6.0 用 `ToString().issues` 当线索、快照与模型当证据，6.5.x 按 `api-reference.md` §7.5 反射审阅；最后按 R6 格式输出审阅报告。审阅不得把静态阅读写成"验证通过"。

## 输出与交付要点（完整版见 `references/output-conventions.md`、`references/delivery-report.md`）

- **交付形态**：配置写在一个独立静态类的 `public static void Configure(ModelBuilder modelBuilder)` 中，调用方 `CreateModel` 只留一行 `OdmConfiguration.Configure(modelBuilder);`，不要直接写进上下文类；校验器直接调用同一静态方法，不重抄配置。
- **拆分判据**：`Configure` 超过约 120 行、或类型超过约 10 个、或要配多个包、或已用分隔注释分段——任意成立就拆成 `OdmConfigurations/` 下的静态类（多包：一个包一个文件，按包引用链从上到下调用；单包：按业务主题拆）。拆分同时是分段验证的前提。完整模板见 `references/output-conventions.md`。
- **项目与校验落点**：没有上下文配置类时新建 `<领域项目>.Infrastructure`（该项目引用 Obase、引用领域类项目）；方案已有 `.Infrastructure` 则复用。校验工程优先放已有测试工程或可 `dotnet run` 的入口工程；都没有时在交付目录外建临时控制台工程（如 `<方案根>/.odmvalidation/xxx.Validation`）并说明它未纳入解决方案。命令行判定以落盘的 `IsValid = True` 与 Message 为准，不以命令退出码 0 为准。
- **Obase 包版本**：所有 Obase 包同一版本；目标工程已有 Obase 就沿用其实际解析版本（同一解决方案一致）；没有则查官方 NuGet 最新正式版（无 `-` 后缀）；查不到/离线就停下来问调用方，不写占位符。本 Skill 适用于 **6.5+**；6.6.0 起才有快照/`ToString().issues` 等能力，6.5.x 按 `api-reference.md` §7.5 反射审阅。完整说明见 `references/output-conventions.md`。
- **命名/注释/映射约定**：变量沿用既有风格（默认 `<类型>Configuration`）；每段配置前写中文注释说明类型/关系；`ToTable` 写业务表名（可以是 SQL 保留字，不要因保留字改名，不要把 `using` 别名写进表名）；同名类型优先按包物理拆文件，其次 `using` 别名；只改涉及配置，不顺手重排/重写其他配置。详见 `references/output-conventions.md`。
- **交付报告必含**：① 交付文件清单、项目/Obase 版本及版本依据；② 映射关系表（实体/关联型表；映射视图可能漏掉未被导航的关联型，用模型探针补齐或说明）；③ 与预期不一致（改判、联合主键、显式映射、`Ignore`、JSON 序列化列、自关联、继承处置、无法建模类型、重名风险等）；③-bis 改判依据；③-ter 忽略项清单（含原因类别、影响、审计输出、关系数守恒）；③-quater 冗余配置清单（重复登记/入口混用/Ignore 并存/重复块，必须给出判定依据）；④ 外部包类型配置情况与依据可靠性；⑤ B 类项目的配置对象来源。完整格式、模板和脚本见 `references/delivery-report.md`；审阅报告用 `references/review-mode.md` R6。


## 溯源

本 Skill 内容蒸馏自 Obase 官方文档仓库与源码，并已把所需内容自包含进 `references/`。**不需要联网、也不需要本机有官方仓库，本 Skill 即可完整使用**——下面的地址只用于人工溯源核对：

- [ObaseDoc](https://github.com/lechengruangong/ObaseDoc) — 官方文档。文档以**中文文件名**组织，例如 `Obase进阶使用/Obase如何配置继承关系_dotNet.md`，URL 需对文件名做 percent 编码
- [Obase4DotNet](https://github.com/lechengruangong/Obase4DotNet) — .NET 实现源码，如 `Src/Obase/Obase.Core/Odm/Builder/` 是配置建造器，`Src/Obase/Obase.Core/Odm/` 是模型与完整性检查

本 Skill 的每个小节末尾都标注了对应文档的**仓库内相对路径**（形如 `Obase进阶使用/Obase如何配置XX_dotNet.md`），以上面的仓库为根拼接即可打开原文。

> **核对源码时按标签取版本**，不要用主分支——正文里的行号是对着**某个发布标签**读出来的，
> 主分支会漂移。取法：`https://github.com/lechengruangong/Obase4DotNet/tags`；
> 换版本核对时按 `MAINTAINING.md`（本技能仓库根目录）的更新流程走，并同步核对正文里的行号。

文档与源码冲突时以源码为准。以下内容文档与源码有些许差别，逐条记录在 `references/api-reference.md` 的「与文档的出入」小节（含源码文件名与行号）。
