# 生成后自检清单

**适用版本：Obase 6.5+**（清单里的报错文案与触发条件已对照源码核对）。

生成的 ODM 配置**在交付前必须逐项过一遍**。本清单的每一条都能从推断规则或完整性检查中找到依据，不依赖主观判断。

分四段：A 建模前的事实核对 → B 配置本身的一致性检查 → C 用 `OdmValidator` 实际跑一遍 → D 报告格式（失败项、退回、确认与交付）。

---

## A0. 前置条件：领域模型能编译（不通过就停）

**这一条不通过，下面的 A、B、C 三段都不执行。**

- [ ] A0.1 目标项目 `dotnet build` **成功**——这是唯一标准，不看"应该能编过"。
- [ ] A0.2 包引用齐备：引用的 NuGet 包/项目引用都能还原（私有源凭据、版本存在性、`PackageSourceMapping` 是否放行）。
- [ ] A0.3 依赖类型齐备：领域类引用的外部类型（其他包里的实体、枚举、接口）都能解析到。
- [ ] A0.4 源码本身无错：语法、目标框架、`using`、可见性等。

**不通过时的动作只有一个**：把**具体编译错误**（错误码 + `文件:行号` + 原文）报告给提供者，**明确要求其解决，然后停在这里等**。

**禁止的"自救"做法**——它们都会让输入不再是原来的领域模型，后续结论一律无效：

- ❌ 为缺失的外部类型**写本地替身/桩类型**；
- ❌ **临时改目标框架**或改包版本以绕过还原失败；
- ❌ **注释掉**编不过的成员或整个类型；
- ❌ 跳过编译，直接按"想象中的类结构"往下判定与配置。

> 说明：本 Skill 的职责是"把已经成立、可编译的领域模型翻译成 ODM 配置"。**让模型可编译是提供者的责任**，不属本 Skill 范围。

---

## A0-2. 目标项目里有没有领域类（没有就先问）

**这一条不通过（待确认）时，下面的 A、B、C 三段都不执行。**

- [ ] A0-2.1 已确认目标项目属于哪一类：**A 类**（项目自身源码里有领域类）还是 **B 类**（项目自身没有领域类，**且至少引用了一个领域模型包**，待配置类型全部来自这些包；典型是 `<领域项目>.Infrastructure` 这类壳项目）。**两个条件缺一不可**：项目里没有领域类、但也没引用任何领域模型包的，不是 B 类，先按第 0 步把"待配置的类型到底在哪"问清楚（判据见下方引注）。
- [ ] A0-2.2 **B 类时，已向调用方确认"要为引用的哪个包做配置"并拿到回答**——问题里带上了全部候选包（包名 + 版本，取自 `dotnet list package`）、各包大致装了哪些领域类型、是否要配多个包、配置落到哪个项目。
- [ ] A0-2.3 **在调用方回答之前没有动手写配置**：没有自行挑一个包开配，也没有"先用某个包配一版占位"。多包项目里选错包 = 整份配置配错模型。

> B 类的判定依据只有两条事实：① 项目源码里没有具备领域意义的类型（只有 `ContextConfigProvider` 子类、空的 `OdmConfiguration` 骨架、DI 注册等）；② 它引用了至少一个领域模型包。两条同时成立即是 B 类；项目内确实有领域类就是 A 类。详见 `preconditions.md` 的「第 0 步附则」。

---

## A. 事实核对（写配置之前就该确认）

这些是"事实性"输入，错了后面全错。逐条确认，不确定就向调用方提问，**不要猜**。

- [ ] **A0. 工作量超过阈值时，已定下分段方案（先底层、后上层）。** 触发条件：要配的类型**超过约 10 个**、或**引用不止一个领域包**、或类型之间有明显依赖层次。做法：
  - 按**依赖方向拓扑分层**（机械判据：画"谁引用谁"的箭头，**入度为 0 的先配**，删掉已配节点后重复）——这就是"先配较底层、较独立的类型"的精确含义，不要按业务重要性或字母序分；
  - 每层写成独立静态类，入口 `Configure` 里**逐步放开**，每放开一层跑一次 `Build()` / `OdmValidator`，让错误收敛到刚放开的那一层；
  - **交付前必须在全部放开的状态下再跑一次完整验证**——分段通过 **≠** 全量通过，并把"已全量验证"写进报告；
  - **分段只调调用顺序**，不得为让某段先过而删配置或 `Ignore` 类型；段内仍要遵守两条顺序硬依赖（B8.2a / B8.5b）。
  - **区分错误性质**：系统性错误（整批缺构造器、`object` 属性、只读属性）**配之前一次列全**，不要靠分段验证逐个发现；结构性错误（依赖缺失、注册顺序、关联端映射、继承对齐）才用分段验证逐层收敛。

- [ ] A1. 每个类型的归属已确定：实体型 / 显式关联型 / 复杂类型 / 不参与建模。先按 `inference-and-validation.md` §1.2 的**领域判断规则**定类别，再用 §3 的机械判据核对一遍。**三处最容易判错**：
  - 判成显式关联型的类型，**除了两端之外还引用了第三个实体型/关联型** → 它其实是由关联转成的**实体型**（关联型不能再引用其他实体型或关联型），主键为联合主键（§1.2 ④）；
  - 判成显式关联型的类型，**不要**因为"它没有无参构造""属性都是只读的"就改判成实体型——显式关联型照样能配构造参数映射（§1.2 ⑤）；
  - 判成复杂类型的 `struct`，**必须先确认有某个属性的类型正是它本身**（`Address Address`）：只出现在方法参数、返回值、局部变量、接口/委托签名里的不参与建模；只作 `List<它>` / `它[]` 这类集合元素出现的，**一般也不配成复杂类型**（§1.2 ⑥）。`struct` 只是形状，形状本身不决定它进模型；机械判据对任何 `struct` 都给出"复杂类型"，它不看用法，别拿它当结论。
- [ ] **A1b. 联合主键实体化的门槛已逐个走查（防滥用）。** 对**每一个**被配成"实体型 + 联合主键"的原关联型，逐条确认它**命中且仅命中**下面两个正当理由之一，把依据写进交付报告：
  - **理由 ①**：它除了两端之外**还引用了第三个实体型/关联型**（关联型不能引用别的类型）；
  - **理由 ②**：它的类型**被第三方属性当引用类型用、且引用方不是它的端**（否则报 `关联引用X的左端未能自动推断`；左端是框架内部字段，没有可配的入口，只能靠改判解决）。
  - **以下都不算理由，命中就说明改判错了**：① 只有带参构造 / 没有无参构造；② 属性全只读；③ 联合主键"好配"或"看着像实体"；④ 它连接了 3 个以上实体型但构成**同一条**多方关系；⑤ 实体型上有 `List<该关联型>` 或单值属性（那是**合法的显式关联引用**，`Association<Xxx>()` 注册后单条引用会被自动推断成指向关联型）；⑥ 被**它自己的端**导航（`Order.Items` → `List<OrderingGoods>`，可直接指向关联型，实测 `IsValid = true`）。
  - **反向核对**：把"实际配成实体型"的列表，与"`inference-and-validation.md` §1.2 判定表里应判为显式关联型"的列表求差集——**差集里的每个类型都必须有 ① 或 ② 的依据**，否则改回 `Association<T>()`。
- [ ] A2. 每个实体型的主键属性在类中**真实存在**，且名称与大小写完全一致。
- [ ] A3. 每个实体型的主键自增与否已确认；联合主键一律**不**自增。
- [ ] A4. 每个结构化类型的映射表名已确认（表名与类名不同时尤其要确认）。
- [ ] A5. 每条关系落在**哪张表**已确认。
- [ ] A6. 每条关系里，每个关联端的主键映射到的**字段名**已在表结构或领域模型中确认。
- [ ] A7. **每个会成为关联端的类型都已注册**——逐个关联型/隐式关联的端类型对照 `Entity<T>()` / `Association<T>()` / `Complex<T>()` 名单，少一个就是 `XX未在模型中注册.`。领域类引用了外部包类型时尤其容易漏（见 B8）。
- [ ] A8. **构造器这一项已逐个类型过**，且它是**两条**而不是一条。**分批现象要提前处理**：用了"私有字段 + 仅用于重建的带参构造"的领域项目，往往**所有**结构化类型都缺合格无参构造（实测一个项目里 9 个类型全中），所以要把整批类型**一次列全、一次配全**，不要跑一次校验补一个；
  - a. **有没有可用的构造函数**——`public`/`internal`/`protected internal`/`private protected` 的无参构造都行；一个都没有的已列入"必须显式配构造器"的清单（见 B8.1）；
  - b. **每个属性是否都能被赋上值**——没有 setter 的属性必须被 `Map` 成构造参数。**"有 `public Xxx()`"不等于这一项过了**：类里只要存在只读属性，a 满足也会在 b 上失败（见 B8.1）。
- [ ] A9. 没有任何类型或关系被遗漏，也没有凭空多出领域模型中不存在的类型。
- [ ] A10. 配置的**落点**已确定：独立静态类 + 静态方法；调用方没有上下文配置类时，新建 `<领域项目名>.Infrastructure` 项目（已有同义项目则复用），并在其中引用 Obase。**新项目只产出配置静态类与校验工程，不产出上下文配置类**——`ContextConfigProvider` 子类由调用方自己建立。
- [ ] A10.1 **Obase 包版本已定，且不是"猜"出来的**（见 `output-conventions.md`「引用哪个 Obase 版本」）：
  - 项目/解决方案**已引用 Obase** → 沿用现有版本（查 `PackageReference`、`Directory.Packages.props`、`Directory.Build.props`、`obj/project.assets.json`），且新项目与解决方案内其他项目**版本一致**；
  - 项目**没引用** Obase → 取**官方 NuGet 的最新正式版**：查 `https://api.nuget.org/v3-flatcontainer/<包名>/index.json` 的 `versions`，取最后一个**不含 `-`** 的版本号（`-rc` / `-beta` / `-preview` 一律不用）；
  - 查不到（离线/私有源无包）→ 已**向调用方索要版本号**，没有凭记忆编、也没有留下"最新版"这类占位符。
