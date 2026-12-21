# 交付时要报告什么（完整版）

> 本文件是 `SKILL.md`「输出与交付要点」对应的交付报告完整版（原「交付时要报告什么」），包含：① 交付文件清单与 Obase 版本；② 映射关系表（含映射视图限制与模型探针）；③ 与预期不一致的地方；③-bis 判定依据；③-ter 忽略项清单；③-quater 冗余配置清单（含 6.6.0 快照脚本）；④ 外部包类型；⑤ B 类项目的配置对象来源。审阅任务的报告格式见 `review-mode.md` R6。

## 交付时要报告什么

验证通过（`OdmValidator.Validate()` 返回 `IsValid == true`）之后，交付内容**必须**包含下面几样：

**① 交付的代码在哪儿**——逐项给出**路径**与**每个文件的作用**，至少覆盖：

| 内容 | 说明 |
|---|---|
| 静态类文件 | 如 `<领域项目>.Infrastructure/OdmConfiguration.cs`；多包时为 `OdmConfigurations/` 下每个包一个文件 + 一个入口 |
| 项目文件 | 新建/复用的 `.Infrastructure` 项目，及它引用的 Obase 包与领域类项目引用 |
| 校验工程 | 放 `OdmValidator` 子类的那个工程（可运行、可复跑） |
| Obase 包与版本 | 每个 Obase 包的名称 + 版本号，以及该版本是怎么定的（沿用项目现有版本 / 取官方 NuGet 最新正式版）。版本必须是**校验工程实际还原成功**的那一个，不要凭印象写 |

**上下文配置类不产出、也不新建**——`ContextConfigProvider` 子类由调用方自己建立。报告中给出接法说明即可：

```csharp
protected override void CreateModel(ModelBuilder modelBuilder)
{
    OdmConfiguration.Configure(modelBuilder);
}
```

**② 映射关系表**——把校验输出（`ValidationResult.Message` 的映射视图）**整理成表格**，不要原样贴大段文本。

> **⚠ 映射视图对关联型只打印"被导航到的那些"（6.5.5 起已输出其属性，但前提是先被遍历到）。** `ValidationResult.Message` 对实体型会列出"简单属性 + 映射字段"；对关联型，**6.5.5 之前只列关联端、6.5.5 起会补上该关联型自己的简单属性**（官方《Obase如何验证对象数据模型》已写明，6.5.5 实测确认）。**但有个前提：视图是顺着"实体的关联引用"遍历的，没有被任何实体导航到的关联型根本不会出现在视图里。** 实测两版对比：
>
> - 实体上有 `List<Teaching>` 导航到显式关联型 `Teaching` → 6.5.5 输出 `关联型X共有4个属性.` 并逐条列出（含自动生成的 `obase_gen_fk_1`/`obase_gen_fk_2`）；
> - 关联型**没被任何实体导航** → 两版都不出现，视图里完全看不到它。
>
> 所以：**做表时不能只照 Message 抄**。关联型那张表要么用下面的模型探针取准确清单，要么明确说明"该关联型未被导航、映射视图中不出现"；否则调用方会以为这些列丢了（或反过来以为没丢）。
>
> **模型探针（看"真实模型"的唯一手段）**：`ModelBuilder` 的构造器只有一个 `ModelBuilder(ObjectContext)`（没有无参构造），把 `null` 传进去可用：
>
> ```csharp
> //需要 using System.Linq; using System.Reflection; using Obase.Core.Odm; using Obase.Core.Odm.Builder;
> var builder = (ModelBuilder)typeof(ModelBuilder)
>     .GetConstructors(BindingFlags.Instance | BindingFlags.Public | BindingFlags.NonPublic).First()
>     .Invoke(new object[] { null });
> OdmConfiguration.Configure(builder);
> var model = builder.Build(null);                       // ObjectDataModel
> foreach (var t in model.Types)
> {
>     Console.WriteLine(t.ClrType.Name
>         + " attrs: " + string.Join(", ", t.Attributes.Select(a => a.Name + "->" + a.TargetField))
>         + " elems: " + string.Join(", ", t.Elements.Select(e => e.Name)));
> }
> ```
>
> 它能给出映射视图看不到的三样东西：**关联型的属性清单**、**`obase_gen_fk_N` 之类的自动生成列**、**`Elements` 里哪些关系没进 Attributes**。属于"以事实为准"的核对手段，交付前建议跑一次。

*表一：结构化类型*

