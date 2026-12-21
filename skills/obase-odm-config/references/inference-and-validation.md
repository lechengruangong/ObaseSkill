# Obase 推断规则与完整性检查速查（.NET）

**适用版本：Obase 6.5+**；规则以源码 `Src/Obase/Obase.Core/Odm` 为准，与官方文档仍不一致的地方集中列在 §10.3。

## 1. 领域类型的判断（判断领域类型时的通用做法）

拿到一份领域模型、开始写配置之前，先做这一步：**逐个类型判定它在领域里是实体型、显式关联型还是隐式关联型**。这一步不看 Obase 的 API，只看领域本身；判完之后 §3 的机械判据用来核对"按推断会认成什么"——认不出来或认得不对的，就在配置里显式指定。

> **先确认"领域模型在哪"**：领域类不一定在被要求配置的那个项目里。目标项目可能只是一个基础设施壳项目（只有 `ContextConfigProvider` 子类、空的配置骨架、DI 注册），领域类全在它引用的 NuGet 包里——**此时要先向调用方确认"为哪个包做配置"，确认后再往下判定**，判定与配置逻辑与包内类型在不在本项目无关。判断方法与提问格式见 `preconditions.md`「第 0 步附则」与 `post-generation-checklist.md` A0-2 / D3。

### 1.1 三类结构化类型的语义

三类结构化类型的**领域语义**决定了后续怎么配：

| 类型 | 领域语义 | 是否在领域里定义类 |
|---|---|---|
| 实体型 | 领域中**具有唯一确定的主键**、用于表示实体而定义的类型 | 是 |
| 显式关联型 | 领域中用于表示**具有独属于该关联的属性**而定义的类型 | 是 |
| 隐式关联型 | 领域中用于表示**不具有独属于关联的属性**的关联 | **否**——它不定义类，只表现为一个实体型引用另一个实体型 |

**判断的顺序**：先看领域含义（注释、命名、这个类在业务上是什么），再用下面的规则逐条套；两者冲突时以领域含义为准，改用"显式配置"把结论固定下来。

### 1.2 判断规则

**⓪ 通用经验法则（先看这条，再走 ①–⑥）**

> 领域模型**通常很少使用联合主键**。一个类"**引用了两个实体型 + 它们各自的主键**"，绝大多数情况下就是**显式关联型**——关联的天然标识本来就是两端主键的组合。
>
> **但如果这种形态还引用了其他类型**（或被第三方类型引用），它就不再是一条"关系"，而是**"显式关联的实体化"**——判为**实体型**，主键取两端主键组成的联合主键。

**这条法则为什么重要**：它把"联合主键"从"**实体型的证据**"翻转为"**关联型的证据**"，直接掐掉"看到联合主键就往实体型上判"这个最常见的误判方向。判定时先套这条，再用 ①–⑥ 校验。

**两个方向的完整表述：**

| 观察到的形态 | 判定 |
|---|---|
| 引用 2 个实体型 + 各自的主键，**没有别的引用** | **显式关联型** |
| 同上，**但还引用了第三个类型** | **实体型**（显式关联的实体化，联合主键） |
| 同上，**但被第三方属性以它为引用类型**（引用方不是它的端） | **实体型**（同上） |
| 引用 2 个实体型 + 各自的主键，**同时被自己的某个端导航** | **仍是显式关联型**（导航不是改判理由） |

**① 实体型**：满足任一条即判为实体型。

1. 类内存在 `code`、`id`、`自身类名+code`、`自身类名+id` 这类属性（**注释中明确写为主键的属性**同样算数）；
2. 类内属性虽然不符合上一条，但**自身的注释或命名表达了实体的含义**（例如注释写明"这是一个实体"、名字是业务对象本身），也判为实体型。

**② 显式关联型**：满足任一条即判为显式关联型。

1. 类内有引用了其他实体型的属性，且**没有** `code`、`id`、`自身类名+code`、`自身类名+id` 这类属性、注释中也不存在明确的主键属性；
2. 类内属性虽然不符合上一条，但**自身的命名表达了关联的含义**（例如 `StudentCourse`、`ProductCategory` 这种"两端名字拼起来"的命名）；
3. 类内**存在每个被引用实体型的主键属性**（例如同时有 `StudentId` 与 `CourseId`）——这意味着该类型本身承载了关联的标识，也判为显式关联型。

**③ 隐式关联型**：**只在实体型之间成立，不需要单独定义类**。只要实体型内存在引用其他实体型的属性，就判定这两个类型之间存在隐式关联型（它是这三个概念里唯一没有对应类的，后续只能通过 `modelBuilder.Association()` + 关联端来配置，详见 §5）。

**④ 例外：不要被判据骗过去——"关联型转实体型"（**关联型自己又引用了别的类型**）**。这是最重要的一条例外。如果按 ② 判出来是显式关联型，但类内除了作为关联两端的类型之外，**还引用了第三个实体型或关联型**，此时**不能**判为显式关联型，必须判为**实体型**。

> ⚠ **本例外是窄口，不是"关联型不好配就转实体"的通道。** 用联合主键实体化**只有两个正当理由**（本条 ④ 与 ④-bis），且都是**结构性硬约束**。**领域语义上是显式关联型的类型，默认一律配成显式关联型**——判定方向永远是"先当关联型，命中硬约束才改判"，不是"先转实体、配不下去再说"。反面清单（哪些"理由"不成立）见 ⑤ 之后的「实体化的反面清单」。滥用会带来语义偏移与主键/端列重名，且完整性检查与 `OdmValidator` **都不会报**。
根本原因是一条硬性结构约束：**关联型不能再引用其他的实体型或关联型**——关联型只表达"两个（或多个）端之间的那条关系"，它本身不参与别的关联。所以一旦这个类还需要跟第三个类型建立关系，它就已经不再是"一条关联"，而是**一个由关联转成的实体型**。

| 判定要素 | 说明 |
|---|---|
| 触发条件 | 类内引用了 **3 个及以上**的实体型/关联型；或"两端之外还多引用了一个类型" |
| 典型来源 | 本来只想表达 A 与 B 之间的关联，但业务上这个关联又要挂到 C 上（例如"A 与 B 的关联"还要引用"商品"） |
| 结论 | **判为实体型**，主键取各被引用实体的主键组成的**联合主键** |
| 主键来源 | 类内为每个被引用类型保留的外键属性，或"仅用于反持久化"的带参构造的形参 |

举例：一个"选课"类把三方关系固定下来，主键是 `(StudentId, CourseId, TeacherId)`；再如一个"报名"类，本来表达"主单 ↔ 客户"这条关联，但它又引用了"商品"，于是必须提升为实体型，主键 `(主单Id, 客户Id)`，而"与商品的关系"由**它自己**作为一端的显式关联型另行承载。

**同一结构的错法对照（这是实战中最常见的判反方向）：**

| 判法 | 报名类 A | 明细类 B | 结果 |
|---|---|---|---|
| ✅ 正确 | **实体型**，联合主键 `(A 的两个键)` | **显式关联型**，端 = A（双键）/ 商品 | `IsValid` 通过，**关系一条不丢**（全量项目实测 59 条关联引用） |
| ❌ 判反 | 显式关联型 | 实体型，联合主键 `(A 的两个键 + 商品的键)` | 也能 `IsValid = True`，但**必须 `Ignore` 掉两条导航**（A 上的明细集合、通知类 C 上的 A 引用），**静默丢关系**（全量项目实测 55 条） |

> **判反也能过校验**——因为完整性检查只看"已声明元素是否自洽"，不看"关系是否丢"。所以 `IsValid = True` 不能作为判定正确的证据，**导航属性的 `Ignore` 才是要盯的信号**。
>
> 最小复现（6.5.5，4 个类）实测：判对时 `实体型=5 关联型=4 关联引用=5`；判反后 `实体型=5 关联型=2 关联引用=2`——**少掉的那 3 条正是被 `Ignore` 掉和被"关联型化"吞掉的关系**。完整配置与映射视图对照见 `worked-examples.md` 范例十四。

**注意区分两种"多引用"**：

- **多引用是"这个类自己的关联"** → 判实体型（本条④）。判据：它引用的类型与它**不构成同一条关系的两端**，而是它自身要挂上去的对象；
- **多引用只是"多端关联"** → 仍判显式关联型（例如一个关联型同时连接 3 个实体型、且没有别的引用，它仍是一条多方关联）。

**④-bis 例外：判成显式关联型、但**别人**把它当属性类型引用（引用方不是它的端）**。结构上关联型只能有端、不能再被别的类型"指过去"，这种引用无法构成合法的关联引用——`EntityTypeConfiguration.CreateReferenceElement` 会去关联型的属性里找"第一个类型等于引用方"的属性当左端，找不到就留下空左端，完整性检查报 `{ClrType}的关联引用{名}的左端未能自动推断,请手动配置此关联引用的左端.`。**报错文案里的"手动配置左端"不要照做**：左端是框架内部字段，配置面没有入口、也不需要设置（见 `api-reference.md` §8.19），这条报错没有任何"补"的办法，只能回到判定层面解决。

所以这类类型要**改判成实体型**（主键取被引用方的各自主键组成的联合主键）。典型形态：一个"类目 ↔ 属性值"的关联型，被另一个类型用属性直接引用（引用方不是它的端），于是改为联合主键 `(类目Id, 属性Id, 值Id)` 的实体型；它原本的两个引用随之变成普通的实体间关联，引用方那条关联引用也能正常推断（左右端由框架自动填）。

**⑤ 判成显式关联型后，不要因为"它只有带参构造"而改判**。这是最容易被技术困难带偏的一处：这类关系型类常常写成"私有字段 + 仅用于反持久化的 `protected` 带参构造"，看起来只能靠"实体型 + 联合主键"才配得下去。**事实不是这样——`HasConstructor(ConstructorInfo).Map(...).End()` 在显式关联型上完全可用**（见 §8 的说明与 `worked-examples.md` 范例六，均已实测通过）：

```csharp
//示例：一个"主单 ↔ 商品"的显式关联型 Detail，端指向"报名"实体型 Signup
var association = modelBuilder.Association<Detail>();
var signupEnd = association.AssociationEnd(p => p.Signup);
signupEnd.HasMapping("SignupId", "SignupId");     // 端有多个主键就配多条，
signupEnd.HasMapping("ClientId", "ClientId");     // 但必须复用同一个端的返回值
association.AssociationEnd(p => p.Goods).HasMapping("GoodsId", "GoodsId");
association.ToTable(nameof(Detail));
association.HasConstructor(Ctors.Get<Detail>(
        typeof(long), typeof(int), typeof(long)))
    .Map(p => p.ClientId).Map(p => p.SignupId).Map(p => p.GoodsId).End();
```

**需要改判为实体型的正当理由只有两条，都是结构性的**：④ 的"关联型又引用了别的类型"（**硬性结构约束，必须改判**）；或者**它的类型被第三方属性当引用类型用**——引用方**不是它的端**。这时不改成实体型（联合主键），那条关联引用就建不成立（报"左端未能自动推断"，而这个内部字段没有可配的入口）。

**⑤-bis 实体化的反面清单：以下理由一律不成立，命中就必须保持显式关联型。**

| ❌ 看似理由 | 为什么不能作为依据 |
|---|---|
| 只有带参构造、没有无参构造 | 显式关联型照样配 `HasConstructor(ConstructorInfo).Map(...).End()`（下方 ⑤ 的代码即实测通过）。**构造器从来不是改判理由** |
| 属性全是只读的 | 同上；只读属性用构造参数 `Map` 即可 |
| 联合主键"更好配" / "看起来就像实体" | 不是技术理由。改判会让"关系"变成"实体"，偏离领域语义 |
| **被判成显式关联型，但它连接了 3 个以上实体型** | 只要这些引用**构成同一条多方关系**、且没有别的引用 → 仍是一条多方关联，**仍是显式关联型**（见 ④ 末尾"多引用"的区分） |
| 实体型上出现 `List<该关联型>` / 单值属性 | 这是**合法的显式关联引用**：`Association<Xxx>()` 注册后单条引用会被自动推断成指向关联型本身（实测）。**不是**"关联型承载不了、所以该转实体" |
| 被**它自己的端**导航（`Order.Items`、`Content.Categories`） | 关联引用可直接指向关联型，见下方实测。**不是**改判理由 |
| **`Ignore` 掉那条接不上的导航就能过校验** | 这是**判定错误**的症状，不是解法。`Ignore` 导航 = 删关系，而完整性检查不报。先回到 ④/④-bis 复核角色，必要时做 A↔B 对调 |
| **改成实体型后"更顺手"（主键列正好就是外键列）** | "顺手"不是理由；只有 ④ / ④-bis 命中时才允许改判 |

> **反过来要纠正一个常见误解：被它自己的端导航，不需要改判。** 导航方本身就是关联型的一个端时，**关联引用可以直接指向关联型**，完整性检查通过、导航一条不丢。实测：3 个关联型保持原样，3 条"元素是该关联型"的集合导航，其"对应关联型"就是这 3 个关联型本身，`IsValid = true`。**所以"被导航"不是改判理由**——改判实体型只是可选写法（联合主键；适合它还要再引用第三个实体型的场合）。仅仅"它没有无参构造"更不是理由。