- [ ] A10.2 用到的**每个** Obase 包（`Obase.Core` + 提供器/扩展包）版本**一致**，没有混版本。
- [ ] A10.3 若项目显式配置的是 **6.5 之前**的版本，已提示调用方升级——本 Skill 的写法（含 6.5 的继承判别器）在 6.4 及更早版本上不成立。
- [ ] A11. **外部包类型的范围已定**（领域类引用了当前项目之外的包时才需要）：
  - 只配**当前项目直接引用的包**内的类型，判定与配置逻辑同本地类型；
  - 被引用的外部类型**自己又引用了别的包内类型**时，逐层传递展开，直到不再出现新的外部包类型；已处理类型做了去重（防循环）；
  - 范围之外的（其他包内的类型）**不配**，留待调用方提出。
- [ ] A12. **外部包类型的判定依据已落实**，取注释的**第一顺位是本地包目录里的 XML 文档文件**（`~/.nuget/packages/<包名>/<版本>/lib/<tfm>/<包名>.xml`）——它随包发布、与包版本严格对应，无需联网也无需符号包；源码包/符号包/SourceLink/官方源码仓库次之，用源码仓库时要留意**版本漂移**（仓库里的源码未必是那个包版本的源码）。**取不到注释、或注释没有直接支撑判定结论时**，已把"靠属性名 + 类型硬判"的地方与不确定点逐条记下来，准备在交付报告中告知调用方核对（见 D2）。
- [ ] A12.0 **外部包类型的成员形态已逐个落成表**（构造器可见性/参数类型、属性是否有公开 setter、引用属性的类型形态）。**XML 注释只回答"它是什么"，不回答"它能不能配"**，配置能不能成立全看成员形态，所以这一步要直接读元数据（一种不依赖加载程序集的读法见 D1-bis）。实测五包联动时踩到的全是这一类：`roleEntityConfiguration` 要配 `Role(string)` 构造、`InvoiceApplying` 的构造参数是 `string` 不是 `long`、`Category.Parent`/`Children` 要显式自关联、`Order.Buyer`（`IBuyer` 接口）必须 `Ignore`。**这一步不做，后面就是一轮轮 Build() 异常试错。**
- [ ] A12.1 读 XML 文档文件时**先按 UTF-8 严格解码、失败再按 GBK(936) 解码**：确实遇到过声明为 UTF-8 而内容实际是 GBK 的包，直接按 UTF-8 读会得到乱码，进而误判"这个包没有中文注释"。另外有的包**根本没带 XML 文件**，此时只能按"属性名 + 类型"硬判，并在报告里说明。
- [ ] A13. **每条"子类→父类"关系都已判定"配不配继承"**（`advanced-configs-modeling.md` §1.1）：
  - 默认**不配**（不写 `DeriveFrom`）→ 子类自己一张表、父类属性全带过去，父类不必注册；
  - 要配 → 已逐级核对**构造器个数相同 + 第 i 位绑定元素 CLR 类型相同**，且该参数绑的是**属性元素**（不是接口属性、不是关联引用，否则 NRE）；
  - 任一级对不齐 → **整条链都不配**，没有出现"一部分 `DeriveFrom`、一部分不 `DeriveFrom`"的混合写法；
  - 配了的链：链上每个有派生类型的类型都配了 `HasConcreteTypeDiscriminator`（字段名一致）、每个类型都配了 `HasConcreteTypeSign`（值不重复）、`ToTable` 全链同名、**父类配置项先于子类创建**。
- [ ] A14. **基元类型集合属性（`string[]`、`List<string>`、`float[]`）已逐个处理**：它们不会成为元素、连列都不会建（见 `inference-and-validation.md` §6 的注）。要么显式配成"JSON 整段存一列"，要么在报告里写明"这些属性不参与持久化"。**注意区分**：元素类型是实体型的集合/数组（`List<District>`、`District[]`）是合法的关联引用，不在本条范围内，不要一起改成 JSON。

---

## B. 配置一致性检查（机械可判）

### B1. 三类配置的必备项

| 类型 | 必备项 | 缺失后果（当前源码的实际报错） |
|---|---|---|
| 实体型 | `Entity<T>()` + `HasKeyAttribute` + `ToTable` + **可用的构造器** | `实体XXX未配置主键,请为实体指定主键属性.` / `XXX未配置映射表.` / `无法获取XXX的public或protect internal且无参的构造函数,请为其配置构造函数.` |
| （判不出来就别配） | 主键必须能映射成简单属性 | 主键是 `object`（如 `ShoppingCart.BuyerId`）时报 `实体X的主键Y没有对应属性.`——**这类类型在该包里通常配不出来**，`Ignore` 掉引用它的属性并在报告里点名 |
| 显式关联型 | `Association<T>()` + 每个关联端的 `AssociationEnd(...)` + 每个端每个主键的 `HasMapping` + `ToTable` + **可用的构造器** | `XXX的关联端没有映射.` / `无法获取XXX的...无参的构造函数...` |
| 隐式关联 | **新建** `Association()` + 至少两个 `AssociationEnd<T>()` + 每个端每个主键的 `HasMapping` + `ToTable`；端类型必须已注册 | 建造阶段直接抛 `ArgumentException("隐式关联端的数量不能少于2,...")` / `XX未在模型中注册.` |

> 完整的错误信息 ↔ 触发条件 ↔ 修复动作对照表见 `inference-and-validation.md` §8（该表已按源码逐条核对了触发条件），
> 其中错误速查表里没有的检查项见该文件 §10；以下内容文档与源码有些许差别，见 `api-reference.md` §9。

### B2. 变量与对象复用（最高频错误）

- [ ] B2.1 每条隐式关联都有**自己的** `var xxxConfiguration = modelBuilder.Association();`。没有任何两条隐式关联共用同一个变量。
- [ ] B2.2 没有把 `Association()` 的返回值当成可复用的对象（它每次都新建）。
- [ ] B2.3 没有对同一个实体型/显式关联型重复声明配置变量（`Entity<T>()` 返回同一对象，重复声明变量是冗余但不算错；**重复声明后当成两个不同配置来写就是错**）。
- [ ] B2.4 **两个类之间存在多条引用关系**时，每条关系的关联端上都调用了 `AssociationReference(p => p.某个引用属性)`——否则两条关系会被推断成同一条（端标签由端类型名排序生成，只看类型分不出来）。
- [ ] B2.5 **自关联**（两端是同一个类型）时，两个端都调用了 `AssociationReference(...)`，且**端的配置顺序与引用属性一一对应**（顺序反了父子关系会颠倒）。
- [ ] B2.6 **每个关联端只调用了一次 `AssociationEnd<T>()`**：它是"新增一个端"，不是"取回已有的端"。对同一类型连写两遍 `AssociationEnd<X>()` 会得到两个端（自关联正是靠这一点合法地建两个端；普通关系里则是笔误，会让端数、端标签、映射全线出错）。同一个端要配多次，必须复用第一次调用的返回值。

### B3. 主键与映射

- [ ] B3.1 `HasMapping(keyAttribute, targetField)` 的**第一个参数**与关联端实体型上某个属性的名称拼写完全一致（源码只校验同名属性存在，不会替你校验它是不是主键）。
- [ ] B3.2 第二参数是关联表里的**字段名**，非空、非 `null`。
- [ ] B3.3 多主键实体型作为关联端时，**每个主键都配了一次** `HasMapping`（常见遗漏：只配了一个）。
- [ ] B3.4 每个关联端的每个主键都有对应映射，且映射数量与该端实体型的主键数量一致。
- [ ] B3.5 没有任何 `ToTable` / `HasMapping` 的字符串参数是空字符串或 `null`。
- [ ] B3.6 隐式关联的 `ToTable` 按源码规则推出（完整九种组合见 `worked-examples.md` 规则一）：持有对方外键的一方所在的表；一对多×一对多是 `<先添加端>Ass<后添加端>`；一对一×一对一和"双方都没有引用"推不出来，必须显式 `ToTable`。端数 > 2 时是 `MultiAss<各端类型名>`，有伴随端时伴随端的表优先。
- [ ] B3.7 不同表之间的映射字段名规则核对过：主键名是 `id`/`code`（忽略大小写）时才加类名前缀（`CategoryId`），其他主键名（如 `RoomCode`）**不加前缀**。见 `worked-examples.md` 规则二。
- [ ] B3.8 **"领域类既有外键属性"与"推断出的列名"逐个对过**：不一致时（既有外键叫 `XxxId`，而推断出的是"类名+主键名"）Obase 会**另生成一列** `obase_gen_fk_N`、既有列仍保留 → 每个关系多一列。修法：显式 `Association()` + `HasMapping(端主键, "既有外键属性名")`。映射视图里能看见 `obase_gen_fk_N`，完整性检查**不报**。
- [ ] B3.9 **联合主键的端，每个主键都 `HasMapping`**（复用同一个端对象）：漏一个就报 `关联端End1(端类型X)的标识属性Y应有且仅有1个映射,实际有0个`。既有外键属性那一端尤其容易漏（端有 `EnterpriseId`+`ContactorId` 两个键时两个都要映射）。

### B4. 自增约束

- [ ] B4.1 自增只在**单一**主键上启用；联合主键启用会被完整性检查拒绝（`XXX的键属性是联合主键,不能是自增的.`）。
- [ ] B4.2 被设为自增的主键类型在 `{short, int, long, ushort, uint, ulong}` 之内（完整性检查的白名单；保守起见优先只用 `int`/`long`）。
- [ ] B4.3 `string`/`Guid`/`decimal`/`DateTime` 等类型的主键**没有**被设为自增。
- [ ] B4.4 只有一个 `int` 或 `long` 主键、且**没有**显式调用 `HasKeyIsSelfIncreased` 时，Obase 会自动把它推断为自增（**只有 `int`/`long`，`short` 不自动推断**）——业务上它不该自增就必须显式写 `HasKeyIsSelfIncreased(false)`。
- [ ] B4.5 **联合主键必须显式配**：主键推断只认第一个命中的标识属性（`HasKeyAttribute(name, overrided: false)` 在已有主键时不生效），不会把多个候选属性都推成主键。逐个数过 `HasKeyAttribute` 的调用次数与主键个数是否一致。

### B5. 引用元素