| 类型 | 判出的类别 | 映射表 | 主键 | 自增 |
|---|---|---|---|---|

*表二：关系与关联端映射*

| 关系 | 关联型名 | 落表 | 关联端 | 端主键 → 字段 |
|---|---|---|---|---|

**③ 与预期不一致的地方**——逐条说明：是推断/判定得出的还是人工指定的、依据是什么。没有则明确写"无"。至少覆盖这几类：

- 判成"关联型转实体型"、联合主键、自增关掉等**与机械判据不同**的结论；**每一个联合主键实体化的类型都必须单列一条，写明它命中的是哪一条正当理由**——① "还引用了第三个类型"，或 ② "被第三方引用且引用方不是它的端"，并给出具体证据（哪个属性引用了谁）。**没有依据的一律不要改判**（见 `domain-analysis.md`「第 1 步 · 联合主键实体化的限定条件」）；
- **本该是显式关联型、也确实是按显式关联型配的**（没改判）值得顺带说明一句，尤其是它们中**只有带参构造 / 只读属性**的那些——用来说明"这些难点已通过 `HasConstructor(ConstructorInfo).Map(...)` 解决，**没有**靠实体化绕过"；
- 外键列名不符合 Obase 的 `<端类型名><Code|Id>` 规则而**显式 `HasMapping`** 的地方（写明否则会多出一列）；
- 因只读/计算属性、或属性指向接口/结构体而 `Ignore` 的属性（逐条列进 ③-ter 的清单），以及**以 JSON 序列化整段存一列**的集合属性；
- **每个自关联是怎么配的**（哪个静态类、两个端各绑哪条引用、映射的列名）——这类最容易配错，必须能让调用方对照核对；**单向自引用**也要单独写一条（第二个端为什么没绑 `AssociationReference`）；
- **每条继承链的处置**：配了的，列出"哪些类型合成一张表、判别字段名与各判别值、哪些列因此变成可空、哪些子类当关联端要显式 `HasMapping`"；没配的，逐级列出"父 N 参 / 子 M 参"说明为什么**两条通道都对不齐**（否则调用方会以为你漏配了，见 `advanced-configs-modeling.md` §1.1），并说明**由此复制出来的关联**（哪个基类的哪条导航被多少个子类各复制了一次、落在哪张表、多了哪些外键列）；
- **判不了/没配的类型，逐个点名**：包内哪些类型**没有可用主键**（`RealNameCheckApply` 全是只读属性、`OrderProductionSide` 只有接口引用）、哪些**主键是 `object`**（`ShoppingCart.BuyerId`，报 `主键BuyerId没有对应属性`）、哪些是瞬态/服务/事件类（`CheckCode` / `Token` / `PackageReceivedEventArgs` / 各种 `*Factory`）。这些不是"漏配"，是**在当前模型里建不出来**，必须让调用方知道；
- **联合主键与关联端映射列重名的风险**：关联类改按实体型配（`CategoryOfContent`/`CategoryAttribute`/`SelectableValue` 这类）时，"联合主键列"和"关联端映射列"往往是**同一列的两个声明**，映射视图里会连续出现两次同名列。`OdmValidator` **不报错**（未实测建表结果），交付时要提示调用方在目标库上核对建表 DDL，不要把绿色校验当成 DDL 正确。

**③-bis 判定依据（必填）**——对每一个**改判**（关联型↔实体型互换，或联合主键实体化）的类型，必须给出：

| 字段 | 内容 |
|---|---|
| 类型 | 被改判的那个类型 |
| 原判 → 现判 | 显式关联型 → 实体型 |
| 依据 | 例外一 / 例外二，并写明**具体的引用方属性**（哪个类型的哪个属性引用了它） |
| 连带改判 | 谁随之改判（与它角色互换的那个类型） |
| 代价 | 联合主键列与关联端列是否重名、是否需要调用方在真实库上核对 DDL |

并且：**任何 `Ignore` 都要在交付报告里逐条列出**，格式与纪律见下面的 ③-ter。

**③-ter 忽略项清单（必填）**——配置里只要出现过 `Ignore`，报告就必须有这一节；一次都没用过也要明确写"无"。

要覆盖的不只是显式调用，一共三类：