> 实测（某五个领域包）：三类**被第三方引用**的关联型必须按实体型配；另外几个只被自家端导航的，当时也改成了实体型，**那样能过，但不改也能过**（后续项目的对照实测）。清单见 `worked-examples.md` 范例十三。
>
> 代价要说清：改按实体型后，**联合主键列**与**关联端映射列**常常是同一列的两个声明（`ContentCode`/`ContentCategoryCode` 这类），映射视图里会连续出现两次同名列。完整性检查**不报**这个问题，建表 DDL 层面需要调用方在真实库上核对——交付报告里必须写这一条。

> **三种判断的落点差别很大**：实体型要配主键/自增/映射表，显式关联型要配两端与关联端映射，隐式关联型**没有类可配**、只能补配置。判错类别再去配，通常的结局是完整性检查报"未配置映射表""关联端少于 2 个"一类错误。

**⑥ 复杂类型：先看用法，再看形状——只有"某个属性的类型正是它"才算。** 判复杂类型的顺序不能反：

| 这个 `struct` 在领域模型里怎么出现 | 判定 |
|---|---|
| 某个实体型/显式关联型的属性，**类型就是它本身**——如 `Student` 有 `Address Address` | **复杂类型**：`modelBuilder.Complex<T>()`，随宿主类型的字段存储 |
| 只出现在**方法参数、方法返回值、局部变量、接口/委托签名、事件参数、常量、静态配置**里 | **不判定为复杂类型**：它根本不进模型，**不注册、也不配 `Complex<T>()`** |
| 作为**泛型/容器的类型实参**出现——`List<Address>`、`Address[]`、`HashSet<Address>`、`Dictionary<string, Address>` 之类 | **不判定为复杂类型**（一般也不这么配）：Obase 按"元素类型"处理集合，复杂类型在集合里怎么落库没有可靠依据，**不要自作主张写 `Complex<T>()`**。要按值存，优先让集合**元素**是实体型、或用别的属性承载；坚持原样配的话，必须先用 `OdmValidator` 实际验证通过，并在交付报告里写明这一处 |
| 明明是值对象、也确实**直接落在一个属性上**，但本意不参与持久化 | 仍是复杂类型；不想持久化就在**宿主类型的那一个属性**上 `Ignore`，而不是靠不注册来回避 |

> 关键词是"**属性的类型正是它**"：**"引用了它"不算，`List<它>` 也不算**。前面几条判据（实体型、显式关联型）看的是"类里有没有引用别的实体"，复杂类型不一样——它得有一个**宿主属性**，字段直接长在这个属性上。

为什么必须加这一条：`struct` 只是个形状特征，**形状不决定它参与建模**。查询条件（`QueryFilter`）、分页统计（`PagedResult<T>` 里的结构）、转换结果包装（`ConversionResult`）这类结构体天天被当方法参数传来传去，却从来没有哪个领域类把它直接当属性；而 `List<Address>`、`Address[]` 这种集合属性，也从来不是靠在元素类型上配 `Complex<T>()` 来落库的。两种都按"是 `struct` 就注册成复杂类型"处理，只是往模型里塞了没人用的类型。

判断的动作只有一个：在领域模型里查一遍**有没有哪个结构化类型，其某个属性的类型就是这个 `struct` 本身**（不是 `List<它>`、不是它的数组）。有 → 按复杂类型配；没有 → 它不进模型，最多在报告的"不参与建模"里记一行。**外部包里带进来的 `struct` 同样这么判**。

> 反过来也成立：**复杂类型必须有宿主属性**，而且那个属性的类型得**正是它**。既没有这样一条属性，就不该 `Complex<T>()`；真要按值存一堆同构数据，正确做法是让它们的载体成为实体型，而不是把结构体塞进集合再指望复杂类型。

### 1.3 判断结论与配置的对应

| 判出的类型 | 注册入口 | 必须确认的配置 |
|---|---|---|
| 实体型 | `modelBuilder.Entity<T>()` | 主键（名字不符合命名规则时必配）、是否自增、映射表、构造器 |
| 显式关联型 | `modelBuilder.Association<T>()` | 两个（或以上）关联端及其 `HasMapping`、关联表名、构造器（**用 `HasConstructor(ConstructorInfo).Map(...).End()`，与实体型写法相同**） |
| 隐式关联型 | 没有对应的类；由实体型上的引用属性推断，或 `modelBuilder.Association()` 显式建模 | 关联端、映射、关联引用的左右端（后两者由框架自动填，无需手配） |
| 复杂类型 | `modelBuilder.Complex<T>()` | 无独立存储，随宿主类型的字段走 |

**来自外部包的类型按同一张表处理**——判定规则、注册入口、必备配置与本项目内的类型**完全一致**，不因为"它是别的包里的"而简化。包里带进来的 `struct` 同样先过 ⑥ 那一问：没有哪个属性**直接**是它，就一样不判为复杂类型。配哪些包、传递展开到几层、拿不到源码时怎么处理，见 `domain-analysis.md` 的「第 1 步附则：外部包类型默认配到哪一层」；目标项目自身没有领域类（B 类）时，先看 `preconditions.md` 的「第 0 步附则」。

判完类型再往下走：§3 是代码层面的机械判据，用来核对"按推断会认成什么"——**它不看用法，凡是 `struct` 都硬判成复杂类型**，所以 ⑥ 的"有没有被当成属性引用"只能靠人判，两者冲突时以 ⑥ 为准（不注册，而不是硬按 `Complex<T>()` 配）。认不出来或认得不对的，按上表显式配置。

## 2. 推断总览

推断 = 建模时**尝试按规则自动配置**；任何一条推断都带 `overrided = false`，即**已有显式配置时该推断不生效**，因此"已显式配过"永远优先。推断分两类：

| 分类 | 发生时机 | 决定什么 |
|---|---|---|
| 注册推断 | 未显式注册的类型被自动识别（`DefaultAssemblyAnalyzer`） | 哪些类型被注册为哪种结构化类型、哪些属性成为类型元素 |
| 配置推断 | `ReflectionModeling`（`DefaultTypeAnalyzer` / `DefaultTypeMemberAnalyzer`）与 `DefaultComplementConfigurator` | 已注册类型上生成哪些必须的配置（表名、主键、自增、构造器、映射字段、取值器/设值器、左右端——左右端属内部机制，自动填） |

> **本 Skill 的配置一律逐个注册**（`Entity<T>()` / `Association<T>()` / `Complex<T>()`），不使用按程序集批量注册的入口。下面这一节保留**机械判据**，用途是**说明"推断会怎么认类型"**——知道推断的默认结论，才知道哪些类型**必须显式指定类别与主键**（机械判据与领域语义不一致的那些），也才不会漏配。逐条写显式配置时，判据与结论一一对应，不会出现"整批捞进来一个意料之外的类型"。

## 3. 结构化类型的注册推断（机械判据）

判据如下（`DefaultAssemblyAnalyzer.Analyze`，源码 `Builder\DefaultAssemblyAnalyzer.cs:55-91`）。按类型逐个分析时直接使用传入的类型；按程序集分析时只遍历 `assembly.GetExportedTypes()`（**仅公开类型**）：

> §1.2 的判据是**领域语义**层面的判断，用于决定"该配成什么"以及类型不够典型时该怎么显式指定；下表是**代码层面**的机械判据，只按属性名与类型硬判，不读注释、不看业务含义，**更不看这个类型被谁引用**。两者结论不同的场合，以 §1.2 为准去显式配置（含"是 `struct` 但没人拿它当属性 → 不配"这种情形）。

| 目标类别 | 判据（可机械判定） |
|---|---|
| 先决过滤 | `_ignoredTypes.Contains(type)` → 跳过；`modelBuilder.FindConfiguration(type) != null` → 跳过；`type.IsEnum \|\| type.IsInterface \|\| type.IsAbstract` → 跳过 |
| 实体型 | `type.IsClass` 且 `Utils.ExistIdentity(type, out _) == true`：存在属性名（**小写比较**）等于 `code`、`id`、`<类名小写>code`、`<类名小写>id` 之一，且属性类型 ∈ `{short, int, long, string}` |
| 显式关联型 | `type.IsClass` 且不存在上述任意一个属性（`ExistIdentity == false`） |
| 复杂类型 | `!type.IsClass && type.IsValueType`（即 `struct`；枚举已被前一步过滤） |
| 不参与推断 | 枚举、接口、抽象类、`Ignore` 列表中的类型、已注册（已配置）的类型 |

> 判据原文（文档）："对于存在名称为id,code,类名id,类名code的属性且属性类型是int,long,short和string类型的类,推断为实体型"；"对于不存在名称为id,code,类名id,类名code的属性且属性类型是int,long,short和string类型的类,推断为显式关联型"；"对于结构体,推断为复杂类型"。
> 源码补充：名称匹配是 `property.Name.ToLower()` 与四个**全小写**候选比较，因此 `ID`、`Code`、`StudentCode` 均命中；类型匹配只认 `short/int/long/string`（**不含** `byte`、`uint`、`ulong`）。

> **机械判据的"复杂类型"那一行只看形状，不看用法**——它对任何 `struct` 都给出"复杂类型"。但一个结构体是否真的进模型，取决于**有没有领域类拿它当属性**（§1.2 ⑥）：只被方法参数、返回值、局部变量用到的结构体，推断规则认成"复杂类型"也没有宿主，**不要因此去 `Complex<T>()` 注册**。机械判据用来理解"推断会怎么认"，不用来替代"它该不该进模型"。

## 4. 结构化类型配置推断

判断出类别之后，各类别的配置推断如下（**判据只认属性名与类型，与 §1.2 的领域判断无关**——§1.2 判成实体型、但类名不符合命名规则的，主键必须自己配，见本节末尾的对照）：

| 类型 | 配置项 | 推断规则 | 机械判据 |
|---|---|---|---|
| 共通 | 构造器 | 无参构造函数 → 构造器（`HasConstructor(ctor, false)`）；**推断不中或要绑定只读属性时，一律用 `HasConstructor(ConstructorInfo)` 显式配（推荐），不要用委托重载** | 取 `type.GetConstructors(Public\|NonPublic\|Instance)` 中**参数个数为 0** 的那个；最终生效的是"最后一个" `Public` / `internal` / `private protected` / `protected internal` 的无参构造；若上述可见性都无，则回退为**第一个**无参构造（含 private/protected）。**源码 `Builder\DefaultTypeAnalyzer.cs:65-97`**。**这一条在真实项目里往往"整批"命中**：用"私有字段 + 仅用于重建的 `protected`/`protected internal` 带参构造"的领域项目，常常**所有**结构化类型都没有合格的 public 无参构造（实测一个项目里 9 个类型全中，`Build()` 第一个就抛 `无法获取Xxx.Client的public或protect internal且无参的构造函数,请为其配置构造函数.`，补一个才报下一个）。所以写配置时**一次列全、一次配全**，不要靠反复跑校验来发现 |
| **共通** | **构造参数绑定（无推断）** | **Obase 只推断"选哪个构造函数"，完全不推断"参数绑哪个成员"**。带参构造的每个参数都必须手工 `Map`；`DefaultTypeAnalyzer` 从不读参数名、参数类型或 XML 注释，`End()` 仅校验"参数队列已空" | **证据优先级**（决定 `Map` 到谁）：**① 构造函数体里的赋值语句**（`PersonId = personId` → `personId → PersonId`，最可靠）**＞ ② 参数名与属性名同名/同义 ＞ ③ 参数类型 + 只读属性集合（用于校验）＞ ④ XML `<param>` 注释（只能旁证，不能作依据）**。`Map` 的**调用顺序必须与构造参数位次一致**，顺序错了**不报错**、只把值绑到错的成员（类型相同时完全静默）。**不要用 `MapDefault()`**——它按参数名找元素（`ParameterConfiguration.cs:130`），参数名叫 `key` 而属性叫 `Id` 时一条都绑不上，实测报 `的属性{名}没有设值器,且没有在构造函数中使用.`。**显式配置压过推断**：推断侧传 `overrided=false`（`StructuralTypeConfiguration.cs:669-684`），你写的 `HasConstructor(ConstructorInfo)` 不会被覆盖 |
| **共通** | **注册顺序（两条硬依赖）** | 这两项**不受"符合推断就不用写"豁免**，是写配置的次序约束 | **① 隐式关联的端必须先注册为实体型**：`AssociationEnd<T>()` 在**调用时**就查注册表，未注册当场抛 `XXX类型还未注册,不能参与构建隐式关联.`（`AssociationConfiguratorBuilder.cs:114`），不等到 `Build()`。**② 继承必须先配父类**：`DeriveFrom` 不校验（`StructuralTypeConfiguration.cs:1443-1450`），但顺序写反必定失败——**6.5.5 起抛可读 `ArgumentException`，消息直接写明"继承要求父类在前,子类在后"**；6.5.5 之前是裸 NRE（父类完全没注册 → 堆栈在 `GetDerivingConcreteTypeValue`；"子先父后但都配齐" → 更早在 `GetDerivingConfigChain`）。父类还须配全判别器 + **自身**判别值，6.5.5 否则报 `存在派生类型,作为基类型却没有配置具体类型判别值`。**其余顺序可自动重排但不可依赖**：`ModelBuilder.cs:302-305` 按"复杂类型 0 / 实体型继承链深度 +1 / 关联型 50"排序，排的是**构建次序**、不改注册时刻；同分项之间的先后无保证 |
| 实体型 | 映射表 | 类名 → 表名 | `TargetTable` 为空时 `ToTable(type.Name, false)` |
| 实体型 | 主键 | 命中 §1.2 主键命名的属性 → 主键 | `HasKeyAttribute(id.Name, false)`（`overrided=false` 时**仅第一个命中项生效**，运行时发现同一类型上出现两个主键时按此判断） |
| 实体型 | 自增 | 单一主键且未显式配过自增 → 自增 | `_keyAttributes.Count == 1 && !_keyIncreaseHasSet && (主键类型 == typeof(int) \|\| == typeof(long))`（源码 `Builder\EntityTypeConfiguration.cs:266-271`；**不含 short**） |
| 显式关联型 | 映射表 | 类名 → 表名 | 非 `ImplicitAssociation` 派生时 `ToTable(type.Name, false)` |
| 显式关联型 | 显式关联 | 推断为显式关联 | `IsVisible(true, false)`（`DefaultTypeAnalyzer.cs:200`） |
| 复杂类型 | — | 无配置推断 | — |
| 通用（Property 可见性） | — | 只有 `ClrType.GetProperties()` 返回的 public 属性进入反射管道 | 非 public 属性不参与推断，只能显式配置 |