- [ ] B5.1 启用延迟加载（`HasEnableLazyLoading(true)`）的属性在类定义里是 `virtual` 的（否则报"该属性未声明为virtual,无法生成延迟加载代理"）。
- [ ] B5.2 关联引用用到显式关联型时，引用的元素类型与该显式关联型一致；隐式关联的关联引用指向的是**关联的另一端**。
- [ ] B5.2a **概念自检：关联引用一律从「关联端」配置。** 全文搜 `AssociationReference`，确认**没有任何一处写在实体型配置项上**（`modelBuilder.Entity<T>()...AssociationReference(...)` **编译不过**——`EntityTypeConfiguration<T>` 没有这个 API）。正确位置只有：显式端 `AssociationEnd(p => p.Xxx).AssociationReference(表达式/名称, 多重性)`、隐式端 `AssociationEnd<TEntity>().AssociationReference<关联型>("名称", 多重性)`。
- [ ] B5.2b **实体型上的"元素是显式关联型"的引用（`List<Xxx关联型>` / 单值 `Xxx关联型`）必须真的配进模型，不许以"隐式关联承载不了关联型元素"为由 `Ignore`。** 这条引用是合法的显式关联引用：
  - **单条** → 只要 `Association<Xxx>()` 已注册，**不写任何额外配置**就会被自动推断成指向该关联型（实测 `Build()` 通过），核对映射视图里它确实作为关联引用存在；
  - **同一实体上第 2 条起**指向同一关联型 → 推断必抛 `无法为X的属性Y配置关联引用…(已存在相同关联端的其他引用…)`（源码 `EntityTypeConfiguration.cs:328` 的 `FindProperty(type) == null`）。**正解**是把没被推断的那条绑到一条 `modelBuilder.Association()` 隐式关联的端上：`end.AssociationReference<关联型>("属性名", isMultiple)`（`EntityTypeConfiguration<T>` 上没有任何公开的 `AssociationReference`，只能在关联侧绑）。实测与属性声明顺序无关。<br>**不要**把两条一起 `Ignore`、也不要在报告里写"隐式关联承载不了关联型元素"——这个说法本身是错的。详见 `inference-and-validation.md` §6.1。
- [ ] B5.3 没有把同一个关联引用配两次（同一个关联引用会报"左端和右端不能相同"——这是内部字段撞了，改法是只配一次，不是去设左右端）。
- [ ] B5.4 一对多的关联引用其关联型映射表**不能**与该实体型自身的映射表相同（自关联除外，否则报"关联表不能是自身的映射"）。
- [ ] B5.5 注意 **2 端隐式关联的延迟加载在建模时会被强制关闭**——给这类关联引用配 `HasEnableLazyLoading(true)` 是无效的，不要以为配了就会懒加载。

### B6. 语义与语法

- [ ] B6.1 所有 Lambda 表达式里的属性名在对应类型中**真实存在**。
- [ ] B6.2 调用的方法名与参数类型匹配实际 API（对照 `api-reference.md`）。
- [ ] B6.3 代码写在一个**独立的静态类的静态方法**里（如 `OdmConfiguration.Configure(ModelBuilder modelBuilder)`），方法签名与静态方法本身的形参名一致；调用方的 `CreateModel` 里只留一行调用。**不要**把配置体直接写进上下文类——校验器要复用同一个方法。
- [ ] B6.4 **该拆的时候拆了**：要配多个包 → 一个包一个静态类（方式一）；**只有一个模型但单个 `Configure` 超过约 120 行或类型数超过约 10 个 → 按业务主题拆静态类**（方式二）。判据与结构见 `output-conventions.md`「输出约定 · 拆分的两条理由」。别用 `Part1`/`Part2` 之类无业务含义的类名，也别拆成一个类型一个文件。
- [ ] B6.4 没有重复的等价配置（同一类型同一件事配了两遍）。
- [ ] B6.5 使用了未注册类型作为关联端/关联引用的元素类型时，该类型已用 `Entity<>` / `Association<>` / `Complex<>` 逐个注册。
- [ ] B6.6 没有任何 `HasMapping` / `ToTable` 的字符串参数是空字符串或 `null`（`ToTable("")` 会走到"未配置映射表"的检查上）。
- [ ] B6.7 Lambda 表达式（`p => p.Xxx`）里的属性名与类中的拼写、大小写完全一致——`AssociationEnd<T>(string name)` 一类按原始大小写查属性，写成 `Id` 却传 `"id"` 会找不到。
- [ ] B6.8 要把关联引用指向**显式关联型**（隐式关联显式化）时，调用的是 `隐式关联建造器.AssociationEnd(...).AssociationReference("属性名", isMultiple)`，**不是** `实体型配置.AssociationReference(...)`（后者不存在，编译不过）。带泛型参数的重载可直接写 `AssociationReference<关联型>("属性名", isMultiple)`，该类型实参是被引对象的元组类型、不决定指向，写不写都行。见 `advanced-configs-modeling.md` §4。
- [ ] B6.9 **配置里没有出现 `HasLeftEnd` / `HasRightEnd`**——左右端是框架内部字段，由 `AssociationReference` 自动填，配置时不必也不该设置（具体类上是 `internal` + 显式接口实现，链式调用编译不过；那些 `I*Configurator` 接口是给建模管道用的）。见 `api-reference.md` §8.19。
- [ ] B6.10 **校验器调用的是交付的那个静态方法**，没有在校验工程里重抄一份配置。若确实抄了副本（调用方不允许改动代码结构），已在交付报告里写明"校验的是副本"。

### B7. 注册相关

**本 Skill 一律逐个注册**（`Entity<T>()` / `Association<T>()` / `Complex<T>()`）。逐个注册意味着"要进模型的类型"完全由判定结果决定，不会有整批捞进来的意外类型；下面几条是随之而来的核对点。

- [ ] B7.1 要进模型的类型**一个不漏、一个不多**：逐个对照判定结论与 `Entity<T>()` / `Association<T>()` / `Complex<T>()` 名单，两边数量与名称完全一致。**多出来的**通常是把枚举、接口、抽象类、DTO/视图对象也当成了领域类型。
- [ ] B7.2 若使用了 `Ignore<T>()`，确认被忽略的类型确实不该被建模；并且确认忽略没有意外移除本应保留的类型（`Ignore` 会把已注册的同名类型一并移除）。**类型级忽略与它连带丢掉的引用属性都要进交付报告的忽略项清单**（`delivery-report.md` ③-ter）。
- [ ] B7.3 每个类型的注册入口与其判定类别一致——实体型用 `Entity<T>()`、显式关联型用 `Association<T>()`、复杂类型用 `Complex<T>()`；**不要**因为"推断会认成别的类别"就随便换入口。
- [ ] B7.4 非 public 类型（`internal`/`private` 的类）不会被任何推断自动认出来，需要它们时**必须显式** `Entity<T>()` 等。
- [ ] B7.5 抽象基类需要显式注册（继承配置本身也要求基类被配置为结构化类型）；抽象类不会作为具体类型被建模，但作为基类时必须进模型。
- [ ] B7.6 **逐个扫过 `object` 类型的属性**：`public object SkuId { get; set; }` 这类"多态外键"**不报错、不建列、映射视图里也看不见**（实测 `BuyingItem` 最终只剩两个简单属性）。能换成具体类型就换；换不了就在报告里写明"该属性在模型里不存在"。若 `object` 属性被当主键，报的是 `主键X没有对应属性.`，此时这个类型基本配不出来。
- [ ] B7.7 **判过"关联类是否被第三方引用 / 是否还引用第三个类型"**（这两条才是改判理由，见 `inference-and-validation.md` §1.2 ⓪ 与 ④/④-bis）：
  - **被它自己的端导航**（某实体型的 `Items` → `List<明细关联型>`）→ **保持显式关联型**，关联引用直接指向关联型本身。**这不是改判理由**（6.5.5 最小复现实测：明细类作关联型、被主类的集合属性导航，`Build` 通过且该引用在模型里）。
  - **被第三方引用且引用方不是它的端** → 改判实体型（联合主键）。不改则报 `关联引用X的左端未能自动推断`；左端没有可配的入口，只能靠改判解决。
  - **除了两端还引用第三个类型** → 改判实体型。
  - 改按实体型后，联合主键列与关联端映射列**常常是同一列的两个声明**——映射视图里会连续出现两次同名列，`OdmValidator` 不报错，交付时必须提示调用方核对建表 DDL。
- [ ] B7.8 **没有可用主键的类型逐个点名**：全只读属性（`RealNameCheckApply`）、只有接口引用（`OrderProductionSide`）、`object` 主键（`ShoppingCart`）、瞬态/服务/事件类（`CheckCode`/`Token`/`PackageReceivedEventArgs`/各种 `*Factory`）。这些是"建不出来"，不是"漏配"，报告里要分开写。

- [ ] **B7.12 重复/冗余配置自检**——三类形态**都不会触发完整性检查**（`IsValid = true` 照样成立），必须机器查（下面的做法**适用 Obase 6.6.0 起**：读配置项快照的 `Registrations`/`ImplicitAssociationConfigurators`/`IgnoredTypes`；目标项目是 6.5.x 及更早时这些访问器不存在，改按 `api-reference.md` **§7.5** 的「代码层核对 + 反射」，并在报告里注明「按代码层核对（6.5.x 无快照 API）」）：

  ① **同一类型重复配置 / 跨入口混用**：`Entity<X>()` 调两次返回**同一个配置实例**（实测 `ReferenceEquals` 为 `true`），所有设置"后写覆盖先写"；`Entity<X>()` 之后又 `Association<X>()`（或反过来）则新建一个配置项**覆盖**字典项，先前那份整个丢弃。**这两类事后从 `TypeConfigurations` 查不出**（键始终只有一个，被覆盖的实例已丢弃），但配置项快照里的 **`Registrations` 保留了全部登记记录**：同一个 `ClrType` 出现多条、或 `Entry` 序列里出现 `Entity -> Association` 这种跨入口变化，就是重复 `Entity<X>()`/`Complex<X>()`/`Association<X>()` 各应为 1，同一条 `Attribute(...)`/`HasKeyAttribute(...)` 链不得重复。

  ② **`modelBuilder.Association()` 块**：每次调用都新建建造器，`Build()` 逐块建关联型、没有跳过分支。读配置项快照的 `ImplicitAssociationConfigurators`，按 `EndsTag` 分组只得到**提示**：同一对类型存在多个不同引用属性时本来就要写多块（`advanced-configs-modeling.md` §2），全部被各自导航引用时是合法多条关系，**不能当成重复删掉**；若其中存在 0 引用的孤儿隐式关联型（实测重复块：先写的被引用 0 次、后写的被引用 2 次），或两块其实在描述同一关系的两个方向（应合并成一块并在两端绑定 `AssociationReference`），才是冗余/写错。

  ③ **`Ignore<T>()` 与 `Entity<T>()`/`Association<T>()` 并存**：`Ignore` 移除已注册配置，`Build()` 开头再按忽略名单移除一次 → 配置**静默失效**（`FindConfiguration` 查得到，模型里没有该类型，且不报错）。

  另可做一项兜底：`Build()` 之后遍历模型，列出**孤儿隐式关联型**（`ClrType.Name.StartsWith("ImplicitAssociation_")` 且没有任何实体 `Elements` 里的 `AssociationReference` 指向它），覆盖 ② 漏查的情形。未被任何导航引用的**显式**关联型单独列出供业务确认，不要混为孤儿隐式关联型。注意关联引用在 `Elements` 里而不是 `Attributes` 里。

  **命中项必须写进交付报告的 ③-quater 冗余配置清单**（`delivery-report.md`），格式见下面 D5。