| 忽略方式 | 典型调用 | 说明 |
|---|---|---|
| 属性级 | `entity.Ignore(p => p.X)` / `Ignore<TResult>(expr)` | 单个属性不进模型 |
| 类型级 | `modelBuilder.Ignore<T>()` | 整个类型不进模型，**并把已注册的同名类型一并移除** |
| 连带丢弃 | 没有显式调用 | 被 `Ignore` 的类型若仍被某个已配置类型的属性引用，**那条属性会静默消失**（不报错、不建列），必须一并列出 |

表格一行一个被忽略的成员，**不许合并、不许写成"忽略了一些属性"**：

| 列 | 内容 |
|---|---|
| 对象 | `类型.成员`；类型级忽略写类型名 |
| 忽略方式 | 属性级 / 类型级 / 连带丢弃 |
| 原因类别 | ① 只读或计算属性（无 setter 且不在构造器参数里）／② 无端可绑的非持久化成员（指向接口、结构体、`object`）／③ 调用方已接受的结构性例外 |
| 具体理由 | 为什么落到这一类：该成员的声明形态、指向的类型、触发它的报错原文。**不能只写"无法建模"** |
| 影响 | 是否丢掉一条领域关系、对象导航还能不能用、该信息是否改由别处承载（JSON 整段存一列 / 另一个属性 / 干脆不持久化） |

四条纪律：

- **原因类别只能是上面三种。** 写不进任何一类的（"导航接不上""字段已经冗余了""联合主键不好配"都属此类），按**判定错误**处理：回到 `domain-analysis.md` 第 1 步与 `inference-and-validation.md` §1.2 重新判定，不要靠 `Ignore` 收场；
- **导航属性的 `Ignore` 要分清"丢了"还是"与显式绑定并存"**——先查模型 `Elements` 中是否有同名 `AssociationReference`：**没有** → "影响"列写 `⚠ 丢关系`，回答"这条关系为什么无法表达"（答不上来就是判错了）；**有**（显式 `AssociationReference(...)` 绑定绕过了属性级忽略）→ 关系实际仍在模型里，标 `Ignore 与显式绑定并存（需确认）`：Ignore 抑制了该属性的默认推断，可能是为了避免推断出错误的目标/多余的关联型，**不要直接判丢关系，也不要未经复验就删 Ignore**（实测删除后可能多出推断生成的孤儿关联型）；先核对显式绑定目标是否符合领域语义，再决定是否保留 Ignore；
- **附审计输出**：把 `post-generation-checklist.md` B7.9 的 `IgnoreList` 审计结果贴进报告（没有命中就写"审计输出为空"），让调用方能自己核对清单有没有漏项；
- **计数守恒**：给出"领域里应有的关系数 → 模型里实际的关联引用数"，差值必须能被清单逐条解释。**`IsValid = true` 不是关系没丢的证据**（实测判反的配置照样通过，关联引用从 59 条掉到 55 条）。

> **"字段冗余"不能作为 `Ignore` 关系的理由**——冗余的是**值**，丢的是**关系**。某个类型即使已经把参与关系的各外键与时间戳都冗余落列，那条**关系**仍然必须建。

**③-quater 冗余配置清单（必填）**——配置里只要出现过下面任意一种形态，报告就必须有这一节；一次都没有也要明确写"无"。

> **先确认版本，再选做法。** 本节的两段检查脚本依赖 **Obase 6.6.0 起**才有的公开访问器（`ValidationResult.Model` / `ValidationResult.Configuration`、`ModelBuilder.CreateConfigurationSnapshot()` 及其四个只读属性）。版本从目标工程的 `.csproj` 读（`<PackageReference Include="Obase.Core" Version="6.5.6" />`），或跑 `dotnet list package | Select-String Obase.Core`：
>
> - **6.6.0 及以上**：直接用下面的脚本做机械审计。
> - **6.6.0 之前（6.5.x 及更早）**：这些成员不存在，改为「代码层核对 + 反射读私有成员」，具体步骤见 `references/api-reference.md` **§7.5**；报告里要写明「按代码层核对（6.5.x 无快照 API）」，并给每条命中附依据（哪个文件、第几次调用）。