> **构造器推断只解决"用哪个构造函数建实例"，不解决"属性能不能被赋上值"**，这是两件独立的事（§8 的第 3 / 4 / 5a 条就是后者的报错）：
>
> - 前者：有没有**无参**构造可用（上表）——没有就 `HasConstructor(ConstructorInfo)` 显式指定；
> - 后者：每个属性要么有**被接受的 setter**（`public` / `internal` / `private protected` / `protected internal`，见上表下方"配置：设值器"判据），要么被 `Map` 成构造参数。
>
> 所以**"这个类型有无参构造"并不能推出"构造器这项没问题"**：一个只有 `public Xxx()`、同时又有只读属性的类型，必须改用**带参构造**把那些只读属性 `Map` 进去——`HasConstructor(...)` 会覆盖推断选中的无参构造。`Map` 的顺序与构造参数顺序一致（源码 `Builder\ParameterConfiguration.cs:82-97` 按队列逐个出队）；少 `Map` 则 `End()` 抛 `还有参数没有配置，不能返回.`，多 `Map` 被静默忽略。

符合与不符合推断的对照（同样的实体型，右侧需要显式配置）：

```csharp
// ✅ 符合推断：类名 Student → 表 Student；Id 为单一 int 主键 → 自动主键 + 自增
public class Student { public int Id { get; set; } public string Name { get; set; } }

// ❌ 不符合推断（推断不出的部分必须显式配）：
//   1. 主键是 string → 不会自增，若要自增必须改类型
//   2. 同时存在 Id 与 Code → 推断只认第一个，联合主键必须显式配
//   3. 表名要改成 t_student → 推断只会用类名
public class Student { public string Id { get; set; } public string Code { get; set; } }

var cfg = modelBuilder.Entity<Student>();
cfg.HasKeyAttribute(p => p.Id).HasKeyAttribute(p => p.Code);  // 显式联合主键
cfg.HasKeyIsSelfIncreased(false);                             // 显式关闭自增
cfg.ToTable("t_student");                                     // 显式表名
```

按 §1.2 判成实体型、但类里没有 `id`/`code` 一类属性的类型，机械判据会把它当显式关联型注册，此时必须手动接管：

```csharp
// 领域上是实体，但主键叫 StudentNo（不符合 id/code/类名+id 的命名）→ 机械判据会判成显式关联型
// 显式注册为实体型后，主键推断同样不会命中，必须自己配主键
var cfg2 = modelBuilder.Entity<Student>();
cfg2.HasKeyAttribute(p => p.StudentNo);                       // 主键名不符合命名规则 → 必须显式配
cfg2.ToTable("Student");
```

反过来，按 §1.2 例外条款判成实体型的"关联型转实体型"（引用了 3 个及以上实体型的类型），主键是联合主键，两个主键都要显式配置，且不能自增（见 §7 的"联合主键不能配置为自增"）。

## 5. 隐式关联型推断

### 注册推断（`EntityTypeConfiguration.CreateImplicitAssociationConfiguration`，源码 `Builder\EntityTypeConfiguration.cs:402-473`）

| 判据 | 结果 |
|---|---|
| 属性类型（取多重性后的元素类型）是**基元类型** | 不参与（`PrimitiveType.IsObasePrimitiveType(type)` → `continue`） |
| 属性类型未被配置为任何结构化类型 | 不参与 |
| 属性类型是**已注册的实体型**（含自身） | 该实体与自身之间推断**两方隐式关联**（端类型 = `[当前实体型, 属性类型]`） |
| 属性类型是 `Tuple<...>`（`Utils.IsTuple`：`Tuple<>` 到 `Tuple<,,,,,,,>`，1~8 个泛型参数；**不支持 `ValueTuple`**）且**每一项都是实体型** | 推断**多方隐式关联**（端类型 = `[当前实体型] + type.GetGenericArguments()`） |
| 元组中任意一项不是实体型 | 不参与 |
| 属性名在 `IgnoreList` 中，或属性 `DeclaringType != 当前类` 且本类有基类（继承属性由基类侧处理） | 不参与 |
| 该端类型组合的端标签已存在隐式关联建造器 | 不参与（`FindImplicitAssociationConfigurationBuilder(endTags) != null` → `continue`） |

端标签 `endsTag` = 各端实体型 **FullName 排序后用 `/` 连接**（`AssociationConfiguratorBuilder.GenerateEndsTag`）→ **顺序无关**：同一组类型只建一条隐式关联。

### 配置推断：映射表归属（`DefaultTypeAnalyzer.GetTargetTable`，源码 `Builder\DefaultTypeAnalyzer.cs:208-270`）

记 A、B 为两个端实体型；"A 上 B"= A 的属性中存在元素类型为 B 的属性（集合记"一对多"，非集合记"一对一"，无该属性记"无"）；`无×无`、`一对一×一对一` → 不推断（返回 null，需手动 `ToTable`）。

| A 上 B ＼ B 上 A | 一对一 | 一对多 | 无 |
|---|---|---|---|
| **一对一** | 不推断（null） | 关联表 = **A** | 关联表 = **A** |
| **一对多** | 关联表 = **B** | 关联表 = **`AAsB`**（端类型名拼接：`{A.Name}Ass{B.Name}`） | 关联表 = **B** |
| **无** | 关联表 = **B** | 关联表 = **A** | 不推断（null） |

其他配置推断要点：

- **伴随端优先级最高**：端数 = 2 时先按"伴随端"（`AsCompanion`）取其实体型映射表，再按上表推断；两次 `ToTable(..., false)` 都不覆盖已有值，所以**伴随端的表名会压过多重性推断结果**（`DefaultTypeAnalyzer.cs:137-161`）。
- **端数 ≠ 2（多方关联）**：直接推断为独立表 `MultiAss` + 各端类型名顺序拼接，如 `MultiAssStudentTeacherCourse`（`DefaultTypeAnalyzer.cs:160`）。
- 隐式关联型统一推断为隐式关联：2 端 `IsVisible(false)`，3 端及以上 `IsVisible(true)`（`AssociationConfiguratorBuilder.cs:236`）。
- **两个实体间只推断一次**：同一组端类型（顺序无关）只建一条隐式关联；同一实体上**第二个指向同一端类型组合的引用**因 `FindProperty(endsTag) != null` 而不再自动建关联引用（`EntityTypeConfiguration.cs:371`）。要让两个类之间存在**多个不同关系**，必须为每个关系显式 `modelBuilder.Association()` + `AssociationEnd<T>(...).HasMapping(...)` + `AssociationReference(p => p.属性)` + `ToTable(...)`（参见 `Obase进阶使用/Obase如何配置两个类之间的多个不同隐式关系_dotNet.md`）。
- **自关联（所有端同类型）不自动配关联引用（左右端也推不出来）**，需手写两个端并各自绑 `AssociationReference`（`EntityTypeConfiguration.cs:378`、`EntityTypeConfiguration.cs:1424-1478` 的 `firstType == 所有端` 分支）。注意：手写时要配的是**端和引用**，左右端仍由框架自动填。

## 6. 类型元素推断

### 共通过滤（`StructuralTypeConfiguration.ReflectionModeling`，源码 `:1270-1310`）

属性进入元素集合的条件：不在 `IgnoreList` 中，且 `DeclaringType == 当前类 || 无基类`，且满足三者之一：管道 `AsElement` 返回 true、`ModelBuilder.FindConfiguration(元素类型) != null`、`Utils.IsTuple(元素类型)`。

元素进入集合后的取值器/设值器按成员可见性配置：反射入口 `ClrType.GetProperties()` **只返回 public 属性**（所以"完全声明为 protected internal 的属性不会被推断"）；取值器只认 **public 的 Get 方法**，设值器则接受非 private 的 Set 方法（public、`internal`、`private protected`，即 `IsAssembly`/`IsFamilyAndAssembly`/`IsFamilyOrAssembly`）。

多重性判据（`Utils.GetIsMultiple`）：`PropertyType.GetInterface("IEnumerable") != null && PropertyType != typeof(string)` → 集合；元素类型 = 数组取 `GetElementType()`，否则取 `GenericTypeArguments[0]`。

### 属性推断

| 项 | 判定 |
|---|---|
| 注册 | 属性类型满足 `PrimitiveType.IsObasePrimitiveType`（先拆 `Nullable<>`，再判 `IsPrimitive \|\| string \|\| DateTime \|\| TimeSpan \|\| Guid \|\| decimal \|\| IsEnum`） |
| 配置：映射字段 | `ToField(属性名, false)` → 字段名默认等于属性名（`AttributeConfiguration.cs:747`：`if (string.IsNullOrEmpty(TargetField)) TargetField = Name`） |
| 配置：取值器 | `GetMethod != null && GetMethod 是 Public` → 值类型用属性、否则用 `GetMethod`（`HasValueGetter(..., false)`） |
| 配置：设值器 | `SetMethod != null && (Public \|\| internal \|\| private protected \|\| protected internal)` → 值类型用属性；引用类型按"属性类型是否实现 `IEnumerable`"决定 `EValueSettingMode.Appending`（集合）或 `Assignment`（单值） |

> **基元类型的集合属性不会成为元素，而且不会报错**：`AsElement` 只看**属性类型本身**（`DefaultTypeMemberAnalyzer.AsElement` 里是 `PrimitiveType.IsObasePrimitiveType(propertyInfo.PropertyType)`），`string[]` / `List<string>` / `float[]` 都不是基元类型；再看 `FindConfiguration(元素类型)`（element = `string`）也是 null，`IsTuple` 也是 false → 属性进 `hangUps` 后按"不作为元素"处理，**映射表里连列都不会有**。所以 `Photos`、`InstallmentRatios` 这类属性默认是**被静默丢弃**的，不是"推断配好了"。
>
> **这条只针对元素类型是基元类型的集合**。元素类型是**实体型**的集合或数组（`List<District>`、`District[]`）是合法的关联引用，走的是关联引用推断那条路，**不受本条影响、也不会被丢弃**——数组不是"只能当基元集合丢掉的类型"。
>
> 要存它们只有一条路：显式 `cfg.Attribute(p => p.Photos, typeof(string)).UseSerializer<string[]>(new JsonTextSerializer()).HasMaxcharNumber(1000)`——用 `typeof(string)` 声明列类型、用 `UseSerializer<T>` 给出原始类型（写法见 `advanced-configs-modeling.md` §5）。配完在映射视图里确认它以"简单属性 + 映射字段"出现。

> **`object` 类型的属性同样被静默丢弃，而且比集合属性更隐蔽**：`object` 不是 Obase 基元类型，不作为元素、也不作为关联端，反射建模既不建列也不报错。实测某类型有 `object GoodsId` / `object SkuId` / `object ShoppingCartId` 三个属性，最终映射视图里只剩 `ItemId` 与 `Amount` 两个简单属性、0 条关联引用——**没有任何一处提示**。把这些"多态外键"真的存下来，只能在建模前把它们改成具体类型（或用序列化整段存）。
>
> 若 `object` 属性被当主键，完整性检查报的是另一条：`实体X的主键Y没有对应属性.`（实测某类型的 `object BuyerId`）——此时该类型在包里**没有可用的具体类型主键**，通常只能不建模，并在交付报告里点名。


### 关联端推断（关联型上）

| 项 | 判定 |
|---|---|
| 注册 | 关联型（显式或隐式）上，属性元素类型为**已注册的实体型** → 关联端（`AssociationTypeConfiguration.CreateReferenceElement`；元素类型未注册直接抛 `ArgumentException`） |
| 配置：取值器/设值器 | `GetMethod != null` → 配取值器；`SetMethod != null` → 配设值器（**此处不校验可见性**） |
| 配置：映射 | 对端实体型的每个主键属性生成一条映射。设 `attr` = 该主键在端实体型上的**映射字段名**（默认 = 主键属性名）：<br>• 端实体型映射表 **≠** 关联型映射表：若 `attr.ToLower()` ∈ `{ "code", "id" }` → 目标字段 = `<端实体类型名><attr>`（如 `StudentId`），否则目标字段 = `attr` 原样；<br>• 两表**相同** → 目标字段 = `attr` |
| 配置：触发器 | `GetMethod.IsVirtual && !GetMethod.IsFinal && EnableLazyLoading` → 追加加载触发器 |