#### B7.9–B7.11 判定正确性的三项审计（`IsValid = True` 不代表判对了）

> **为什么必须单独做这三项**：完整性检查只保证**已声明的元素自洽**（端有映射、表有归属、构造参数对得上），**不保证领域关系没被丢**。`Ignore` 是合法 API，一旦被用来消错，校验器不会再报警。实测：判反的配置 `IsValid = True`，但关联引用从 59 条掉到 55 条。

- [ ] **B7.9 导航 `Ignore` 审计**：把配置里所有 `.Ignore(` 列出来，逐条分类：只读计算属性 / 无端可绑的非持久化成员 / **导航属性（红旗）**。凡导航属性的 `Ignore`，必须能回答"这条关系为什么无法表达"；答不上来就回到 `inference-and-validation.md` §1.2 ⓪ 与 ④/④-bis 重新判定。**审计输出要原样贴进交付报告**（`delivery-report.md` 的「交付时要报告什么」③-ter），不是自查完就丢。

  **可机械审计**（推荐，比人工扫可靠）：`StructuralTypeConfiguration.IgnoreList` 是 **public 只读属性**（`List<string>`，`Build()` 之后仍可读；这个属性 6.5.x 就有），配合配置项快照（`builder.CreateConfigurationSnapshot().TypeConfigurations`，**6.6.0 起的公开 API**；6.5.x 按 `api-reference.md` §7.5 ② 反射读私有 `_typeConfigs`）可自动列出"被 `Ignore` 且其类型是已注册结构化类型"的成员。**命中后还要查模型里是否有同名 `AssociationReference`**：显式绑定会绕过属性级忽略，使关系仍在模型里；`Ignore` 抑制的是默认推断，可能是有意为之，此时不能报成"关系被丢"，也不要未经复验直接删 `Ignore`（实测删除后可能多出推断生成的孤儿关联型）：

  ```csharp
  //需 using System.Linq; using Obase.Core.Odm; using Obase.Core.Odm.Builder;
  var model = builder.Build(null);
  var snapshot = builder.CreateConfigurationSnapshot();   // 公开 API，无需反射
  foreach (var cfg in snapshot.TypeConfigurations.Values)
  {
      if (cfg.IgnoreList == null) continue;
      var entity = model.Types.OfType<EntityType>().FirstOrDefault(x => x.ClrType == cfg.ClrType);
      foreach (var member in cfg.IgnoreList)
      {
          var pi = cfg.ClrType.GetProperty(member);
          if (pi == null) continue;
          var t = pi.PropertyType;
          if (t.IsGenericType && t.GetGenericArguments().Length == 1) t = t.GetGenericArguments()[0];
          if (!model.Types.Any(x => x.ClrType == t)) continue;
          var stillReferenced = entity?.Elements.OfType<AssociationReference>().Any(r => r.Name == member) == true;
          Console.WriteLine(stillReferenced
              ? $"提示 Ignore 与显式绑定并存: {cfg.ClrType.Name}.{member} -> {t.Name} 被 Ignore，但模型中仍有同名关联引用（关系未丢；Ignore 抑制默认推断，需确认显式绑定目标，勿未经复验删 Ignore）"
              : $"⚠ 导航可能被 Ignore 丢失: {cfg.ClrType.Name}.{member} -> {t.Name}");
      }
  }
  ```

  6.5.5 实测：判反配置上精确命中 3 条 `⚠ 导航可能被 Ignore 丢失`（主类上的明细集合、明细类上的主类引用、通知类上的主类引用），全部是真被丢掉的关系；另有配置出现 `提示 Ignore 与显式绑定并存`（`InvoiceRequest.Orders` 被 `Ignore`，但同名 `Orders` 仍在模型中，由显式 `AssociationReference` 保留）——关系未丢；实测直接删除该 `Ignore` 后框架又按属性类型推断出多余的 `Order_InvoiceRequest` 隐式关联型（孤儿），所以这里应确认并保留 Ignore，而不是机械清理。

- [ ] **B7.10 角色复核**：对每个**显式关联型**，确认"没有第三方属性以它的类型作为引用类型"；对每个**联合主键实体型**，确认"它确实命中例外一或例外二"。两者都不成立 → 类别判反。双层结构（关联型的端本身又被第三方引用）尤其要按「角色对调 A↔B」复核一遍。

- [ ] **B7.11 关系数守恒**：记录校验输出里的"关联引用"条数，与改动前对比。**判反的模型通常关联引用偏少**（全量项目：判反 55 条 / 判对 59 条；最小复现：判反 2 条 / 判对 5 条）。条数减少必须能逐条解释，否则就是丢了关系。**这条的结论要写进交付报告的忽略项清单开头**（`delivery-report.md` ③-ter 的"关系数：应有 N → 实际 M"），与清单逐条对应。

  ```powershell
  # 从校验输出里数关联引用条数（改判前后各跑一次）
  $l = Get-Content mapper.txt -Encoding utf8
  ($l | Select-String -Pattern '^\d+\. 关联引用').Count
  ```

### B7-bis. 构造器的两条快速通道（省一半篇幅）

- [ ] B7-1 类型只有**纯 `protected` 的无参构造**（`DisplayCategory` / `ImageGroup` / `Thirdparty` / `Voice` / `LogisticsCompany` / `MTO.OrderItem`）：推断不认，但 `cfg.HasConstructor(Ctors.Get<T>()).End()` **显式指定同一个无参构造就认**（0 参、不用 `Map`）。**不要**因此改主键类型，也**不要**被迫改用带参构造。
- [ ] B7-2 只有在"无参构造连显式指定都不该用"（例如属性里有一批只读属性必须先 `Map` 才能赋值）时，才去配带参构造；那时才需要逐个核对参数类型与顺序。

### B8. 两条建造期硬报错（推断管不了，必须逐个过）

> **先读这条：这类异常的报错形态与排查节奏。** 它们由 `Build()` 直接 `throw new ArgumentException`，**不是**完整性检查——没有"逐类型错误汇总"，也不带文件名行号，只有一行，例如：
>
> ```
> Unhandled exception. System.ArgumentException: 无法获取Xxx.Client的public或protect internal且无参的构造函数,请为其配置构造函数.
> Unhandled exception. System.ArgumentException: 无法为District的属性Subordinates配置关联引用,请检查是否为此属性关联引用对应的关联型(...). (Parameter 'Subordinates')
> ```
>
> 由此带来的三条实操结论：
>
> 1. **一次校验只能暴露一个**这类异常——修完重跑才看到下一个。**每轮只前进一步是正常的**，不是配置写法有系统性错误；
> 2. 异常原文里**通常已点名类型与属性**（`Xxx.Client`、`Yyy.Subordinates`）。先照着名字去查，**不要**根据"我刚改了什么"去猜；
> 3. 同一原因往往**整批命中**（例如 9 个类型全缺无参构造）。看到一条，先扫一遍同类类型，**一次配全**再重跑，比逐条试快得多；
> 4. 多包一起配时，还有两道**不来自 Build()** 的拦路：① C# 简单名冲突（`CS0104`，`Attribute` / `Sku` / `OrderItem` / `IGoods` 这类同名类型）→ 文件顶部写别名；② **`传入的XXX构造函数为空.`**——构造函数可见性没问题、参数类型对不上，通常是**同名但属于另一个包**的类型（实测 `InvoiceApplying(long)` 实为 `InvoiceApplying(string)`）。两条都属于"先查元数据再改"，见 `worked-examples.md` 范例十。

这两条在 `Build()` 阶段直接抛 `ArgumentException`，**不走完整性检查**——没有错误汇总，只有中断，排查成本比 §8 那些高得多。写配置时就要逐个核对。