> **6.6.0 起先看摘要**：`result.ToString()` 的 `issues` 已按「完整性检查未通过 → 重复登记 → 入口混用 → 隐式关联重复 → 配置被忽略覆盖 → 孤儿关联型」排好序，先扫它，再用下面的脚本定位到具体类型/端标签；报告里附这段 JSON 摘要。**但 `issues` 只是线索，不是裁决**：
> - 「隐式关联重复」只看 EndsTag（端类型名组合），两个类之间**多条不同的隐式关系**本来就要写多个 `Association()` 块（见 `advanced-configs-modeling.md` §2），可能全部合法——要看每个块生成的 `ImplicitAssociation_*` 是否各自被导航引用、是否描述同一关系的两个方向；
> - 「孤儿关联型」的检查遍历所有 `AssociationType`，**未被任何实体导航引用的显式关联型也会被列出**；显式关联不一定要被实体导航，需结合业务确认，不能一律当重复配置删掉；
> - `ToString()`/`Validate()` 只在 `CreateModel` 正常返回时可用；若 `CreateModel` 直接抛异常（如 `AssociationEnd<T>` 的类型未注册），没有任何结果可读，按「审阅已有配置（review 模式）」R3 先处理阻塞异常。

重复配置**不会触发完整性检查**（`IsValid` 照样是 `True`），但它会悄悄改变模型。五种形态与后果：

| 形态 | 框架实际行为 | 后果 |
|---|---|---|
| 同一入口重复调（`Entity<T>()` 两次、`Complex<T>()` 两次、`Association<T>()` 两次） | 返回**同一个配置实例**（实测 `ReferenceEquals` 为 `True`） | 后写覆盖先写：`ToTable("a")` 后又 `ToTable("b")`，最终表是 `b`，中间没有任何提示 |
| 同一类型**跨入口**混用（`Entity<X>()` 之后又 `Association<X>()`，或反过来） | 键已存在但配置泛型不同 → 新建一个并**覆盖**字典项 | 先写的整个配置项被丢弃（实测最终只剩后写入口的类别） |
| 同一条元素配置链写两遍（`Attribute(p => p.X).ToField("a")` 后又 `.ToField("b")`、`HasKeyAttribute` 两次） | 改的是同一个元素配置对象 | 同上，后写覆盖先写 |
| 同一关系的 `modelBuilder.Association()` 块写重了（同端类型、同两侧导航各写两块） | 每次 `Association()` 都**新建**一个建造器（方法注释就写着"每次调用此方法都会返回一个新的建造器"），`Build()` 对每个建造器都会建出一条关联型，**没有"跳过重复"的分支** | **模型里多出孤儿隐式关联型**。实测重复块同端标签：先写的 `ImplicitAssociation_A_B<>1` 被实体导航引用 **0 次**（孤儿），后写的 `<>2` 被引用 2 次。**注意**：两个类之间多个不同引用属性（如"工作的房间/管理的房间"）必须写多个块，全部被各自导航引用时是合法多条关系，不是重复 |
| `Ignore<T>()` 之后又配同一个类型 | `Ignore` 会移除已注册的配置，`Build()` 开头再按忽略名单移除一次 | 后面那份配置**等于白写**：`FindConfiguration` 还查得到，模型里却没有这个类型，且不报错 |

**配置项快照能查出什么、查不出什么**（`ModelBuilder.CreateConfigurationSnapshot()` 与 `OdmValidator.ValidationResult.Configuration` 提供的都是它）：

| 想查的 | 从哪里看 | 说明 |
|---|---|---|
| 同一类型被重复配置 | `Configuration.Registrations` | 同一个 `ClrType` 出现多条即重复；`Entry` 能区分是反复调同一入口，还是跨入口混用（`Entity`/`Complex`/`Association`） |
| 被覆盖掉的配置 | `Configuration.Registrations` | 快照的 `TypeConfigurations` 只剩一个配置项，被覆盖的那份已经丢弃，只能靠登记记录看出来 |
| 重复的 `Association()` 块 | `Configuration.ImplicitAssociationConfigurators` | 按 `EndsTag` 分组，同一标签出现多条只是**提示**；再查模型：每个块生成的 `ImplicitAssociation_*` 是否被导航引用、是否同一关系的两个方向。全部被引用=可能合法多条关系；有 0 引用=孤儿/冗余 |
| 孤儿隐式关联型 | `Model`（`Build()` 之后） | 遍历模型里的**隐式**关联型（`ClrType.Name` 以 `ImplicitAssociation_` 开头），看有没有被任何实体型的关联引用指向；不要混入显式关联型（后者未被导航可能是业务设计） |
| `Ignore` 与配置并存 | `Configuration.IgnoredTypes` 与 `Configuration.TypeConfigurations` 的交集 | 交集非空即"配了也白配"，模型里不会出现该类型 |