> 与文档的关系：文档原文表述为"如果当前端实体型的映射表与关联型的映射表不为同一张表,映射为<主键,类名+主键>,否则映射为<主键,主键>"，未点明加前缀只发生在主键字段名为 `id`/`code` 时；源码判据见上表（`DefaultTypeMemberAnalyzer.cs:307-324`）。

符合与不符合推断的对照（同一张 `StudentCourse` 关联表，端主键映射字段完全不同）：

```csharp
// ✅ 符合推断：端主键映射字段为 Id/Code（忽略大小写），且关联表与端表不同表
//    推断结果：Student.Id → StudentId，Course.Code → CourseCode，无需任何 HasMapping
var assoc = modelBuilder.Association();                  // 隐式关联：每次调用都是新建造器
assoc.AssociationEnd<Student>();
assoc.AssociationEnd<Course>();
assoc.ToTable("StudentCourse");

// ❌ 不符合推断：主键映射字段是 StuNo/StuCode → 推断只会原样沿用字段名（StuNo/StuCode）
//    想要 StudentStuNo 这类带类型前缀的字段名，必须显式配 HasMapping
var assoc2 = modelBuilder.Association();
var end = assoc2.AssociationEnd<Student>();
end.HasMapping("Id", "StudentStuNo");
end.AssociationReference(p => p.Student);                // 多个关系时必须显式配关联引用
assoc2.AssociationEnd<Course>().HasMapping("Code", "CourseCode");
assoc2.ToTable("StudentCourse");
```

显式关联型（`modelBuilder.Association<T>()`）上可用 `AssociationEnd(p => p.属性)` 形式，命名与取值器/设值器自动绑定。

---

### 6.1 关联引用：概念与配置

> 这一节先把**概念**理顺（模型层是什么），再讲**配置入口在哪**（建造层的 API）。两层的区别正是大量误判的来源：**关联引用在模型上挂在实体型上，但配置时只能从关联端发起。**

#### 6.1.1 概念（模型层，以 `Obase.Core.Odm` 源码为准）
| 概念 | 源码位置 | 含义 |
|---|---|---|
| `AssociationReference` | `Odm\AssociationReference.cs` | **关联引用**。它有三个决定性字段：`_associationType`（引用**哪个关联型**）、`_leftEnd` / `_rightEnd`（本端 / 对端，**均为内部字段，配置时不暴露**）。所以**一条关联引用的本质 = 关联型 + 自动填出的左右端**，而不是"指向某个实体" |
| `AssociationType` | `Odm\AssociationType.cs` | **关联型**。它自身也是 `ObjectType`，**显式**关联型有自己的类与属性（承载关系上的属性）；**隐式**关联型没有类，由建模器合成（如 `ImplicitAssociation_Category_Product<>1`） |
| `AssociationEnd` | `Odm\AssociationEnd.cs` | **关联端**。端是"某实体型参与这条关联"的那一侧，**端的类型永远是实体型**（见下"端泛型"），不是关联型 |
| 实体型 | `Odm\EntityType.cs` | 关联引用**挂在实体型上**（`EntityType.Elements` 里的 `AssociationReference` 元素），并且实体型的父类型 `ObjectType` 也允许承载 |

**核心命题（本项目此前反复判错的地方）：**

> **实体型对关联型的引用（无论该关联型是显式还是隐式）就是「关联引用」。**
> - 引用目标是**显式**关联型 → 这条关联引用的 `AssociationType` 就是那个显式关联型；
> - 引用目标是**另一个实体型** → 这条关联引用属于由建模器合成的**隐式**关联型。
>
> 两种情况在**模型层**是同一种东西（都是 `AssociationReference`），差别只在 `AssociationType` 指向谁。所以"实体引用显式关联型"**绝不是配不了的形态**，也谈不上"隐式关联承载不了关联型元素"——**隐式关联承载的是实体型元素，显式关联承载的是关联型元素，各归其位**。

#### 6.1.2 配置入口：为什么只能从「关联端」发起

全部入口都**不在实体型配置项上**，而在关联端配置项上（源码实测：`EntityTypeConfiguration<T>` 的公开成员里没有任何 `Reference` / `Association` 方法）：

| 关联型 | 建造器 | 端的 API | 端泛型是什么 |
|---|---|---|---|
| **显式** | `modelBuilder.Association<TAssociation>()` → `AssociationTypeConfiguration<TAssociation>` | `AssociationEnd<TResult>(Expression<Func<TAssociation, TResult>>)` —— 表达式**指向关联型自己的属性**，该属性就是端 | **`TResult` = 端实体类型**（如 `AssociationEnd(p => p.Product)`，属性类型 `Product`） |
| **显式** | 同上 | `AssociationEnd<TEnd>(string name)`：按关联型属性名取端，`TEnd` 显式给出端实体类型 | `TEnd` = 端实体类型 |
| **隐式** | `modelBuilder.Association()` → `AssociationConfiguratorBuilder` | `AssociationEnd<TEntity>()` | **`TEntity` = 端实体类型**；**每调用一次新增一个端**（`_endCount++`） |

两端都印证同一条：**`AssociationEnd` 的泛型实参永远是"端实体型"，关联型由建造器本身携带**。写 `AssociationEnd<Xxx关联型>()` 是把端当成了关联型，语义与 API 都不对。

**然后在端上配关联引用**（这一步才真正"把属性绑成关联引用"）：

```csharp
// 显式关联：端上 AssociationReference(表达式)，表达式指向【实体型自己】的导航属性
var pc = modelBuilder.Association<ProductCategory>();
var categoryEnd = pc.AssociationEnd(p => p.Category);   // 先取端（泛型实参=端实体类型 Category）
categoryEnd.HasMapping("CategoryId", "CategoryId");
categoryEnd.AssociationReference(c => c.Products);      // c 是 Category，绑 Category.Products
//                                        左右端由框架自动填（左端=本端 Category，右端推断为 Product），无需配置

// 隐式关联：端上 AssociationReference 也可按"名称 + 多重性"绑（隐式关联端多这个重载）
var association = modelBuilder.Association();
var implicitCategoryEnd = association.AssociationEnd<Category>();
implicitCategoryEnd.AssociationReference<ProductCategory>("MainProductCategory", false);
```

> **两个实测坑**：
> 1. **`HasMapping` 的返回值是基类 `AssociationEndConfiguration<TAssociation>`，不是 `AssociationEndConfiguration<TAssociation, TEntity>`**——所以 `end.HasMapping(...).AssociationReference(...)` 链式写会报 `CS1061: "AssociationEndConfiguration<TAssociation>"未包含"AssociationReference"的定义`。**必须先 `var end = ...AssociationEnd(...)` 再用 `end.AssociationReference(...)`**（同上文自关联的 `out PropertyInfo` 坑是两回事，但结论一样：端要先存变量）。
> 2. 显式端的 `AssociationReference` 只接受指向**端实体型**属性的表达式；把关联型写进泛型（`AssociationEnd<Xxx关联型>()`）或用关联型属性做表达式，都不成立。

源码依据：`Builder\AssociationEndConfiguration.cs:352,375,400`（显式端三个重载）与 `Builder\ImplicitAssociationConfigor\AssociationEndConfiguration.cs:1367,1410`（隐式端多一个带泛型参数的 `(string name, bool isMultiple)`）。端上配好后，配置项被 `entityTypeConfiguration.AddAssociationReference(...)` 挂回**实体型**——所以"模型上属于实体型、配置上从端发起"这两句话是同一件事的两面。

#### 6.1.3 推断规则（推断是"替你从端上补配置"，不是另一套模型）

`EntityTypeConfiguration.CreateReferenceElement`（`EntityTypeConfiguration.cs:308-396`）就是**自动版的 5.2**：

| 项 | 判定 |
|---|---|
| 先看显式关联 | `FindConfiguration(type)` 的运行时类型是 `AssociationTypeConfiguration<>` → 属性类型**就是关联型** → 建"显式关联引用"，`AssociationType` = 该关联型（`:319-338`） |
| 再看隐式关联 | 属性类型是**已注册实体型**（或元组且各项均为实体型）→ 端类型取 `{ 本实体型, 属性类型 }`，合成/复用隐式关联型，建"隐式关联引用"（`:344-386`） |
| 都建不出来 | 抛 `无法为{ClrType.Name}的属性{propInfo.Name}配置关联引用,请检查是否为此属性关联引用对应的关联型(如已存在相同关联端的其他引用或此属性的类型未被配置为显式关联型).`（`:390-393`） |
| 配置：取值器 | `GetMethod != null && GetMethod 是 Public` → 配取值器 |
| 配置：设值器 | `SetMethod != null && (Public \|\| internal \|\| private protected \|\| protected internal)` → 配设值器 |
| 配置：触发器 | 同关联端，`IsVirtual && !IsFinal && EnableLazyLoading` |
| 配置：左端（内部） | 在关联型的属性中，找**第一个** `PropertyType == 本属性所属类型 \|\| PropertyType.IsAssignableFrom(本属性所属类型)` 的属性，其名 → 左端 |
| 配置：右端（内部） | 由补充配置推断：仅当关联型端数 = 2、已有左端且右端为空时，取**名字 ≠ 左端**的那个端（`DefaultComplementConfigurator.cs:44-57`） |
| 配置：显式关联型 | 与关联端同类型对应配好左右端；**显式自关联**（所有端同类型）与隐式自关联都不自动配置 |

> **这两行是框架内部机制，读它是为了理解"报错为什么这么报"，不是操作指南。** 左右端由框架自动填，配置时不暴露也不需要考虑（`api-reference.md` §8.19）；看到"左端未能自动推断"之类的报错，修复方向是**关联端 / 关联型 / 实体化判定**，不是去设左右端。

**推断的两条实用限制（实测）：**

| 情形 | 结果 | 怎么做 |
|---|---|---|
| 实体上**单条**引用指向某显式关联型 | **推断成立**，`AssociationType` 即该关联型，导航保留 | 不用配，`Association<Xxx>()` 注册好即可。**绝不要 `Ignore`** |
| 实体上**第 2 条起**引用指向**同一个**显式关联型 | 抛上面那条 `ArgumentException`。判据是 `:328` 的 `if (FindProperty(type) == null)`——`_explicitAssoRefProperties` 以**关联型**为键（`EntityTypeConfiguration.cs:30`），故每种关联型只自动登记第一条 | 把没被推断的那条**从端上显式绑**（见 5.2 的隐式端写法）。见下方实测范例 |
| 集合属性写成抽象形式（`IReadOnlyList<T>` / `IEnumerable<T>` / `ICollection<T>` / `IList<T>`） | 端能推出、**关联引用建不出**，同样抛那条 `ArgumentException` | 同上：从端上显式 `AssociationReference` |
| **同一实体上两条引用的元素类型相同**（自关联，`List<T>` / `T[]` / `T` 都算） | 第 2 条抛 `已存在相同关联端标签的关联引用`，与上一条不是同一句文案 | 自关联一律手写四步（见 6.1.4）；**这不是"类型不受支持"** |

> **实测范例（`Category` 上两条引用都指向显式关联型 `ProductCategory`）**
>
> ```csharp
> //领域：Category { List<ProductCategory> Products; ProductCategory MainProductCategory; }
> var productCategory = modelBuilder.Association<ProductCategory>();
> productCategory.AssociationEnd(p => p.Product).HasMapping("ProductId", "ProductId");
> productCategory.AssociationEnd(p => p.Category).HasMapping("CategoryId", "CategoryId");
> productCategory.ToTable(nameof(ProductCategory));
>
> //推断只认一条；另一条从隐式关联的端上显式绑（端泛型是实体型 Category）
> var association = modelBuilder.Association();
> var productEnd = association.AssociationEnd<Product>();
> productEnd.HasMapping("ProductId", "ProductId");
> var categoryEnd = association.AssociationEnd<Category>();
> categoryEnd.HasMapping("CategoryId", "CategoryId");
> categoryEnd.AssociationReference<ProductCategory>("MainProductCategory", false);
> association.ToTable(nameof(ProductCategory));
> ```
> `Build()` 通过；**与属性声明顺序无关**（单值在前 / 集合在前两种都验过），两条导航都保留。N 条指向同一关联型时，推断认 1 条、其余 N-1 条各建一条关联并在端上绑。
>
> **实测得到的两条细节（照抄时容易踩）**：
> 1. **手绑（端上 `AssociationReference`）优先于推断。** 上面这段里，若把 `categoryEnd.AssociationReference<ProductCategory>("MainProductCategory", false)` 写在前、推断后跑，则结果反过来：`MainProductCategory → ProductCategory`（手绑生效），`Products → ImplicitAssociation_Category_Product<>1`（推断给剩下的那条建了隐式关联）。两种写法的**导航都在**，差别只是哪一条落在显式关联型上。**要让某条引用明确指向显式关联型，就把那一条用端上的 `AssociationReference` 绑死。**
> 2. 除了给"第 2 条"补绑，也可以在**关联端上把每条引用都显式绑一遍**（`pc.AssociationEnd(p => p.Category).AssociationReference(c => c.Products)` 写法见 6.1.2），这样完全不依赖推断顺序，最不容易出错。实测两种写法都能通过 `Build()`。

---

#### 6.1.4 自关联的完整写法（集合端 `List<T>` / `T[]` / 抽象集合一视同仁）