- [ ] B8.1 **构造器这一项分两条，都要过**。

  **a. 每个结构化类型都要有可用的构造函数。** 推断会取**无参**构造函数，可见性按 `public`/`internal`/`private protected`/`protected internal` 优先，都没有时回退到第一个无参构造（含 `private`/`protected`）。一个无参构造都没有时，必须显式配置——**统一用 `HasConstructor(ConstructorInfo)`**：

  ```csharp
  cfg.HasConstructor(Ctors.Get<X>(typeof(long)))          // Ctors 内部已带 Public | NonPublic
      .Map(p => p.XxxId)                                  // 逐个参数绑定到成员
      .Map(p => p.第二项)                                  // 顺序必须与构造参数顺序一致
      .End();                                             // 没配完就 End() 会抛
  ```

  - 漏配 → `无法获取XXX的public或protect internal且无参的构造函数,请为其配置构造函数.`（实测：9 个类型先后全部触发）
  - 排查口径：**数一下类里有几个构造函数**。"私有字段 + 仅用于重建的带参构造"这种 DDD 写法会让**整批类型**同时命中，不是个别现象。
  - `GetConstructor` 少了 `BindingFlags.NonPublic` 会取回 `null`，接着报另一条 `传入的XXX构造函数为空.`——看到这条先回头查标志和参数类型表。
  - [ ] **B8.0 构造器只用 `HasConstructor(ConstructorInfo)`**：全文搜一遍 `HasConstructor(`，确认没有 `HasConstructor(() => ...)`、`HasConstructor(IInstanceConstructor)`、`HasConstructor<T>(...)` 这类**委托重载**。委托版绕过类内构造函数与参数管道（`Map` 队列、`End()` 校验、继承参数对齐），配错了不报错、只静默改变行为，属**不推荐使用**（见 `api-reference.md` §2.2）。

  **b. 每个属性都要能被赋上值。** 属性要么有**被接受的 setter**，要么被 `Map` 成构造参数。**"类型有无参构造"只解决 a，不解决 b。**

  | setter 可见性 | 算不算"有设值器" |
  |---|---|
  | `public` / `internal`（`IsAssembly`）/ `protected internal`（`IsFamilyOrAssembly`）/ `private protected`（`IsFamilyAndAssembly`） | **算** |
  | 纯 `protected`（`IsFamily`）/ `private` | **不算** |
  | 没有 setter（只读自动属性、表达式体属性） | **不算** |

  - 不满足时报 `{类型}的属性{名}没有设值器,且没有在构造函数中使用.`（主键版本是 `实体{名}的键属性{名}没有设值器...`，见 `inference-and-validation.md` §8 的 3 / 4 / 5a）。
  - **典型的漏判**：类型有 `public Xxx()`，于是认定"构造器这项没问题"，但类里几个属性只有 getter → 必须**改用带参构造**把它们 `Map` 进去（`HasConstructor(ConstructorInfo)` 会覆盖推断选中的无参构造）。
  - 只读属性**不限于主键**：非主键的只读属性同样要 `Map`。
  - 外部包类型上大量属性是 `internal set`/`protected internal set`——按上表**算**有设值器，不要因为从外部程序集访问不到就误判成只读。
  - `Map` 多写几个会被**静默忽略**（`ParameterConfiguration.Map` 在参数队列为空时不做事），少写则 `End()` 抛 `还有参数没有配置，不能返回.`——两头都不会给出"你写错了"的清晰提示。
  - [ ] **B8.1a 带参构造的每个参数都已按"构造函数体里的赋值"绑定**，不是按参数名猜的。逐个参数核对：
    - 证据优先级：**构造函数体赋值语句 > 参数名与属性名同名 > 参数类型 + 只读属性集合 > XML 注释**。`<param>` 注释**只能旁证、不能作为绑定依据**（注释不参与编译，Obase 也从不读它）；
    - **改名参数是常态**：`public Person(long personId, ...) { PersonId = personId; }` → 要 `Map(p => p.PersonId)`，不是 `MapDefault()`；
    - `Map` 的**调用顺序必须与构造参数位次一致**——顺序错了**不报错**，只会把值绑到错的成员上（类型相同时完全静默）；
    - 核对"参数个数 == `Map` 调用次数"：少一个 `End()` 报错，多一个**静默忽略**。
  - [ ] **B8.1b 不要用 `MapDefault()`**。它拿**参数名**当元素名（`ParameterConfiguration.cs:130`），参数名与属性名不一致时一条都绑不上，实测报 `的属性{名}没有设值器,且没有在构造函数中使用.`（连带主键版本）。一律写 `Map(p => p.属性名)`。
  - [ ] **B8.1c `Map(...)` 只绑本类型的标量/复杂类型成员，不得绑关联引用或关联端。** 这是框架的**确定性限制**。逐个检查每个 `Map(p => p.Xxx)` 里的 `Xxx`：
    - 若 `Xxx` 在模型里是 **`AssociationReference`**（导航属性）→ **6.5.5 起在 `Map` 当场抛 `ArgumentException`**：`类型{X}的构造函数参数{参数}不能绑定到{成员}：该属性的类型{Y}是已注册的结构化类型…`；**6.5.5 之前则是配置期静默、到 `Build()` 抛裸 `NullReferenceException`**。两个版本都必须删掉这个 `Map`，关系改用 `AssociationEnd + HasMapping + AssociationReference` 配；
    - 若 `Xxx` 是 **`AssociationEnd`**（显式关联型上的端属性，如 `ProductCategory.Product`）→ 报 `[ODM]{类型}的关联端{端名}没有设值器.`；6.5.5 起该消息会**追加**`（注意：该元素被配置为构造函数参数{参数名}，请检查HasConstructor(...).Map(...)是否误绑了关联端…）`，同样改为走端配置；
    - 特别警惕 **`MapDefault()`**：它拿构造参数名直接当元素名（`ParameterConfiguration.cs:130`），参数名撞上导航属性名时 6.5.5 之前静默绑到关联引用、**6.5.5 当场抛错**（`Parameter 'parameterName'`）。
    - 判据：`Xxx` 的类型若是**已注册的实体型/显式关联型**，就不是该进 `Map` 的成员；该成员应是"简单属性"而非"关联引用/关联端"。
    - ⚠ **6.5.5 的新校验是"尽力而为"的**（元素配置项尚未建好时会放行），所以**不能靠跑校验发现误绑**，这一项必须人工逐个看。
- [ ] B8.2 **每个关联端类型都已注册**。逐个关联型/隐式关联对照端类型与 `Entity<T>()` / `Association<T>()` / `Complex<T>()` 名单；缺一个就是 `XX未在模型中注册.`。
  - **顺序救不了**：`Ignore<T>()` 在 `Build()` 第一步执行，会把已注册的同名类型一并移除，"先 `Entity<T>()` 再 `Ignore<T>()`"同样报错。
  - **领域类引用了外部包类型时的判断口径**：先问"它是不是某个关联端"，是就必须注册；只有"既不独立成表、也不当端"的外部类型才 `Ignore`。拿不准时**不忽略**更安全——顶多多一张表，不会让建模失败。
  - [ ] **B8.2a 隐式关联的端，`Entity<T>()` 必须写在 `Association()` 之前。** `AssociationEnd<T>()` **在调用那一刻**校验注册表，写反了当场抛 `{端类型}类型还未注册,不能参与构建隐式关联.`（`ImplicitAssociationConfigor\AssociationConfiguratorBuilder.cs:114`），**不是** `Build()` 阶段。逐个 `Association()` 检查：它用到的每个 `AssociationEnd<T>()` 的 `T`，在此之前是否已有 `Entity<T>()`。
    - 显式关联型（`modelBuilder.Association<TAssociation>()`）的端**不受此限**——实测两端都未注册也能通过；但同一类型既作隐式关联端又作显式关联端时，按隐式关联那条办理。

### B8.5. 注册顺序（两条硬依赖，写配置前就要定）

- [ ] **B8.5a 隐式关联的参与方先注册为实体型**（同 B8.2a，这里是顺序维度的确认）：配置里所有 `Association()` 之前，其端类型的 `Entity<T>()` 必须已出现。
- [ ] **B8.5b 继承必须父类在前**。`DeriveFrom<TBase>()` **不校验**父类是否已注册（`StructuralTypeConfiguration.cs:1443-1450` 只做 `IsAssignableFrom`），问题拖到 `Build()`：
  - **6.5.5 起抛可读 `ArgumentException`**：`{子类}声明继承自{父类},但{父类}尚未在模型中注册…继承要求父类在前,子类在后.`——照着消息改即可；
  - **6.5.5 之前**：父类完全没注册 → 裸 `NullReferenceException`，堆栈在 `ModelBuilder.GetDerivingConcreteTypeValue`；子类先配、父类后配（两边都配齐）→ 同样抛裸 NRE，但更早，堆栈在 `Utils.GetDerivingConfigChain`（`HasConcreteTypeSign` 那一行）；
  - 正解：父类配完整（含 `HasConcreteTypeDiscriminator` + **自身** `HasConcreteTypeSign`）之后再写子类；`A→B→C` 严格逐级。
  - 若父类已注册但**自身没配判别值**，6.5.5 报 `{类型}存在派生类型,作为基类型却没有配置具体类型判别值…`（6.5.5 之前是裸 NRE）→ 给父类补 `HasConcreteTypeDiscriminator` + `HasConcreteTypeSign`。
- [ ] **B8.5c 不要依赖自动排序**。`ModelBuilder.Build()` 会按"复杂类型 0 / 实体型继承链深度 +1 / 关联型 50"重排（`ModelBuilder.cs:302-305`），但它排的是**构建次序**、不改注册时刻；同分项（都是无继承的实体型）之间的先后取决于字典遍历顺序，**无任何保证**。
- [ ] **B8.5d 拆分到多个静态类时，入口的调用次序就是注册次序**。`OdmConfiguration.Configure` 必须按固定顺序调：**被其他类型引用的实体型 → 继承链（父先子后）→ 复杂类型 → 显式关联型 → 隐式关联**。

### B9. 继承链（只有配了 `DeriveFrom` 才需要）

- [ ] B9.0 **先判"该不该配继承"，不要默认不配**：基类被任何属性引用（是关联端）、或要求查父类时混查子类、或基类带导航且有多个子类 → **能对齐就配**（实测 `Order` 族 + `Content` 族配完：关联型 46→33、表 44→36）。只有"单个子类 + 基类不被引用"（`Version`→`FileVersion`）才保持 TPC。
- [ ] B9.1 **构造器对齐**：链上每一级都配了 `HasConstructor`，且**个数相同**、**第 i 位绑定元素的 CLR 类型相同**；参数绑的是属性元素（不是接口属性、不是关联引用）。任一级不满足时，选的是"整条链不配继承"，而不是硬凑。
- [ ] B9.1b **走一遍"0 参通道"**：带参构造逐位对不齐时，看每一级是否都有无参构造（纯 `protected` 也算）——全都显式 `HasConstructor(Ctors.Get<T>()).End()` 就构成 0 == 0 的对齐，实测 `Content` 一族 6 个类型靠这条成立。**别因为"带参构造对不上"就放弃继承**。
- [ ] B9.2 **判别器成对**：每个有派生类型的类型都调了 `HasConcreteTypeDiscriminator("<字段名>")`，且全链**字段名一致**；每个类型（含抽象基类）都调了 `HasConcreteTypeSign(...)`，值**互不重复**（抽象类型给哨兵值）。
- [ ] B9.3 **同表**：链上所有类型的 `ToTable` 是**同一个表名**（否则报"映射表与父类不一致"）。
- [ ] B9.4 **创建顺序**：父类的 `Entity<TBase>()` 先于子类的 `HasConcreteTypeSign` 执行——把配置拆成多个静态方法时，注意 `Configure` 里的调用顺序（否则抛 NRE，见 `inference-and-validation.md` §10.4）。
- [ ] B9.5 **子类当关联端时显式映射**：端类型是继承链上的子类时，该关系必须写成显式 `Association()` + 端上逐个 `HasMapping`。**只给子类补 `HasKeyAttribute` 修不了**——实测 `CargoOrder` 已配 `DeriveFrom<Order>()` + `HasKeyAttribute(p => p.Code)`，`Packages`/`ReceiverDistrict` 仍报 `关联端End1没有映射` + `标识属性Code应有且仅有1个映射,实际有0个`，改成显式关联后立刻通过。
- [ ] B9.6 **父类集合属性只配一次**：`Order.OrderItems` 这类声明在父类上的集合引用，只在父类这一对上建**一条**关联，没有按子类重复建。
- [ ] B9.7 子类独有字段**没有**被设成非空（`HasNullable(false)`），否则插入其他子类时会被置空。