> 这些访问器是 **Obase 6.6.0 新增**的。目标项目用 6.5.x 及更早版本时，`ValidationResult` 上只有 `IsValid`/`Message`，`ModelBuilder` 也没有这四个只读访问器——改按 `references/api-reference.md` **§7.5** 的三级做法（① 代码层数调用次数 → ② 反射读私有 `_typeConfigs`/`_associationConfiguratorBuilders`/`_ignoredTypes` → ③ 必要时自行 `Build()` 后遍历模型），并在报告里写明「按代码层核对（6.5.x 无快照 API）」，每条命中都附上依据。

全部是**公开 API，不需要反射**：`OdmValidator.ValidationResult` 提供 `Model`（`Build()` 成功才有，完整性检查失败时为 `null`）与 `Configuration`（无论成败都有，因为在 `Build()` 之前就已快照）；`ModelBuilder` 自身也提供 `CreateConfigurationSnapshot()` 以及 `TypeConfigurations`/`ImplicitAssociationConfigurators`/`IgnoredTypes`/`ConfigurationRegistrations` 四个只读访问器。

检查脚本（配置期 + 模型期各一段；**隐式关联多块必须结合模型引用计数人工判定**）：

```csharp
//需要 using System.Linq; using Obase.Core.Odm; using Obase.Core.Odm.Builder;
//result 就是验证器的返回值（Validate() 必须正常返回才有 Configuration/Model）
var result = new MyOdmValidator().Validate();
var snapshot = result.Configuration;

// 一、配置期：重复登记 + 隐式关联多块提示 + 类型级 Ignore 与配置并存
foreach (var g in snapshot.Registrations.Where(r => r.ClrType != null).GroupBy(r => r.ClrType).Where(x => x.Count() > 1))
    Console.WriteLine($"⚠ 类型被重复配置: {g.Key.FullName} 登记了 {g.Count()} 次（{string.Join(" -> ", g.Select(r => r.Entry + "#" + r.Sequence))}），只有最后一次生效");

foreach (var g in snapshot.ImplicitAssociationConfigurators.GroupBy(b => b.EndsTag).Where(x => x.Count() > 1))
    Console.WriteLine($"提示: 同一端标签 {g.Key} 有 {g.Count()} 块，需结合模型判定是合法多条关系还是重复块");

foreach (var t in snapshot.IgnoredTypes.Where(t => snapshot.TypeConfigurations.ContainsKey(t)))
    Console.WriteLine($"⚠ 忽略与配置并存: {t.FullName} 既在类型级忽略名单里又建了配置项（该配置不生效）");

// 二、模型期：引用计数 + 孤儿隐式关联型（显式关联单独提示，不混为一谈）
var model = result.Model;
if (model != null)
{
    var refs = model.Types.OfType<EntityType>()
        .SelectMany(e => e.Elements.OfType<AssociationReference>()).ToList();
    var used = new HashSet<Type>(refs.Select(r => r.AssociationType.ClrType));
    var implicitTypes = model.Types.OfType<AssociationType>()
        .Where(p => p.ClrType.Name.StartsWith("ImplicitAssociation_")).ToList();

    foreach (var p in implicitTypes)
        Console.WriteLine($"    {p.ClrType.Name} 被引用 {refs.Count(r => r.AssociationType == p)} 次，映射表 {p.TargetTable}");

    foreach (var p in implicitTypes.Where(p => !used.Contains(p.ClrType)))
        Console.WriteLine($"⚠ 孤儿隐式关联型: {p.ClrType.Name}（映射表 {p.TargetTable}）没有被任何实体导航引用");

    foreach (var p in model.Types.OfType<AssociationType>()
                 .Where(p => !p.ClrType.Name.StartsWith("ImplicitAssociation_") && !used.Contains(p.ClrType)))
        Console.WriteLine($"提示: 显式关联型 {p.ClrType.Name} 未被任何实体导航引用，请确认是否为业务需要");
}
```
**关联引用在 `Elements` 里、不在 `Attributes` 里**：用 `entity.Attributes.OfType<AssociationReference>()` 收集"被引用类型"会永远得到空集合。另外 `ReferenceElement.ReferenceType` 已标记过时，收集被引用类型请用 `AssociationReference.AssociationType`。