> **能自动建立隐式关联属性的前提：属性的类型本身"能推断出关联引用"。** 具体形态只有三种：`T`、`List<T>`、`T[]`。当属性类型是**集合的抽象形式**时——`IReadOnlyList<T>`、`IEnumerable<T>`、`ICollection<T>`、`IList<T>`——推断就**建不出关联引用**：反射建模按 `GetInterface("IEnumerable") != null` 判出"多重"、元素类型也取得到 `T`（`Utils.GetIsMultiple`：先判多重，再按 `IsArray ? GetElementType() : GenericTypeArguments[0]` 取元素类型，`Utils.cs:181-203`），所以关联**端**能推出来；但回到**关联引用**这一步找关联型时，属性类型不是已注册的结构化类型，于是 `EntityTypeConfiguration.CreateReferenceElement` 抛：
>
> ```
> 无法为{类型}的属性{属性名}配置关联引用,请检查是否为此属性关联引用对应的关联型(如已存在相同关联端的其他引用或此属性的类型未被配置为显式关联型). (Parameter '{属性名}')
> ```
>
> **另一种报错长相（自关联的第 2 条引用）：** 同一实体上两条引用的**元素类型相同**时（`Superior` 与 `Subordinates` 都是 `District`，`Subordinates` 写成 `List<District>`、`District[]` 还是抽象集合都一样），推断给两条属性算出的是**同一个端标签**（`AssociationConfiguratorBuilder.GenerateEndsTag(endTypes)`，`EntityTypeConfiguration.cs:377`），第一条登记进 `_implicitAssoRefProperties`，第二条命中 `FindProperty(endTags) != null`，直接抛：
>
> ```
> 无法为{类型}的属性{属性名}配置关联引用,已存在相同关联端标签的关联引用. (Parameter '{属性名}')
> ```
>
> （`EntityTypeConfiguration.cs:397-401`）**这条报错不代表"数组/集合类型不受支持"**，它和上面那条一样，只说明"自关联没手写"。`T[]` 与 `List<T>` 在反射建模里走的是同一套分支（`Utils.cs:181-203`：`IsArray ? GetElementType() : GenericTypeArguments[0]`），数组是**受支持**的关联引用形态，写法与 `List<T>` 一字不差。
>
> **正解：自关联一律手写。** 只要一个类型引用了它自己，就显式建一条自关联，并用 `AssociationReference` 把两个端分别绑到两条引用属性上——**不要指望推断**，抽象集合（`IReadOnlyList<T>` 等）只是其中"不手写就必然失败"的情形之一：
>
> ```csharp
> var districtEntityConfiguration = modelBuilder.Entity<District>();
> districtEntityConfiguration.HasKeyAttribute(p => p.Code).HasKeyIsSelfIncreased(false);
> districtEntityConfiguration.ToTable(nameof(District));
>
> //Superior 指向上级，Subordinates 是下级集合（IReadOnlyList<District>）
> var superiorAssociation = modelBuilder.Association();
> var superiorEnd = superiorAssociation.AssociationEnd<District>();
> superiorEnd.HasMapping("Code", "Code");               //上级：本表 Code 列指向自身的 Code
> superiorEnd.AssociationReference(p => p.Superior);
> var subordinatesEnd = superiorAssociation.AssociationEnd<District>();
> subordinatesEnd.HasMapping("Code", "SuperiorCode");   //下级：本表 SuperiorCode 列
> subordinatesEnd.AssociationReference(p => p.Subordinates);
> superiorAssociation.ToTable(nameof(District));
> ```
>
> 这样建出来的是一条**自关联型**（`ImplicitAssociation_District_District`，两个端类型相同，靠绑定到的属性区分左/右）。实测 `OdmValidator` 返回 `IsValid = true`，`District` 的两个关联引用都指向同一个关联型、映射表都是 `District`。**把 `Subordinates` 换成 `District[] Subordinates`，这段配置一个字都不用改**：实测同样 `IsValid = true`，2 条关联引用、`SuperiorCode` 列照旧，与 `List<District>` 版本逐项一致。
>
> **四条容易踩空的地方**（实测）：
>
> 1. **`AssociationReference` 必须写，且必须分别绑到两条引用上。** 只写 `HasMapping`、不加 `AssociationReference` 时，同一个自关联里的两个端会**重复绑定同一条引用**（该属性的关联引用被后一次绑定覆盖），`Subordinates` 反而落空，仍抛 `无法为...配置关联引用`；
> 2. **`AssociationReference` 不能串在 `HasMapping` 的长链上**（`end.HasMapping(...).AssociationReference(p => p.X)`）——该重载的形参是 `out PropertyInfo`，lambda 传不进去，编译报 `CS1503: 参数 1: 无法从"lambda 表达式"转换为"out System.Reflection.PropertyInfo"`。要先把端存进变量，再分两行调用；
> 3. **端顺序决定列名归属**："本表主键列"那个端绑单值引用、"本表外键列"（这里是 `SuperiorCode`）那个端绑集合引用，配反了语义就反了；
> 4. **普通自关联（两条引用都是 `List<T>` / `T[]` / `T`，例如 `Category.Parent` + `List<Category> Children`）同样是必写项**，不是"能推断就省掉"——两个端类型相同，哪个端配哪个角色全靠配置顺序与 `AssociationReference` 的绑定，而 `Category` 还会被 `CategoryAttribute` 的 `HasMapping("CategoryId", …)` 占用，推断必错；
> 5. **只有一个方向的自引用（只有 `Parent`、没有子集合）也要手写，第二个端不绑 `AssociationReference`。** 推断会建出一个"两端同名、且没有映射表"的隐式关联，完整性检查**一次报五条**：`关联引用Parent的左端未能自动推断` / `...左端无法与关联端的名字相匹配` / `...右端无法与关联端的名字相匹配` / `...左端和右端不能相同` / `ImplicitAssociation_X_X<>N未配置映射表`。正解是照上面四步建两个端，**只给第一个端 `AssociationReference(p => p.Parent)`**，第二个端只写 `HasMapping("Code", "ParentCode")`（实测一次通过，`Parent` 导航保留）。
>
> **什么时候才轮到 `Ignore`**：属性指向的端根本不是能绑的关联型——接口（`IBuyer`）、结构体（`Sku` 等），或者该类型只有一条可绑定引用、构不成"主键列端 + 外键列端"。此时在交付报告的忽略项清单里写明是哪两条、为什么只能忽略（格式见 `delivery-report.md`「交付时要报告什么」③-ter）。**现有实测中还没有出现过"是自关联却手写不出来"的类型**（`District` / `Category` / `DisplayCategory` / `Permission` 四个全部手写成功），所以不要轻易把这个理由用掉。
>
> **自关联是必写项，不是候选方案**：实测第一次遇到这个异常时用"忽略两条引用"绕过，模型能过校验，但对象导航没了；改成手写自关联后一样能过校验、导航也保住了。**哪怕是 `List<T>` / `T[]` 这种看起来能推断的形态（`Category.Parent` + `List<Category> Children`）也要手写**——两个端类型相同，哪个端配哪个角色只能靠配置顺序与 `AssociationReference` 决定，推断没有依据。这条经验来自多个自关联类型（含 `Parent` + `IReadOnlyList<T>`、`Parent` + `T[]` 这两种同型写法）；同一段写法在完全同型的类型上一次通过（`Parent`→`Code`、`Children`→`ParentCode`）。**曾经以为它"绑不明白只能忽略"，是误判**——自关联这条路上真正卡住的是写法（漏 `AssociationReference`、链式调用报 `CS1503`），不是类型本身。

## 7. 建模流程 14 步

`ModelBuilder.Build()`（源码 `Builder\ModelBuilder.cs:253-443`）按序执行；⚠ 标记该步会抛异常。

1. **处理忽略对象**：遍历 `_ignoredTypes`，从 `TypeConfigs` 中移除同名已注册类型（`Build` 开头，`ModelBuilder.cs:260`）。
2. **处理序列化模型**：遍历 `SerializationTypes` 逐个 `Create()` 并加入 `SerializationModel`；随后立即做 **SODM 完整性检查**，不通过则抛 `IntegrityCheckFailException(errDict, "[SODM]")` ⚠（`ModelBuilder.cs:263-281`）。
3. **生成建模管道**：用忽略列表构造默认类型解析器，串联默认类型解析器/类型成员解析器/补充配置解析器，并检查四类管道节点是否有重复注册 ⚠（重复则 `ArgumentException: 不能在管道中多次注册{节点全名}`，`ModelBuilder.cs:560-562`）。
4. **创建隐式关联配置器**：遍历所有类型配置，在实体型上做隐式关联配置推断；跳过被忽略属性、继承属性；按端类型标签查已配置的隐式关联型，不存在则新建（`EntityTypeConfiguration.CreateImplicitAssociationConfiguration`）。
5. **生成隐式关联**：遍历所有隐式关联建造器 `Build()`；端数 < 2 抛 ⚠ `ArgumentException: 隐式关联端的数量不能少于2...`（`AssociationConfiguratorBuilder.cs:158/193`）；端类型未注册或非实体型抛 ⚠ `{endType}类型还未注册,不能参与构建隐式关联.` / `{endType}类型不是实体型,不能参与构建隐式关联.`（`:114/:116`）；随后把配置加入 `TypeConfigs` 并回填各端的关联型。
6. **排序**：实体型配置排在关联型配置之前；继承链中父类配置排在子类配置之前（`CreateStructuralTypeComparison`）。
7. **创建结构化类型配置**：跑类型解析管道 → 推断无参构造器/表名/主键/自增 → 创建结构化类型并加入模型。⚠ 无合格无参构造且未显式配置构造器：`ArgumentException: 无法获取{FullName}的public或protect internal且无参的构造函数,请为其配置构造函数.`（`EntityTypeConfiguration.cs:261`、`AssociationTypeConfiguration.cs:264`）；⚠ 基类未注册：`无法找到{子类}所声明的基类{基类},需要先注册基类.`；⚠ `HasKeyAttribute` 传入不存在的属性：`{类名}内找不到属性{名},无法配置标识属性.`。
8. **创建类型元素配置**：跑类型成员解析管道 → 基元类型属性推断为属性（配取值器、设值器、映射字段）、已注册实体型/显式关联型属性推断为引用元素（配取值器、设值器）→ 创建元素并挂到所属结构化类型上。
9. **处理继承关系**：建立"父类 ↔ 当前类"字典，检查当前类继承链上的类型判别字段是否与自身一致。⚠ 配置冲突：`HasConcreteTypeDiscriminator` 在子类上配了与基类不同的字段名 → `ArgumentException: 类型判别字段名称冲突,...`（`StructuralTypeConfiguration.cs:1232-1234`）。
10. **处理代理类型**：跑代理类型解析管道；为启用延迟加载、未定义外键属性、未定义类型判别属性的类定义代理类型。⚠ 需代理时构造新实例构造器失败 → `InvalidOperationException: 建模错误:{类型}没有配置正确的新对象构造函数`（`ModelBuilder.cs:613`）。
11. **处理具体类型判别器**：为继承关系中的父类设置判别器，并生成抽象构造器作为父类构造器、原构造器存入基类型构造器。⚠ `HasConcreteTypeSign(null)` / 值类型不是 `string,short,int,long` / 未先在基类配 `HasConcreteTypeDiscriminator` → `ArgumentException`（`StructuralTypeConfiguration.cs:1246-1258`）。
12. **处理补充配置**：跑补充配置解析器；补关联引用右端；为继承关系中的父类增加用于查询子类的虚拟属性与自身类型判别虚拟属性（未定义判别字段时补 `obase_gen_ct`）。
13. **处理完整性检查**：`_integrityCheck == true` 时遍历所有结构化类型执行 `IntegrityCheck`，错误字典非空则 ⚠ 抛 `IntegrityCheckFailException(errDict, "[ODM]")`（`ModelBuilder.cs:413-421`）。
14. **处理结构映射**：若 `Build(executor)` 传入了结构映射执行器则执行映射；此外为无 `HeterogStorageExtension` 的类型补默认存储标记。

## 8. 完整性检查与错误速查

- 失败异常：`IntegrityCheckFailException`（`Odm\IntegrityCheckFailException.cs`），携带 `Dictionary<string, List<string>> ErrorMessageDictionary`。该字典**键 = 类型名、值 = 该类型的错误消息列表**（同类型的多条消息合并）。
- 构造函数 `IntegrityCheckFailException(errDict, messagePrefix = null)`：传 `IntegrityCheckFailException.OdmMessagePrefix`（`"[ODM]"`）或 `SodmMessagePrefix`（`"[SODM]"`）时会给**每条消息加前缀**，用于区分 ODM / 序列化模型来源；不传则原样保存。
- `ToString()` 固定返回：`完整性检查未通过,请参考ErrorMessageDictionary内容修改模型配置或者关闭完整性检查.`
- 键名格式：
  - 实体型 / 显式关联型：`ClrType.FullName`（无 CLR 类型时回退为模型内的 `Name`）。
  - 隐式关联型：动态生成类型的全名 = `ImplicitAssociation` + `_` + 各端**实体类型名**（按 `EntityType.FullName` 排序后拼接）+ `<>` + 定义序号，例如 `ImplicitAssociation_Grade_Student<>1`（`AssociationConfiguratorBuilder.cs:201-207` + `ImplicitAssociationManager.cs:94`）。
- 关闭检查：`modelBuilder.HasIntegrityCheck(false)`（`ModelBuilder.cs:718`）。仅在你确认配置无错、只是与检查相悖时使用。