---

## C. 实际校验（不连数据库）

> **分段验证（类型多/包多时）**：若按 A0 定了分层方案，这里**逐层放开**入口 `Configure` 的调用、每层跑一次校验，错误会收敛到刚放开的那一层。**最后一层放开后必须再跑一次全量校验**——这是唯一能宣称"通过"的那一次，之前每层的结果只用于定位。

### C1. 编译

配置代码必须先能编译：

```
dotnet build <解决方案或项目路径>
```

编译错误通常暴露：属性名拼错、类型未引用、方法名或参数写错。

### C2. 用 `OdmValidator` 强制跑完整性检查

`OdmValidator` 是 Obase 自带的校验基类：它**强制开启完整性检查**、建造模型，并在失败时把错误字典拼成可读文本。不需要数据库连接。

> **验证器的五条行为边界**：
>
> | 行为 | 影响 |
> |---|---|
> | **`Validate()` 每次新建 `ModelBuilder` 重新建模**，上次结果不影响下次 | 可以反复调用、可直接在单元测试里断言（与 `Build()` 在 6.5.5 起缓存模型不同） |
> | **执行完 `CreateModel` 后强制开启完整性检查** | 即使共用配置里调了 `HasIntegrityCheck(false)`，验证时照样检查——**别指望用它在验证器里关检查** |
> | **只捕获 `IntegrityCheckFailException`**，其它异常直接抛出 | 构造器缺失、`Map` 误绑之类的建造期 `ArgumentException` 会原样冒出来（6.5.5 起带明确说明），不会变成 `IsValid=false` |
> | **`Ignore` 与上下文配置提供器表现完全一致，照常生效** | 两者用的是同一个 `ModelBuilder`：被 Ignore 的类型不会进入模型。**共用注册代码里的 `Ignore` 调用应当保留，不要为了让验证通过而删掉**——删掉反而会使验证的模型与实际使用的模型不一致 |
> | **⚠ 不会自动加载扩展构件** | 上下文配置提供器会扫描 `Obase.Odm.Annotation` / `Obase.LogicDeletion` / `Obase.MultiTenant` 等程序集里的 `IAddonRegister` 并注册到建模器，**验证器不会**。模型若依赖这些扩展对建模管道的介入，验证时的模型会与真实上下文不同 → 在 `CreateModel` 里自行调用 `ModelBuilder` 的 `Use` 系列方法注册所需扩展 |

> **⚠ 被 `Ignore` 的类型若仍被已配置类型的属性引用，那条属性会被静默丢弃**（既不建列也不报错），验证器与配置提供器**都是如此**，完整性检查**发现不了**这类漏配。所以 `Ignore` 之后要自己核对：原来引用该类型的属性还在不在模型里。

> 正因为验证器与配置提供器行为一致，「导航 `Ignore` 审计」（B7.9）在校验工程里读 `IgnoreList` 是可信的——读到什么就是真实模型里的样子。

**校验器直接调用交付的那个静态方法**——配置本体只有一份，校验与线上走同一段代码：

```csharp
using Obase.Core.Odm;
using Obase.Core.Odm.Builder;
using MyDomain.Infrastructure;

/// <summary>
///     用于校验某份 ODM 配置是否成立的验证器
/// </summary>
public class MyOdmValidator : OdmValidator
{
    /// <summary>使用指定的建模器创建对象数据模型。</summary>
    /// <param name="modelBuilder">对象数据模型建造器</param>
    protected override void CreateModel(ModelBuilder modelBuilder)
    {
        //直接调用交付的静态方法，不要在这里重抄配置
        OdmConfiguration.Configure(modelBuilder);
    }
}
```

调用并检查结果：

```csharp
var result = new MyOdmValidator().Validate();
if (!result.IsValid) throw new Exception("ODM 配置未通过完整性检查。");
```

> **6.6.0 起**：`ValidationResult` 另有 `ToString()`，输出 JSON 摘要（`isValid` / `message` / `model` / `configuration` / `issues`），`issues` 已汇总完整性错误与重复配置等五类问题，可直接贴进交付报告。6.5.x 只有 `Message`，不要写这段。

- `IsValid == true` 时，`Message` 是对象数据模型的映射视图——**用它与 A 段的事实核对结果比对**，确认表名、字段名、关联端映射与预期一致。**但有盲区**：6.5.5 之前关联型自己的简单属性一个都不打印；**6.5.5 起已补上**（前提是该关联型被某个实体的关联引用导航到，否则整条不会出现在视图里——视图是顺着关联引用遍历的）。要精确核对属性清单、`obase_gen_fk_N` 列、`Elements`，用下面这段**模型探针**（`ModelBuilder` 只有 `ModelBuilder(ObjectContext)` 一个构造器，传 `null` 可用）：
  ```csharp
  //需要 using System.Linq; using System.Reflection; using Obase.Core.Odm; using Obase.Core.Odm.Builder;
  var builder = (ModelBuilder)typeof(ModelBuilder)
      .GetConstructors(BindingFlags.Instance | BindingFlags.Public | BindingFlags.NonPublic).First()
      .Invoke(new object[] { null });
  OdmConfiguration.Configure(builder);
  var model = builder.Build(null);
  foreach (var t in model.Types)
      Console.WriteLine(t.ClrType.Name
          + " attrs: " + string.Join(", ", t.Attributes.Select(a => a.Name + "->" + a.TargetField))
          + " elems: " + string.Join(", ", t.Elements.Select(e => e.Name)));
  ```
- `IsValid == false` 时，`Message` 是逐类型的完整性检查错误列表。

> **不要在校验器里粘贴一份配置副本。** 副本会与交付的配置漂移，"校验通过"就失去意义。副本只在**交付物本来就不是静态方法**（例如调用方只给了一段散在 `CreateModel` 里的代码、且不允许改动其结构）时才不得已使用，此时必须在交付报告里写明"校验的是副本"。

**建之前先扫一眼方案里有没有能"跑一次"的工程**（纯类库解决方案很常见——A/B/C 都是 `TargetFramework=net10.0` 的类库，解决方案里一个 exe 都没有）：那种情况下**在交付目录之外**建一个临时控制台工程（例如 `<方案根>/.odmvalidation/<项目>Validation`），只引用 `Obase.Core` + 要校验的项目，`Main` 里跑一次 `Validate()` 打印 `IsValid` 与 `Message`。这类临时工程**不纳入调用方的解决方案**，报告里注明"校验工程为临时工程"。

校验工程放哪儿（按方案现状选，不要无谓新建）：

| 方案现状 | 校验器放哪 |
|---|---|
| 已有测试工程 | 写成一条测试用例（推荐，能随 CI 复跑） |
| 没有测试工程、但有可运行的入口工程 | 放在入口工程里，`dotnet run` 时跑一遍 |
| 什么都没有 | 与 `<领域项目>.Infrastructure` 同级建一个最小控制台工程，只引用 `Obase.Core` + Infrastructure 项目 |

> 校验工程与被校验的静态类是**两样产出**：调用方没有上下文配置类时，新建的 `<领域项目>.Infrastructure` 里只放**配置静态类**与**校验工程**，`ContextConfigProvider` 子类由调用方自己建立（接法见 `output-conventions.md` 的「输出约定」）。

> 可运行的完整样例见本技能仓库的 `examples/validation-sample`：它用官方文档里的班级/学生/教师模型
> 演示了 `dotnet run` 一次就完成校验，且只引用 `Obase.Core`、不连数据库。

### C2.1 让"通过"这件事可信：两个必做的动作

**① 别被增量构建骗了。** 以下几种情况 `dotnet build` 会**跳过重新编译**，于是你跑的还是上一版的 DLL，看起来"改了也通过"：

- 用脚本改文件时保留了旧 `LastWriteTime`（例如 `Move-Item`/`Copy-Item` 恢复备份、某些 `-NoNewline` 重写）；
- 先 `build` 失败、后 `dotnet run --no-build`——它用的是**上一次成功**的产物。

所以**每次拿到"通过"前后都要确认编译真的发生了**：改动后跑 `dotnet build -t:Rebuild`（或删 `bin/obj`），并且 `dotnet run` 不要带 `--no-build`。改完配置后再跑一次、看到 `IsValid == true`，才算数。

**② 做一次负向验证，确认校验器真在拦。** 一次"顺利通过"不能证明校验器在工作——可能它压根没跑完整性检查。故意破一个**推断不出来的**配置（例如把某个 `HasKeyAttribute(p => p.QuotationNo)` 注释掉；挑 `id`/`code` 命名的属性没意义，推断会自己补上），重跑，应当看到 `实体X未配置主键,请为实体指定主键属性.`；确认后再改回来、重新 `-t:Rebuild` 跑绿。这一步只要两分钟，能挡住"校验形同虚设"这类最危险的假绿灯。

### C2.2 用 PowerShell 驱动构建/校验时，别让"退出码与输出"骗了你

本技能的验证动作几乎都在终端里跑（`dotnet build` / `dotnet run` / `Select-String` / 管道筛选），而**这几层每一层都可能把失败伪装成成功**。下面每一条都是实测踩过的。

**① 只看退出码会误判——`$?` 只反映"最后一条命令"，而管道会把失败吞掉。**

| 写法 | 实际效果 |
|---|---|
| `dotnet build` | 编译错误时 `dotnet` **确实返回非 0**，但错误文本在 **stderr**，`2>&1 \| Out-Null` 之类一过滤就看不见 |
| `dotnet build 2>&1 \| Select-String -Pattern "error"` | 管道最后一段是 `Select-String`（成功），`$?`、`$LASTEXITCODE` 都可能是 0；**只看到退出码就会判定"通过"** |
| `dotnet run ... \| Select-Object -First 3` | `Select-Object -First` 拿到 3 行就**关闭管道**，程序被提前杀掉（可能 `[exit code: 1]`），剩下的输出根本没打印 |
| `dotnet build ... \| Select-String -Pattern "error" \| Select-Object -First 5` | 同上：`stack overflow`、真正的报错行可能在截断之后 |