**属性级 `Ignore` 的复查**（`IgnoreList` 与模型对照，6.5.x 也适用）：对每个配置项的 `IgnoreList` 成员，先在模型 `Elements` 里找**同名 `AssociationReference`**：
- **存在** → 该导航关系仍在模型里（显式 `AssociationReference(...)` 绑定绕过了属性级忽略），但 `Ignore` 抑制的是**默认推断**，可能是有意为之；报告为「Ignore 与显式绑定并存（需确认）」，不要当成关系已丢，也不要未经复验就删 `Ignore`（实测删除后可能多出推断生成的孤儿关联型）；
- **不存在，且属性类型是已注册的结构化类型** → 关系可能被丢弃（红旗），逐条核对是否判错/是否确为无端可绑。

纪律：

- **每个类型只从一个入口配置一次**：跨入口混用不是"两个都要"，是写错——想改类别就删掉原来那份；同一类型多处配置还可能出现互相矛盾的设置（如自增标志相反），以最后一次为准，必须合并成一处；
- **`Association()` 块按"关系"而非"端标签"判断冗余**：同端标签多块时，全部被各自导航引用 → 可能是合法的多条隐式关系（`advanced-configs-modeling.md` §2），保留并说明；同一关系的两个方向各写一块（互不引用对方属性）→ 应合并为一块并在两端都 `AssociationReference`；出现 0 引用的孤儿隐式关联型 → 查清来源（可能是重复块，也可能是**推断产生但未被使用的关联**，例如某导航属性后来被自定义 `Attribute(...)` 覆盖而推断仍建了一条关联型）：是重复块就删除或合并，是推断残留则补上预期的绑定或调整该属性的配置，不要机械删块；
- **`Ignore<T>()` 之后不要再配同一个类型**：要建模就别 `Ignore`，要忽略就别配；属性级 `Ignore` 与显式关联引用并存时，先核实显式绑定目标与 Ignore 的目的（抑制默认推断），改动后必须复跑模型；
- **孤儿隐式关联型不是"无害冗余"**：开启结构映射时它照样参与——非独立关联型会往它的映射表补外键列、给关联端建索引（`StorageStructMappingExecutor`），映射视图里也会多出一条。先查清来源：重复块就删除/合并，推断残留则补上预期绑定或调整该属性的配置；但**未被导航的显式关联型**不等于孤儿配置，需业务确认；
- **不要把 `ToString().issues` 的数量直接当成缺陷数**：逐条回模型确认后才能写进报告的冗余清单。

**④ 外部包类型的配置情况**（领域类引用了当前项目之外的包时必写）：

| 要说明的 | 内容 |
|---|---|
| 配了哪些 | 逐个列出被配进模型的外部包类型、**来自哪个包**、判成了哪一类（实体型/显式关联型/复杂类型）、是"直接引用"还是"传递展开进来的"；多包时**按包分组**列出，与 `OdmConfigurations/` 的静态类一一对应 |
| 传递展开 | 若某个外部类型又引用了别的包内类型，说明展开了几层、都展开了什么；已处理的类型是否去重（防循环） |
| 没配什么 | 明确说明**还有哪些外部包类型没配**、以及"调用方若要配置再提出" |
| **判断依据的可靠性** | 是否取到了这些包的**源代码/XML 注释**。**没取到、或取到的源码没有注释时，必须明确告知**，并逐条列出由此不确定的判定（哪些是靠"属性名 + 类型"硬判的、哪里可能判错、请调用方核对） |

> 这一条不是可选项：外部包类型不在调用方的领域项目里，其领域语义（主键、实体/关联之分）**只能靠注释或硬判**，不说清楚依据，调用方无从核对。

**⑤ 配置对象的来源**（目标项目是 `preconditions.md`「第 0 步附则」里的 **B 类**时必写）——说明：

| 要说明的 | 内容 |
|---|---|
| 为哪个包配 | 经调用方确认的**领域模型包名 + 版本**，以及确认的时间/出处（避免事后对不上） |
| 为什么是它 | 目标项目自身没有领域类（只引用了包）这一事实，以及候选包里为什么选它 |
| 其余包 | 同项目引用的其他领域包**未纳入本次范围**，需要时另行提出 |

> **B 类时 ④ 与 ⑤ 都要写**：④ 说明这个包（以及它传递引用到的包）里**配了哪些类型**，⑤ 说明**为什么是这个包**；
> 报告合并写成「配置对象来源与外部包类型」一节即可（格式见 `references/post-generation-checklist.md` D2）。
>
> 交付的是**可运行、已验证**的配置：报告里给出的每一个表名、字段名都要能在②的表格里找到对应行。