> 下表按官方文档《Obase的对象数据模型完整性检查与错误速查》的速查表整理，并逐条补上了源码里的**触发条件**与**修复动作**（官方速查表只给措辞与建议）。
> 表中"错误信息"列是**源码的实际文案**，与官方速查表中的占位符写法略有差异（例如类型名实际是 `_clrType` 即完全限定名，文档里统一写作 `XXX`）。
> 「隐式关联端必须复用返回值」的说明插在表格下方——那条报错与表内最后一行同因，但表格中间不能夹正文。

| 错误信息 | 触发条件（源码判据） | 修复动作 |
|---|---|---|
| XXX未配置有效的构造函数. | `ObjectType.Constructor == null`（`ObjectType.cs:203`） | 优先用 `HasConstructor(ConstructorInfo)`（推荐）；`HasConstructor(Func<TStructural>)` / `HasConstructor<T...>(...)` 等委托重载**不推荐** |
| 无法获取XXX的public或protect internal且无参的构造函数,请为其配置构造函数. | **建造期直接抛 `ArgumentException`**（不是完整性检查）：该类型**一个无参构造函数都没有**（`EntityTypeConfiguration.cs:261`、`AssociationTypeConfiguration.cs:264`）。推断**只认无参**，所以类里只有带参构造（典型是"仅用于反持久化"的那个）时必然报这个错。纯 `protected T()` **不属于**此列——源码会先把"首个无参构造"暂存下来，`IsFamily` 不在后续替换候选里，因此它会被保留选中（实测通过）；只是它属实现细节，建议仍显式钉住 | 用 `HasConstructor(ConstructorInfo)` 指定该带参构造，并把参数逐个 `Map` 到对应成员后 `End()`；例如 `cfg.HasConstructor(Ctors.Get<X>(typeof(long))).Map(p => p.XxxId).End();`（`Ctors.Get` 内部已带 `BindingFlags.Instance \| BindingFlags.Public \| BindingFlags.NonPublic`，**不要**在配置里手写 `GetConstructor`，容易漏标志取回 `null`；`protected` 不带 internal 也属于非 public）。只有纯 `protected` 无参构造时，补 `HasConstructor(Ctors.Get<X>()).End()` 即可（0 参数，不用 `Map`）。**不要改用 `HasConstructor(Func<TStructural>)` / `HasConstructor(IInstanceConstructor)` 等委托重载绕过** |
| 传入的XXX构造函数为空. | `HasConstructor((ConstructorInfo)null)`（`StructuralTypeConfiguration.cs:1189,1207`）——用 `GetConstructor(...)` 取构造函数时**没有传对查找标志**（非 public 构造必须带 `BindingFlags.NonPublic`）或参数类型不匹配，取回 `null` | 核对 `Ctors.Get<T>` / `GetConstructor` 的标志与参数类型表；取到 `null` 说明找错了构造。**不要用委托重载"绕过"这条报错**——那只是把问题藏起来了 |
| XXX未配置映射表. | `string.IsNullOrEmpty(_targetTable)`（`ObjectType.cs:206`）；注意 `TargetTable` 会沿"主维"上溯父类，仍为空才算失败 | 调用 `ToTable("表名")` |
| XXX没有配置具体类型判别标志. | ① `DerivingFrom != null && ConcreteTypeSign == null`；② `DerivedTypes.Count > 0 && ConcreteTypeSign == null`（`ObjectType.cs:209-212`） | 基类调用 `HasConcreteTypeDiscriminator("字段名")`，各级调用 `HasConcreteTypeSign(值)` |
| XXX映射表与父类不一致 | `DerivingFrom is ObjectType && derivingObjectType.TargetTable != TargetTable`（`ObjectType.cs:214-217`） | 子类 `ToTable(...)` 与父类保持一致 |
| XXX具体类型判别标志配置中自己和自己的子类中存在重复的具体类型判别标志值. | 自身 + 全部派生类型的 `ConcreteTypeSign.Item2` 去重后数量变少（`ObjectType.cs:219-226`） | 修改 `HasConcreteTypeSign(值)` 使各类型取值唯一 |
| XXX构造器参数个数与父类参数个数不一致. | `Utils.GetConstructorParameterCount(子) != GetConstructorParameterCount(父)`；`AbstractConstructor` 的最后一个参数（类型判别参数）不计入（`ObjectType.cs:237-248`） | 在子类内用与父类参数一致的构造函数，并配置为构造器 |
| XXX构造器参数第X个参数类型与父类参数类型不一致. | **仅当参数个数一致时**才逐个比较 `_constructor.Parameters[i].GetType()`（= 该参数**绑定元素**的 CLR 类型）与父类同序参数（`ObjectType.cs:250-260`） | 使第 i 个参数绑定的元素类型与父类一致（用 `HasConstructor(ConstructorInfo)` 取得构造器后用 `Map(...)` / `MapDefault()` 绑定元素；含泛型 `HasConstructor<T1,...>` 在内的委托重载不推荐） |
| XXX没有设值器. | 属性 `ValueSetter == null`，且当前构造器与继承链顶层构造器都未把该属性作为构造参数（`ObjectType.cs:267-271`） | 给属性加 `set`，或 `HasValueSetter(...)`，或把该属性映射为构造参数 |
| XXX没有取值器. | 属性 `ValueGetter == null`（`ObjectType.cs:273-274`） | 给属性加 `get`，或 `HasValueGetter(...)` |
| XXX启用了延迟加载,但没有将其声明为virtual的. | 引用元素 `EnableLazyLoading == true`，且 `ClrType.GetProperty(Name).GetMethod` 存在但 `!IsVirtual`（`ObjectType.cs:284-286`） | 把该属性声明为 `virtual`，或对该元素 `SetEnableLazyLoading(false)`（`IReferenceElementConfigurator`） |
| XXX的键属性未设置. | 实体 `KeyAttributes` 为空，且基类（`DerivingFrom is EntityType`）也没能提供主键（`EntityType.cs:231-238`） | `HasKeyAttribute(p => p.XXX)` 或 `HasKeyAttribute("XXX")` |
| XXX的键属性是联合主键,不能是自增的. | `KeyIsSelfIncreased && 主键数 > 1`（`EntityType.cs:242-244`） | 调用 `HasKeyIsSelfIncreased(false)`，或只保留一个主键 |
| XXX是自增的但不是short,int,long类型. | `KeyIsSelfIncreased` 且主键 `DataType` 不在 `{short,int,long,ushort,uint,ulong}`（`EntityType.cs:253-257`） | 换主键类型，或 `HasKeyIsSelfIncreased(false)` |
| XXX的左端和右端不能相同. | 关联引用 `LeftEnd == RightEnd`（`EntityType.cs:291-292`）。两个内部字段被填成了同一个端名 | **不要去找 `HasLeftEnd` / `HasRightEnd`**（内部字段，配置面没有入口，见 `api-reference.md` §8.19）。从配置层面改：把同一个关联引用配了两次 → 只留一次；或显式用 `AssociationEnd(p => p.X)` 把第二个端建出来，让左右端各自落到不同的端上 |
| XXX关联表不能是自身的映射. | 该引用是多重引用（属性为集合）、关联型端类型去重后 > 1（非自关联）、且 `AssociationType.TargetTable == 实体型.TargetTable`（`EntityType.cs:294-307`） | 给该关联型 `ToTable("独立表名")`，或改为一对多存于对端表 |
| XXX内应只有关联端. | 隐式关联型（`Visible == false`）内存在属性元素且该属性不是"外键缺失补全"生成的（`AssociationType.cs:297-302`） | 不要为隐式关联型配置普通属性（不要把 `Visible` 手动设为 `false`） |
| XXX的关联端没有映射. | `end.Mappings == null \|\| Count == 0`（`AssociationType.cs:319-320`） | `AssociationEnd(...).HasMapping("主键名", "字段名")` |
| XXX的关联端{端名}(端类型{E})的标识属性{K}应有且仅有1个映射,实际有{N}个. | 端实体型的每个主键属性在 `end.Mappings` 中的条数 `!= 1`（`AssociationType.cs:336-344`）。**"某个端的映射全为 0"的典型原因是把多次 `HasMapping` 连写在了两次 `AssociationEnd<T>()` 上**——隐式关联的 `AssociationEnd<T>()` 每次都新增一个端，第二个端的映射全落到第一个端上，于是第二个端一个映射都没有 | 把端配置存进变量再复用：`var e = cfg.AssociationEnd<X>(); e.HasMapping(...); e.HasMapping(...);`。见下文「隐式关联端必须复用返回值」 |

#### 隐式关联端必须复用返回值（多端场景）

`AssociationEnd<T>()` 是**新增一个端**，不是"取回已有的端"。因此**当某个端类型在同一关联里出现多次、或端类型本身有多个主键时**，只要连着写两遍 `AssociationEnd<X>()`，第二次调用就会新建一个端，紧随其后的 `HasMapping` 全部落到新端上，**第一个端一条映射都没有**：

```csharp
//【错】Detail 被建成两个端：End1 无映射、End2 有 3 条
cfg.AssociationEnd<Detail>().HasMapping("ClientId", "ClientId");
cfg.AssociationEnd<Detail>().HasMapping("SignupId", "SignupId");
cfg.AssociationEnd<Detail>().HasMapping("GoodsId", "GoodsId");

//【对】一个端，3 条映射
var itemEnd = cfg.AssociationEnd<Detail>();
itemEnd.HasMapping("ClientId", "ClientId");
itemEnd.HasMapping("SignupId", "SignupId");
itemEnd.HasMapping("GoodsId", "GoodsId");
```

同样的道理适用于**自关联**：两个 `AssociationEnd<同类型>()` 本来就是两个端，必须分别存变量并各自 `AssociationReference`，否则会互相覆盖——见 `worked-examples.md` 范例九。

#### 不连数据库校验配置：`OdmValidator` —— 先确认"校验真的跑到了"

`OdmValidator.Validate()` 返回 `IsValid == false` 时会带上完整错误清单；**返回 `true` 也不代表配置没问题，只代表在这一版 DLL 上跑过了完整性检查**。两个前置条件必须成立：

1. **跑的是最新编译产物**——改完配置没重新编译、或用 `dotnet run --no-build`，跑的是上一版 DLL。用 `dotnet build -t:Rebuild` 再跑。
2. **输出真的读到了**——命令行里 `dotnet build 2>&1 | Select-String error` 的退出码来自管道最后一段，失败会被吞掉；`Select-Object -First N` 会让程序提前被杀；中文成功信息用英文 `error` grep 永远 0 命中。**判定通过的唯一依据是落盘日志里的 `IsValid = True`**。逐条对照见 `post-generation-checklist.md` C2.1 / C2.2。

#### 判 `IsValid` 之前，先把模型视图读一遍

`IsValid == true` 之后，`Message` 里是一份完整的映射视图（实体型 → 映射表 → 主键 → 属性 → 关联引用 → 关联端映射）。**它比"没有报错"信息量大得多**，交付前的最后一道人工核对就看它：

- 实体型数量是否等于你打算配的个数（少了说明某个类型被推断成了别的类别，或压根没注册）；
- 每个实体型的映射表是否是你想要的名字（错成类型别名、错成 `ImplicitAssociation_...` 都是常见问题）；
- 关联引用条数是否对得上（自关联应出现两条、各指向同一个关联型）；
- **关联型自己的属性有没有出现**：6.5.5 起会打印（`关联型X共有N个属性.`），但**只对"被某个实体的关联引用导航到"的关联型生效**——视图是顺着关联引用遍历的，没被导航到的关联型整条不出现。核对关联型那张表时留意这一点，必要时改用模型探针。

实测：`MyDomain.Infrastructure` 的五个包最终是 **24 个实体型 / 34 条关联引用**；这个数字是把模型视图数出来核对的，不是估的。

#### 快速自检：改动后照这个顺序跑一遍

```powershell
$proj = '<校验工程目录>'
Set-Location $proj
dotnet build -t:Rebuild -v q --nologo 2>&1 | Out-File build.log -Encoding UTF8
"BUILD EXIT=$LASTEXITCODE"
dotnet run --no-build 2>&1 | Out-File run.log -Encoding UTF8
"RUN EXIT=$LASTEXITCODE"
Get-Content run.log -TotalCount 2        # IsValid = True / 实体型数量
```

看到 `IsValid = True` 再往下走；看到 `IsValid = False` 就按上面的错误表逐条修，**每轮只前进一步**是正常现象（建造期异常每次只报一条）。

---

## 9. 基元类型与默认数据库列类型

.NET 侧算 Obase 基元类型的类型（`PrimitiveType.IsObasePrimitiveType`，先拆 `Nullable<>` 包装再判）：**语言内置基元类型**（`Type.IsPrimitive`：`bool/byte/sbyte/char/short/ushort/int/uint/long/ulong/float/double/IntPtr/UIntPtr`）**+ 以上各类型的 `Nullable<>` 包装 + `string` + `decimal` + `DateTime` + `TimeSpan` + `Guid` + 枚举**（各自及 `decimal`/`DateTime`/`TimeSpan`/`Guid` 的 `Nullable<>` 包装同理）。基元类型作为属性或反持久化构造参数且数据库类型为默认映射时无需额外配置。