**做法：先让命令完整跑完、把结果落盘，再单独读文件。** 每一步都显式打印退出码，并且**不要用 `Select-Object -First` 截断**：

```powershell
#✅ 推荐：落盘 + 显式退出码 + 明确成功标记
Set-Location $projDir
dotnet build -t:Rebuild -v q --nologo 2>&1 | Out-File build.log -Encoding UTF8
"BUILD EXIT=$LASTEXITCODE"
Get-Content build.log | Select-String -Pattern 'error|个错误'      # 读文件，不再与 dotnet 抢管道
if ($LASTEXITCODE -ne 0) { 'BUILD FAILED'; Get-Content build.log }

#✅ 校验：输出落盘后只取前两行
dotnet run --no-build 2>&1 | Out-File run.log -Encoding UTF8
"RUN EXIT=$LASTEXITCODE"
Get-Content run.log -TotalCount 2                              # IsValid = ... / 实体型数量
```

**② 中文输出 + 编码，会让"没有报错"变成"看起来没有输出"。**

- `dotnet build -v q` 的成功信息是中文（`已成功生成。` / `0 个错误`），**用英文 `error`/`succeeded` 去 grep 永远是空的**，看着像"没输出"；Windows PowerShell 的默认代码页还可能把中文变成乱码，于是匹配不上。做法是**同时匹配中英文**（`error|个错误`）、并且把输出用 `Out-File -Encoding UTF8` 落盘后用读文件的方式看；
- 同理，`Select-String -Pattern '关联引用'` 这类**中文关键字匹配**在编码不对时永远 0 命中——**命中 0 条不代表没有**。先 `Get-Content -TotalCount 5` 看一眼文件内容对不对。

**③ `Get-ChildItem -Include` 必须配 `-Recurse`，否则静默返回空。**

```powershell
#❌ 返回空，且不报错——于是得出"这个包里没有 XML 文档"的错误结论
Get-ChildItem $dir -Include *.xml
#✅
Get-ChildItem $dir -Include *.xml -Recurse
#更稳：直接 Glob
Get-ChildItem "$dir\*.xml"
```

**④ `-replace` 的右操作数是 PowerShell 的转义规则，别写成 C#/正则习惯。**

- 实测踩过：把 `\r\n` 之类转义序列直接写进 `-replace` 的**单引号**右操作数时，它在 PowerShell 里是**字面字符**、不会被解释成换行，于是拼出来的 csproj 里出现反引号加字母的垃圾文本，`dotnet` 报 `MSB4067: 无法识别元素 <Project> 下面的元素 <#text>`；改成双引号又会把 `$` 当变量展开。**两头都不对，说明这个活就不该用 shell 干**；
- **改文件优先用编辑器的"按原文替换"能力**，不要用 shell 拼 XML；实在要用 `-replace`，就用单引号包右操作数并**改完立刻 `Get-Content` 回读验证**。

**⑤ 后台跑出来的"空字符串"不是结论。**

`dotnet run`、`dotnet build` 在管道里偶尔返回**完全空的 stdout**（尤其是被 `Select-Object`、`2>$null`、`| Out-Null` 处理过之后）。**空输出不等于命令没跑，也不等于没有错误**——一律看 `$LASTEXITCODE` + 落盘的日志文件，二者缺一不下结论。

**⑥ 校验结论永远以"落盘日志里的那一行"为准。**

判定通过的唯一依据是日志文件里的一行 `IsValid = True`（或 `IsValid = False` + 完整错误清单），**不是**"命令没报错"、也不是"我一眼扫过去没看到红色"。而且这一行必须来自 **`-t:Rebuild` 之后**的产物（见 C2.1）。

**⑦ 一次性把"跑"和"看"分开。** 一个命令里既改文件、又构建、又运行、又 grep，出问题时无法判断是哪一步失败的。**改文件 → 构建（看 EXIT）→ 运行（看 EXIT）→ 读日志**，四段分开，每段都有明确的成功判据。

### C3. 若校验无法执行

没有可运行的项目或无法编译时，**明确说明**校验未执行，并逐条走完 A、B 两段作为替代。不要默认配置是对的。

### C4. 校验通过后：组织交付报告

`IsValid == true` 之后，把 `Message` 里的映射视图**整理成两张表格**（不要把大段文本原样贴出来），连同交付文件清单一起交付。表格字段与组织方式见 `delivery-report.md` 的「交付时要报告什么」：

1. **结构化类型表**：类型 / 判出的类别 / 映射表 / 主键 / 自增；
2. **关系与关联端映射表**：关系 / 关联型名 / 落表 / 关联端 / 端主键 → 字段。

另需给出**交付文件的清单**（静态类、项目文件、校验工程）与**所引用的 Obase 包及版本**（每个包一行，并说明版本是沿用项目现有版本还是取自官方 NuGet 最新正式版；版本号取校验工程实际还原成功的那个）；目标是 B 类项目时，再加「配置对象来源」一节（见 D2）；**配置里用过 `Ignore` 时再加「忽略项清单」一节（见 D4）**。

表格数据**必须来自校验输出本身**，不要凭配置代码手写——手写就失去了"以校验结果为准"的意义。任何与预期不符的行都要单独说明。

---

## D. 报告格式：失败项、退回、确认与交付

这一节给出的格式对应五种情形：**失败项**（A/B 段检查不通过，见下）、**退回**（D1：模型编译不过，退回给提供者）、**确认**（D3：目标项目里没有领域类，先问调用方）、**交付**（D2：校验通过后报告里的"配置对象来源与外部包类型"一段）、**忽略项清单**（D4：配置里用过 `Ignore` 时必写）。

发现不通过项时，按下面这个样子输出，便于调用方直接修：

```
检查项：B3.4
类型/关系：UserRole 的关联端 Role
问题：Role 有联合主键 Code 和 TenantId，只配置了 HasMapping("Code","RoleCode")，遗漏 TenantId。
修复：
userRoleConfiguration.AssociationEnd(p => p.Role)
    .HasMapping("Code", "RoleCode")
    .HasMapping("TenantId", "TenantId");

检查项：B3.5
关系：Article 与 Category 之间的隐式关联
问题：ToTable("") 传入了空字符串，完整性检查会报"XXX未配置映射表"。
修复：改为 ToTable("Article")。
```

每条必须包含：**检查项编号 + 具体类型或关系 + 问题 + 可直接替换的修复代码**。不要只说"配置有问题"。

上面的示例**故意写成了错的**（`B3.4` 的修复代码会重复调用 `AssociationEnd(p => p.Role)`，而该调用每次都会**新增一个端**）。
真实报告里给出的修复代码必须遵守 `hard-constraints.md` 硬约束 1：先把端存进变量，再在同一个变量上反复配：

```csharp
var roleEnd = userRoleConfiguration.AssociationEnd(p => p.Role);
roleEnd.HasMapping("Code", "RoleCode");
roleEnd.HasMapping("TenantId", "TenantId");
```

若不放心，把修复代码连同配置一起丢进 C2 的 `OdmValidator` 跑一遍再交付。

若调用方坚持某条例外（例如确知推断规则与自己的场景冲突），如实记录该例外并说明依据，不要静默放过。

### D1. 编译不过时的报告格式

领域模型本身编译不过（A0 不通过）时，**不要往下走**，按下面这个样子把问题退回给提供者：

```
前置条件：A0（领域模型必须能编译）—— 不通过，未进入后续任何步骤

项目：<项目路径>
命令：dotnet build
结果：失败，<N> 个错误

错误明细：
1. NU1101 找不到包 <领域包名>
   位置：<项目文件>:14
   说明：<包源/版本/映射的实际情况>

2. CS0246 未能找到类型或命名空间名"Ticket"
   位置：Client.cs:65
   说明：被 1 中的包引用问题连带

请提供者：修复上述问题使项目可编译。
说明：在编译通过之前，本 Skill 不进行类型判定与配置编写。
```

要点：**给错误码、文件与行号、以及"为什么这属于提供者的问题"**；说明**为什么现在停下来**（编译不过就没有可信的输入）；不要附带"我先用替身顶上"这类替代方案——替代方案会换掉领域模型本身。

### D1-bis. 读外部包元数据的可行做法（XML 读不到、或要看成员形态时用）

两类信息要分开取：**注释**看 XML 文档文件；**能不能配**看元数据（DLL）。取元数据时有两个坑：

1. **`Assembly.LoadFrom` + `GetExportedTypes()` 在 PowerShell 里几乎必然失败**（`netstandard 2.1` / `System.Runtime 9.x` 解析不到），在 `dotnet` 里也会被**依赖链**卡住——只引 `MyDomain` 的程序集加载不到它依赖的 `Buying` / `Goods` 类型，会抛 `ReflectionTypeLoadException`。
2. **不要写"加载程序集再反射"的临时程序**：写它、修它的时间比直接读元数据长得多，而且失败时只得到 `TypeLoadException`，看不出类型本来是什么样。

**推荐做法：用 `System.Reflection.Metadata`（`PEReader` + `MetadataReader`）直接读文件，不加载程序集**，一次就能把类型、构造函数参数类型、属性的 setter 可见性、引用属性类型全部列出来：

```csharp
using System.Reflection.Metadata;
using System.Reflection.Metadata.Ecma335;
using System.Reflection.PortableExecutable;

foreach (var file in Directory.GetFiles(packageDir, "<领域包前缀>*.dll"))
{
    using var pe = new PEReader(File.OpenRead(file));
    var md = pe.GetMetadataReader();
    for (var i = 1; i <= md.TypeDefinitions.Count; i++)
    {
        var td = md.GetTypeDefinition(MetadataTokens.TypeDefinitionHandle(i));
        if ((td.Attributes & TypeAttributes.VisibilityMask) != TypeAttributes.Public) continue;
        //td.GetMethods()：只取 .ctor，读签名 blob 得到参数类型表
        //td.GetProperties()：读签名 blob 得到属性类型，读 Setter 的 MethodAttributes 得到可见性
    }
}
```

两条实测经验：**先按程序集分文件列全类型名**（`out.txt` / 控制台都行），再针对要配的类型逐个取细节——一次性打印全部 1000+ 成员反而看不清；**拿不准类型名时先列 `T:` 全表**（XML 里的类型清单往往比 DLL 里的少，`Buying` / `MTO` 这两个包就没有 XML）。
### D2. 配置对象来源与外部包类型的报告格式

目标项目里引用了当前项目之外的包时，交付报告里**必须**有这一段（对应 A11 / A12；B 类项目还必须带上 `delivery-report.md`
「交付时要报告什么」的 ⑤，即"为哪个包配、为什么是它"）。

> **目标项目是 B 类**（自身没有领域类、领域类全在调用方确认的那个包里）时，这一段**照写**：
> 第一节的"包"就是那个被确认的包；第一节下面再补两行——**该包是怎么确认的**（调用方的回答/出处）、
> **其余领域包为何未纳入范围**。

```
配置对象来源与外部包类型

一、直接引用的包（已配）
  包：<包名> <版本>          ← 来自 <PackageReference/ProjectReference>
    · <类型名>   判为 <实体型/显式关联型/复杂类型>   依据：<注释/命名>
    · <类型名>   ...

  ── 以下两行仅在目标项目是 B 类（自身没有领域类）时写 ──
  · 配置对象来源：为 <包名> 配置，经调用方于 <时间/出处> 确认；
    目标项目自身没有领域类，候选包中的 <其他包> 未纳入本次范围（需要时另行提出）。

二、传递展开进来的类型（已配）
  <类型名>（来自 <包名>）  ← 由 <上层类型>.<属性名> 引入，展开第 <N> 层
    · 判为 <类别>   依据：<注释/命名>

三、未配的外部包类型
  <类型名>（来自 <包名>）—— 不在本次范围内；需要时请提出

四、判断依据的可靠性
  注释来源：<本地包 XML 文档文件 / 源码包或符号包 / 官方源码仓库（版本是否吻合）/ 仅 DLL 元数据 / 反编译 / 未获取>
  ← 逐条列出"注释没有直接支撑、靠硬判得出"的判定（有就写，没有才写"无"）：
    · <类型名>：注释只写了"××",未说明它就是主键 → 按 <类名>id 命名规则暂判主键为 <属性名>
    · <类型名>：注释未说明实体/关联之分 → 按"引用了两个实体型且无自有标识"暂判为显式关联型
  请核对以上几条。
```

**"四、判断依据的可靠性"的判定口径是"注释有没有直接支撑这个结论"，不是"有没有注释"。** 注释写着"获取联系人ID"，并不等于它说了"这是主键"——那仍是硬判，要列出来。所以：

- **全部关键判定都由注释直接写明的**，才可以写"注释已直接支撑全部判定，无需核对"；
- 只要**有任何一条**判定是硬判的（主键是谁、实体型还是关联型、是不是关联端，都算），就要逐条列出，**哪怕涉及的属性和类型都有注释**；
- 部分有、部分没有，同样要写，并指明是哪些。

**别把"包源里没有源码仓库/符号包"等同于"拿不到注释"**：包自带的 XML 文档文件（`lib/<tfm>/<包名>.xml`）通常就在本地包目录里，它是**第一顺位**的注释来源，且与包版本严格对应。用官方源码仓库时要注意**版本漂移**，并在报告里写明仓库版本与包版本是否吻合。

### D3. 目标项目里没有领域类时的提问格式

目标项目是 B 类（自身没有领域类、只引用领域模型包）时，**在动手之前**按下面这个样子向调用方确认（对应 A0-2）：

```
需要确认：为哪个包配置

目标项目：<项目名>（<项目路径>）
  判断依据：项目源码里没有领域类型（只有 <ContextConfigProvider 子类 / 空配置骨架 / DI 注册>），
            待配置的类型全部来自它引用的包。

该项目引用的候选包：
  1. <包名> <版本>   ← 来自 <PackageReference>
     包内可见的领域类型：<类型A、类型B、…>（读的是本地包目录里的 XML 文档文件；只有元数据时写明"仅见类型名"）
  2. <包名> <版本>
     包内可见的领域类型：<…>

请确认：
  a) 为上面哪个包做配置？（只有一个候选包时也请确认，避免配错对象）
  b) 若引用了多个领域包，是只配其中一个，还是全部都要配？全部要配时请给出优先级/顺序。
  c) 配置代码落到哪个项目？（本项目直接承载，还是新建 <领域项目>.Infrastructure）
```

**发出这个问题之后停下来等回答**：不要挑一个包先配、也不要"先配一版占位等确认"。多个领域包通常对应不同业务上下文，基于错误的包产出的判定与配置没有复用价值。

**候选包要连同"直接引用包的传递依赖"一起列**：目标项目常常只直接引用**一个**领域包，而它依赖 4~5 个同级领域包（实测：某项目直接引用一个领域包，其传递依赖还有 `Authentication` / `Buying` / `Common` / `Goods` / `MTO` 五个）。这些包的版本**可能与解决方案里别处引用的同名包不同**（同一个 `Authentication` 在不同项目里分别解析为不同的预发布版本），而"能展开到哪些类型"完全取决于这组版本，所以提问里要写清依赖清单。

**同时把"方案里已有的 `<领域项目>.Infrastructure`"作为默认答案摆出来**（解决方案里已经有这个目录时，基本就是调用方留的配置落点），比开放式地问"配哪个"容易得到明确答复。

拿到回答后，把确认结果写进交付报告（该包按"直接引用的包"处理，其余包如未纳入范围则在"未配的外部包类型"里说明）。

### D4. 忽略项清单的报告格式

配置里出现过 `Ignore` 时，交付报告必须有这一节（对应 `delivery-report.md`「交付时要报告什么」③-ter）。**目的不是自我辩解，而是让调用方能逐条审阅"哪些关系被丢掉了、为什么、能不能接受"**。

```
五、忽略项清单

关系数：领域里应有 60 条关联关系 → 模型里实际 59 条关联引用（差值 1 条，对应下表第 1 行）

| 对象 | 忽略方式 | 原因类别 | 具体理由 | 影响 |
|---|---|---|---|---|
| Order.Buyer | 属性级 | ② 无端可绑 | 类型是接口 IBuyer，接口没有可绑定的关联端，反射建模也无法确定它对应哪张表 | ⚠ 丢关系：订单→买家导航不可用；外键值仍可由 Order.BuyerId（简单属性）承载 |
| OrderItem.FinalPrice | 属性级 | ① 只读计算 | `public double FinalPrice => Amount * UnitPrice;` 无 setter、不在构造器参数里 | 无关系损失；该值不落库，可由 Amount/UnitPrice 计算 |
| SomeViewObject | 类型级 | ③ 已接受 | 视图 DTO，只用于前端展示，调用方确认不持久化 | 无；未被任何已配置类型的属性引用，无连带丢弃 |

审计输出（B7.9 的 IgnoreList 扫描）：
  ⚠ 导航可能被 Ignore 丢失: Order.Nav -> Target（模型里没有同名关联引用）
  提示 Ignore 与显式绑定并存: InvoiceRequest.Orders -> ProductExpressOrder（模型里仍有同名关联引用；关系未丢，Ignore 抑制默认推断，需确认后保留）
  （其余命中均为上表已列出的项；没有命中时写"审计输出为空"）
```

三条硬要求：

- **每一行都要能独立核对**："具体理由"必须落到该成员的声明形态、指向的类型或报错原文上，不能写"无法建模""配不出来"这类结论；
- **`⚠ 丢关系` 的行要单独给一句结论**：这条关系是"调用方确认可放弃"还是"暂时没有替代方案"，两种情形调用方的处置完全不同；
- **差值对不上就是没查完**：关系数差值和清单条数必须能一一对应。`IsValid = true` 不能拿来证明关系没丢——实测判反的配置照样通过，关联引用从 59 条掉到 55 条，而那 4 条正是被 `Ignore` 掉的导航。

### D5. 冗余配置清单的报告格式

配置里出现过重复/覆盖/并存时，交付报告必须有这一节（对应 `delivery-report.md`「交付时要报告什么」③-quater）。**这一节的价值是告诉调用方"模型和你以为的不一样"**——重复配置一条错都不报，但会让模型少一个类型、多一条没人用的关联型。

```
六、冗余配置清单

| 形态 | 对象 | 框架行为 | 实际后果 | 处理 |
|---|---|---|---|---|
| 同一入口重复 | DupCustomer | Entity<T>() 调了 2 次，返回同一实例 | 后写的 ToTable("dup_customer_2") 覆盖先写，最终表名 dup_customer_2 | 已删掉第一处 |
| 隐式关联块重复 | DupCustomer/DupOrder | 端标签相同的块写了 2 个，模型里出现 2 条关联型 | 先写的 ImplicitAssociation_DupCustomer_DupOrder<>1 被导航引用 0 次（孤儿，映射表 DupOrder 仍会被补外键列） | 已删掉重复块，保留一块 |
| Ignore 与配置并存 | DupOrder | Ignore<T>() 之后仍建了配置项 | 配置静默失效，模型里没有该类型 | 已删除配置项（该类型不需要建模） |

审计输出（配置期 + 模型期）：
  ⚠ 隐式关联块重复: 端标签 DupCustomer/DupOrder 写了 2 次
  ⚠ 孤儿隐式关联型: ImplicitAssociation_DupCustomer_DupOrder<>2（映射表 DupOrder）
  （没有命中时写"审计输出为空"）
```

三条硬要求：

- **"框架行为"与"实际后果"必须分两列写**：只写"重复了"调用方无法判断要不要改；
- **覆盖类重复要写出"最终生效的是哪一处"**（后写的表名/映射/字段名），这是调用方核对 DDL 的唯一线索；
- **孤儿关联型必须写出映射表名**：开启结构映射时它照样会被补外键列、建索引，不说清楚调用方会对着多出来的列发懵；
- **同端标签多块不一定进冗余表**：若每个 `ImplicitAssociation_*` 都被各自导航引用（例如两对不同的导航属性），在表外注明"经模型核对为合法多条隐式关系，保留"；`ToString().issues` 的「隐式关联重复」只是提示，`issues` 里的「孤儿关联型」也可能包含业务上无需导航的显式关联型。