| Obase基元类型 | MySql数据类型 | Sqlite数据类型 | SqlServer数据类型 | PostgreSQL数据类型 |
|:-------------|:----------------------|:-----------|:--------------|:-----------------|
| bool | tinyint,int | INTEGER | tinyint,int | boolean |
| byte/sbyte | tinyint,int | INTEGER | tinyint,int | smallint,integer |
| char | char,varchar | TEXT | char | char,varchar |
| DateTime | datetime,date | TEXT | datetime | timestamp |
| decimal | decimal | REAL(可能有损) | decimal | decimal |
| double | double,decimal | REAL | real | double precision |
| Enum | tinyint,int | INTEGER | tinyint,int | smallint,integer |
| float | float,decimal | REAL | float | real |
| guid | varchar,text,longtext | TEXT | nvarchar | varchar,text |
| int/uint | int,bigint | INTEGER | int,bigint | integer,bigint |
| long/ulong | bigint | INTEGER | bigint | bigint |
| short/ushort | smallint,int | INTEGER | smallint,int | smallint,integer |
| String | varchar,text,longtext | TEXT | nvarchar | varchar,text |
| TimeSpan | time | TEXT | time | time |

## 10. 从源码补充的检查项

`StructuralType.cs` 只声明 `public abstract void IntegrityCheck(...)`（`:554`），其内部类的实现为空（`:889-892`）；`ComplexType.cs:37-40` 明确"复杂类型没有完整性检查"；`TypeView.cs:546-549` 为空。因此下面的检查项全部来自 `ObjectType.cs` / `EntityType.cs` / `AssociationType.cs`，**都是错误速查表里没有、只能从源码读出的错误信息**（原文照抄，源码工作区版本）。

| # | 错误信息（源码原文） | 触发条件 | 修复动作 | 源码位置 |
|---|---|---|---|---|
| 1 | `{_clrType}存在派生类型,作为基类型却没有配置具体类型判别标志.` | 该类型有派生类型但自身 `ConcreteTypeSign == null` | 基类 `HasConcreteTypeDiscriminator("字段名")` + `HasConcreteTypeSign(值)` | `ObjectType.cs:211-212` |
| 2 | `{_clrType}的构造函数使用的类型判别字段名与配置的具体类型判别标志不一致,前者为{X},后者为{Y}.` | `Constructor is AbstractConstructor && abstractConstructor.TypeAttributeName != ConcreteTypeSign.Item1` | 使 `HasConcreteTypeDiscriminator` 的字段名与该判别字段一致 | `ObjectType.cs:228-231` |
| 3 | `{_clrType}的属性{名称}没有设值器,且没有在构造函数中使用.` | 属性 `ValueSetter == null` 且该属性既不在本类型构造器参数中、也不在继承链顶层构造器参数中（文档"XXX没有设值器"未含"未用于构造函数"这一条件与具体属性名） | 加 `set` / `HasValueSetter(...)`，或把该属性 `Map` 到构造参数 | `ObjectType.cs:267-271` |
| 4 | `实体{Name}的键属性{名称}没有设值器,且没有在构造函数中使用.` | 主键属性 `ValueSetter == null` 且未用作构造参数 | 同上（针对主键属性） | `EntityType.cs:249-251` |
| 5 | `实体{Name}的键属性{名称}没有取值器.` | 主键属性 `ValueGetter == null` | 加 `get` / `HasValueGetter(...)` | `EntityType.cs:260-261` |
| 5a | `实体{Name}的键属性{名称}没有设值器,且没有在构造函数中使用.`（主键**只有 `get`** 时命中） | 主键属性 `ValueSetter == null` 且未用作构造参数。**只读自动属性/表达式体属性**（`public long Number { get; }`、`public long Number => _number;`）在反射里只有 getter，因此主键**必须**通过"用作构造参数"来满足这一条 | 把主键 `Map` 到反持久化构造函数的参数（配合 `HasConstructor(ConstructorInfo)`），或给主键加 setter。**只加 getter 不够** | `EntityType.cs:249-251` |
| 6 | `{ClrType}的关联引用{名称}的左端未能自动推断,请手动配置此关联引用的左端.` | 关联引用 `string.IsNullOrEmpty(LeftEnd)`（多因自关联、多条关系或关联型属性名与端类型不匹配导致）。**左端是框架内部字段，由 `AssociationReference` 自动设为本端名** | **报错里的"手动配置左端"不要照做**——没有这个入口，也不需要（`api-reference.md` §8.19）。按顺序处理：① **先判 X 是否必须实体化**：引用方**不是 X 的端** → 按 §1.2 ④-bis 改判实体型（联合主键），改判后这条引用会**正常推断**；② 若 X 合法地是关联型（引用方就是它的端），则检查**关联端**配全没有、端名与属性名是否一致、该端有没有绑 `AssociationReference`（绑上后左端恒非空）；③ 若都不成立 → 说明判定方向错了，**不要用 `Ignore` 收场** | `EntityType.cs:268-270` |
| 7 | `{ClrType}的关联引用{名称}的左端{左端名}无法与关联端的名字相匹配,请检查关联端的名称和左端名称是否一致.` | 关联型的关联端中不存在名字等于 `LeftEnd` 的端（`LeftEnd` 由 `AssociationReference` 自动设为本端名，值就是**绑定它的那个关联端的名字**） | **改关联端，不改左端**：核对 `AssociationReference` 是绑在哪个端上的、该端名（来自 `AssociationEnd(p => p.属性)` 的属性名）在关联型上是否真有一个同名端。必要时把关联端改用 `AssociationEnd(p => p.属性)` 形式重建 | `EntityType.cs:272-274` |
| 8 | `{ClrType}的关联引用{名称}的右端{右端名}无法与关联端的名字相匹配,请检查关联端的名称和右端名称是否一致.` | 关联型的关联端中不存在名字等于 `RightEnd` 的端，且关联型 `Visible == false`（隐式关联）；右端名由 Obase 依据关联端与多重性**自动推断** | **改关联端，不改右端**（`HasRightEnd` 同样没有公共写法）：核对隐式关联的两个端是否都配全、端类型是否与导航属性的元素类型一致。显式关联型不查此项 | `EntityType.cs:277-280` |
| 9 | `{ClrType}的关联引用{名称}没有取值器.` | 关联引用 `ValueGetter == null` | 加 `get` / `HasValueGetter(...)` | `EntityType.cs:282-284` |
| 10 | `{ClrType}的关联引用{名称}没有设值器.` | 关联引用 `ValueSetter == null` | 加 `set` / `HasValueSetter(...)` | `EntityType.cs:286-288` |
| 11 | `{ClrType}的主键{键名}没有对应属性.` | `KeyAttributes` 中的名字在类型属性集合中找不到对应属性（如手动配了不存在的键名，或键名大小写不一致） | 用真实属性名重新 `HasKeyAttribute(...)` | `EntityType.cs:317-321` |
| 12 | `关联型{Name}内没有关联端.` | `AssociationEnds == null \|\| Count == 0`（多因手动 `Association<T>()` 后未配端） | 至少调用两次 `AssociationEnd(...)` | `AssociationType.cs:305-307` |
| 13 | `关联型{Name}的关联端少于2个,无法构成关联.` | `AssociationEnds.Count == 1` | 补第二个关联端（一个关系至少两个实体参与） | `AssociationType.cs:309-310` |
| 14 | `关联型{Name}的类型{ClrType}上找不到与关联端{端名}同名的属性.` | `ClrType.GetProperty(end.Name) == null`（端名来自反射的访问器名或手动指定名） | 用 `AssociationEnd(p => p.属性)` 形式配置，或使 `AssociationEnd("名", 类型)` 的名称与类型上的属性名一致 | `AssociationType.cs:315-317` |
| 15 | `关联型{Name}的关联端{端名}内有重复的映射.` | `end.Mappings.GroupBy(p => p.KeyAttribute).Count() != end.Mappings.Count`（同一主键属性被映射两次） | 每个主键属性只保留一条 `HasMapping` | `AssociationType.cs:325-329` |
| 16 | `{ClrType}的关联端{端名}没有取值器.` | 关联端 `ValueGetter == null` | 给关联型上该属性加 `get` / `HasValueGetter(...)` | `AssociationType.cs:348-350` |
| 17 | `{ClrType}的关联端{端名}没有设值器.` | 关联端 `ValueSetter == null` | 给关联型上该属性加 `set` / `HasValueSetter(...)` | `AssociationType.cs:352-354` |
| 18 | `{端类型}未在模型中注册.` | 关联端配置 `AssociationEndConfiguration.CreateReally` 找不到端实体型（`Ignore<T>()` 把它移除、或该类型根本没注册） | 用 `Entity<T>()` / `Association<T>()` / `Complex<T>()` 注册该端类型，或改用别的类型作端；**注意 `Ignore` 发生在 `Build()` 第一步，会把已注册的同名类型一并移除，因此"先 `Entity<T>()` 再 `Ignore<T>()`"同样报这个错** | `Builder\AssociationEndConfiguration.cs:161` |
| 18b | `{端类型}类型还未注册,不能参与构建隐式关联.` | **注册顺序问题（隐式关联专用）**：`modelBuilder.Association().AssociationEnd<T>()` **在调用那一刻**就查注册表，此时 `T` 尚未 `Entity<T>()`。与 18 不同：这条在**配置代码执行到 `AssociationEnd<T>()` 那一行**就抛，不是等 `Build()`；显式关联型（`Association<TAssociation>()`）的端**不受此限**（实测两端未注册也能通过） | **把端实体的 `Entity<T>()` 挪到 `Association()` 之前**。见 `ordering-and-decisions.md`「配置顺序：两类必须先行的依赖」① | `Builder\ImplicitAssociationConfigor\AssociationConfiguratorBuilder.cs:114` |
| 18c | **继承顺序错误**。6.5.5 起为可读 `ArgumentException`：`{子类}声明继承自{父类},但{父类}尚未在模型中注册.请先为{父类}调用Entity<>()/Association<>()/Complex<>()完成注册,并配置好继承判别器(先调用HasConcreteTypeDiscriminator配置判别字段,再调用HasConcreteTypeSign配置判别值),然后再配置其子类{子类}:继承要求父类在前,子类在后.`；**6.5.5 之前是裸 `NullReferenceException`**，堆栈含 `GetDerivingConfigChain` 或 `GetDerivingConcreteTypeValue` | **注册顺序问题（继承专用）**：子类 `DeriveFrom<TBase>()` 写在父类配置之前。`DeriveFrom` 本身不校验（只做 `IsAssignableFrom`），问题在父类配置项不存在时 `HasConcreteTypeSign` 无法回溯父类判别器链。**"父类完全没注册"与"子先父后但两边都配齐"两种都会抛**，后者炸得更早（在 `HasConcreteTypeSign` 调用处） | **父类必须先配完整**（含 `HasConcreteTypeDiscriminator` + 自身 `HasConcreteTypeSign`），再写子类；整条链 `A→B→C` 严格逐级。6.5.5 的报错已直接写明改法，照着做即可。见 `ordering-and-decisions.md`「配置顺序：两类必须先行的依赖」② | 6.5.5 实测 |
| 18d | `{类型}存在派生类型,作为基类型却没有配置具体类型判别值.请先调用HasConcreteTypeDiscriminator配置判别字段,再调用HasConcreteTypeSign配置判别值,例如:cfg.HasConcreteTypeDiscriminator("XxxType");cfg.HasConcreteTypeSign(0);(抽象类型不会被创建,配置一个不会被使用的值即可)`（该类型自身声明了 `DeriveFrom` 时，措辞为 `配置为继承{父类}，却没有配置具体类型判别值`） | 父类**已注册**但没配判别值 / 判别字段（6.5.5 `ModelBuilder.GetDerivingConcreteTypeValue` 新增判空并区分两种情形；6.5.5 之前是裸 NRE） | 给**父类自己**补 `HasConcreteTypeDiscriminator("XxxType")` **和** `HasConcreteTypeSign(0)`；抽象父类配一个不会被使用的值即可 | 6.5.5 实测 |
| 18e | `类型{X}的构造函数参数{参数}不能绑定到{成员}：该属性的类型{Y}是已注册的结构化类型（实体型或关联型），属于导航或关联，不是可落库的简单属性。关系请改用AssociationEnd + HasMapping + AssociationReference配置。`（`Parameter 'elementExp'` / `'elementName'` / `'parameterName'` 分别对应 lambda / 字符串 / `MapDefault` 三个重载） | **`Map` 绑到关联引用**：6.5.5 起 `ParameterConfiguration.EnsureBindableElement` 在 **`Map` 调用当场**拦截；6.5.5 之前是配置期静默、到 `Build()` 才抛裸 NRE。**这是框架的确定性限制，不是缺陷** | 删掉该 `Map`，只绑本类型的标量/复杂类型成员；关系改用 `AssociationEnd + HasMapping + AssociationReference`。注意该校验"尽力而为"（元素配置项尚未建好时会放行），**不能依赖报错兜底** | 6.5.5 实测 |

### 10.1 文档错误速查表与实际文案的对照

官方错误速查表用 `XXX` 等占位符概括了这些消息；下表逐条给出源码里的实际文案（类型位置运行时替换为完全限定名）：

| 速查表措辞 | 源码原文 | 源码位置 |
|---|---|---|
| XXX没有配置具体类型判别标志. | `{_clrType}配置为继承{父类},却没有配置具体类型判别标志.` / `{_clrType}存在派生类型,作为基类型却没有配置具体类型判别标志.` | `ObjectType.cs:210`、`:212` |
| XXX具体类型判别标志配置中自己和自己的子类中存在重复的具体类型判别标志值. | `{_clrType}及其派生类型的具体类型判别标志值存在重复,具体类型判别标志值序列为:{列表}.` | `ObjectType.cs:225-226` |
| XXX构造器参数第X个参数类型与父类参数类型不一致. | `{_clrType}的构造器第{i+1}个参数所绑定元素的类型与父类不一致,{_clrType}为{X},父类{父类}为{Y}.` | `ObjectType.cs:258-259` |
| XXX没有设值器. / XXX没有取值器. | `{_clrType}的属性{名}没有设值器,且没有在构造函数中使用.` / `{_clrType}的属性{名}没有取值器.` | `ObjectType.cs:271`、`:274` |
| XXX启用了延迟加载,但没有将其声明为virtual的. | `对象类型{Name}的引用元素{名}启用了延迟加载,但该属性未声明为virtual,无法生成延迟加载代理.` | `ObjectType.cs:285-286` |
| XXX的键属性未设置. | `实体{Name}未配置主键,请为实体指定主键属性.` | `EntityType.cs:238` |
| XXX的键属性是联合主键,不能是自增的. | `实体{Name}的主键是联合主键,不能配置为自增.` | `EntityType.cs:244` |
| XXX是自增的但不是short,int,long类型. | `实体{Name}的键属性{名}配置为自增,但类型{实际类型}不是short,int,long,ushort,uint,ulong之一.` | `EntityType.cs:256-257` |
| XXX内应只有关联端. | `隐式关联型{Name}内只能有关联端,不应定义属性{名}.` | `AssociationType.cs:302` |
| XXX关联端映射性无法在端类型中找到. | `关联型{Name}的关联端{端名}的映射键属性{键名}在端类型{端类型}中不存在.` | `AssociationType.cs:334-335` |
| XXX关联端的标识属性应有且只1个映射. | `关联型{Name}的关联端{端名}(端类型{端类型})的标识属性{键名}应有且仅有1个映射,实际有{N}个.` | `AssociationType.cs:342-343` |
| XXX关联表不能是自身的映射. | `{ClrType}的关联引用{名}是多重引用,其关联型的映射表不能与实体型自身的映射表{表名}相同.` | `EntityType.cs:306-307` |
| XXX的属性或引用没有取值器/设值器（序列化实体部分）. | `XXX的属性{名}没有取值器.` 等，类型位置同样替换为具体名称 | `SerializationEntity.cs:96-132` |

### 10.2 序列化对象数据模型（SODM，前缀 `[SODM]`）的检查项

这些消息错误速查表里没有（表内只列了对象数据模型部分），源码位于 `Odm\Serialization\SerializationEntity.cs:96-132`：

| 错误信息 | 触发条件 | 修复动作 |
|---|---|---|
| `序列化实体{Name}中存在名称为空的属性.` | 属性元素 `Name` 为空或空白 | 配置属性名 |
| `{Name}的属性{名}没有取值器.` / `没有设值器.` | 序列化属性 `ValueGetter` / `ValueSetter` 为空 | `HasValueGetter(...)` / `HasValueSetter(...)` |
| `{Name}没有配置构造器.` | 序列化实体 `Constructor == null` | `HasConstructor(ConstructorInfo)` |
| `{Name}的构造器应有{N}个参数,实际只配置了{M}个.` | `Constructor.RealParameterCount != ConstructorParameters.Count` | 用 `HasParameter(...)` 补齐全部参数 |
| `序列化实体{Name}中存在名称为空的引用.` | 引用元素 `Name` 为空或空白 | 配置引用名 |
| `{Name}的引用{名}没有取值器.` / `没有设值器.` | 序列化引用 `ValueGetter` / `ValueSetter` 为空 | `HasValueGetter(...)` / `HasValueSetter(...)` |

### 10.3 与文档的细微差别（只列仍不一致的）

下表只列**文档与源码仍不一致**的地方，规则本身与源码对齐的部分不在此处（那里直接按源码写正文）。

| # | 文档表述 | 源码事实 | 位置 |
|---|---|---|---|
| 1 | 枚举/接口/抽象类不参与推断 | 文档里没有"按程序集分析类型时只处理**公开**类型（`GetExportedTypes()`）、非公开类型不进入推断"这一点 | `DefaultAssemblyAnalyzer.cs:46,69` |
| 2 | 6.5.0 变更日志：“继承类的构造函数参数与父类不一致时，不再检查具体的构造函数参数类型，仅检查参数名称是否一致” | 源码实现为**参数个数不一致时跳过类型检查**（`needCheckType = false`），个数一致时逐个比较 `Parameter.GetType()`；而 `Parameter.GetType()` 返回的是该参数**绑定元素**的 `ValueType.ClrType`（按 `ElementName` 查元素），并非 CLR 形参类型，所以“检查参数类型”实际等价于“检查参数绑定到的元素类型”（这条细节文档里没有） | `ObjectType.cs:237-260`、`Parameter.cs:97-120` |
| 3 | 隐式关联映射表按多重性推断 | 文档已写明伴随端优先、端数 ≠ 2 时推断 `MultiAss` + 各端类型名；但 `无×无` 与 `一对一×一对一` 这两种组合源码返回 null（不推断表名，留给后续检查报“未配置映射表”），文档里没有 | `DefaultTypeAnalyzer.cs:137-161,208-270` |

### 10.4 建模期会抛 `NullReferenceException` 的两种写法（排查成本最高）

这两处**不走完整性检查**，也**不是 `ArgumentException`**，只有一句 `Object reference not set to an instance of an object.`；看到 NRE 先往这两处想。

> 📌 **版本说明**：下表描述的是 **6.5.5 之前** 的表现。**6.5.5 起这两处都已改善**：
> - 第 1 行（不存在的属性名）→ `Parameter.GetType()` 改为抛 `构造函数参数{参数名}绑定的元素"{元素名}"不存在于类型{类型名}中，请检查Map配置的成员名是否正确。`
> - 第 2 行（绑到关联引用）→ **在 `Map` 调用当场**抛 `ArgumentException`，消息见 §10 的 18e。
>
> **"不能绑关联引用"这条限制本身不随版本变化。**

| # | 触发写法 | 根因 | 修复 |
|---|---|---|---|
| 1 | 构造参数 `Map` 到一个**不是元素**的成员——接口类型的属性（`Map(p => p.Goods)`，`Goods` 是 `IGoods`）、或不存在的属性名 | `Parameter.GetElement()` → `InstanceType.GetElement(name)` 返回 null，接着 `.ValueType.ClrType` 炸（`Parameter.cs:97-120`）。6.5.5 起先判空并抛可读异常 | 把该参数绑到真正的属性元素上（**接口类型的属性不能作为元素**，见 `advanced-configs-modeling.md`）；整条继承链都因此换不了构造器时，就别配继承（见 `advanced-configs-modeling.md` §1.1） |
| 2 | 构造参数绑到**关联引用/关联端**元素（**框架确定性限制，永远不成立**；6.5.5 起在 `Map` 当场拦下） | 同上：引用元素的 `ValueType` 为 null；6.5.5 起由 `EnsureBindableElement` 提前校验 | 换一个绑属性元素的构造器。**关系用 `AssociationEnd + HasMapping + AssociationReference` 配，不要走构造参数** |

> 顺带两条：`HasConcreteTypeSign` 在**父类配置项还不存在**时调用（它要沿 `Utils.GetDerivingConfigChain` 回溯父类型配置）——6.5.5 起也已是可读 `ArgumentException`（见 18c/18d）；以及把取不到的 `ConstructorInfo` 传进 `HasConstructor`（那本来就报 `传入的XXX构造函数为空.`，比 NRE 好查）。

### 10.5 继承链上的关联端：自动映射为 0 条

| 现象 | 触发条件 | 修复 |
|---|---|---|
| `关联型…的关联端End1没有映射.` + `关联端End1(端类型X)的标识属性Code应有且仅有1个映射,实际有0个.` | 关联端类型是**继承链上的子类**（本类型没有 `HasKeyAttribute`/没有该属性元素）。端映射生成用 `entityTypeConfigurator.GetKeyAttributesFiled()`（`DefaultTypeMemberAnalyzer.cs:303`），它只查**该类型自己的配置项**里的元素配置，父类的主键不在其中 | ① 给子类也显式 `HasKeyAttribute(p => p.Code)`；② **并**把这条关系写成显式 `Association()` + 每个端 `HasMapping`（推荐，最稳）。见 `advanced-configs-modeling.md` §1.1「坑 2」 |
| `实体X未配置主键` （子类上） | 子类的 `_keyAttributes` 只在完整性检查时从父类**复制**（`EntityType.IntegrityCheck`，`EntityType.cs:232-235`），但**关联端映射推断在检查之前**跑，那时子类的主键还是空 | 同上：显式配子类主键 + 显式映射 |

### 10.6 重复配置：不报错，但会被覆盖或多出孤儿

下面几类都属于"同一个东西配了两遍"，`OdmValidator` **一条都不报**（`IsValid = true` 照样成立），但模型已经和代码写的不一样了。

| 形态 | 源码行为 | 实测结果 |
|---|---|---|
| 同一类型重复配置（`Entity<T>()` / `Complex<T>()` / `Association<T>()` 各调两次） | 键存在且泛型匹配 → 返回**同一个配置实例**（`ModelBuilder.cs:158-171/177-191/198-212`） | `ReferenceEquals(c1, c2) = True`；`ToTable("dup_customer_1")` 之后再 `ToTable("dup_customer_2")`，最终表名是 `dup_customer_2`，中间无任何提示 |
| 同一类型**跨入口**混用（`Entity<X>()` 后又 `Association<X>()`，或反过来） | 键存在但泛型不同 → 新建配置并**覆盖**字典项 | 最终 `FindConfiguration(typeof(X))` 拿到的是后写入口的配置（先写那份整个被丢弃） |
| 同一条元素链写两遍（`Attribute(p => p.X).ToField("a")` 后又 `.ToField("b")`、`HasKeyAttribute` 两次） | 改的是同一个元素配置对象 | 后写覆盖先写 |
| 同一关系的 `modelBuilder.Association()` 块写重了 | 每次 `Association()` 都新建建造器（`ModelBuilder.cs:219-225`，方法注释原文"注意:每次调用此方法都会返回一个新的建造器"）；`Build()` 对每个建造器都建出一条关联型、**没有跳过重复的分支**（`AssociationConfiguratorBuilder.Build():185-242`）；动态类型每次用递增编号新建、不缓存（`ImplicitAssociationManager.SearchOrDefineType():91-104`） | 同一对类型写两块重复块 → 模型里出现 `ImplicitAssociation_A_B<>1` 与 `<>2`；**先写的 `<>1` 被实体导航引用 0 次（孤儿）、后写的 `<>2` 被引用 2 次**——生效的是后写块，与"先写优先"的直觉相反。**但两个类之间多个不同引用属性本来就必须写多块**（`advanced-configs-modeling.md` §2）：那种情况下每个 `ImplicitAssociation_*` 都被各自导航引用，是合法多条关系，不是重复，不能仅凭 EndsTag 相同就删除 |
| `Ignore<T>()` 之后又配同一个类型 | `Ignore` 立即移除已注册配置（`ModelBuilder.cs:937-945`），`Build()` 开头再按忽略名单移除一次（`:266`） | `FindConfiguration` 能查到，但模型里**没有**该类型，且不报错——配置静默失效 |

两点要记住：

- **只有一端的残缺块会被挡下**：`GenerateEndsTag()` 与 `Build()` 都会抛 `隐式关联端的数量不能少于2,当前仅有关联端1个.`（`AssociationConfiguratorBuilder.cs:151-167/185-242`）——所以"不报错"的重复块一定是两端齐全的块。
- **孤儿隐式关联型不是无害冗余**：开启结构映射时它照样参与（非独立关联型会 `AppendField`/`ExpandField` 往它的映射表补外键列、给关联端 `CheckKey`/`CreateIndex`，`StorageStructMappingExecutor.cs:59-115`），映射视图里也会多一条。但**未被任何实体导航引用的显式关联型**不一定是问题（业务上可能不通过实体导航使用），`OdmValidator.ToString()` 的「孤儿关联型」也会列出显式关联型，需分别看待。

可执行的检查（配置期查重复块与忽略并存，模型期查孤儿关联型）见 `delivery-report.md` ③-quater 的脚本；**该脚本需要 Obase 6.6.0 起的配置项快照 API**（`ValidationResult.Configuration`/`Model`、`ModelBuilder.CreateConfigurationSnapshot()`），目标项目是 6.5.x 及更早版本时按 `api-reference.md` **§7.5** 的「代码层核对 + 反射」做法。另外，「同一入口重复调、后写覆盖先写」这一类**任何版本下都只能靠代码层数调用次数**，快照的 `Registrations`（6.6.0 起）只是把这件事变成可机械核对。**6.6.0 起**：`ValidationResult.ToString()` 的 `issues` 数组会列出上面这些问题的线索（字段说明见 `api-reference.md` §7.4），可以先跑它，再回到脚本/模型定位确认；其中「隐式关联重复」和「孤儿关联型」可能出现合法多条隐式关系或被列为孤儿的显式关联型，不能直接按 `issues` 条数判断缺陷数。
