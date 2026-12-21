# 硬约束（完整版）

> 本文件是 `SKILL.md`「关键硬约束速览」对应的完整版本（原「先记住四条硬约束」），包含每条规则的源码行为、实测依据与例外。**开始写配置之前必读**；`SKILL.md` 只保留速览，本文件不删减任何原文。

## 先记住四条硬约束

违反这四条必然导致建模失败或行为错误，其余细节都可以查 references。
**另有两个前置停止条件同样优先于下面四条**：「第 0 步（领域模型必须能编译）」与「第 0 步附则（目标项目里没有领域类就先问清给哪个包配）」——那两处不通过，四条硬约束根本轮不到执行。

1. **隐式关联的 `modelBuilder.Association()` 每次调用都返回一个全新建造器**；`Entity<T>()`、`Association<T>()`、`Complex<T>()` 反复调用返回**同一个**对象。
   → 不要把两条不同的隐式关联配到同一个变量上，也不要指望重复调用 `Association()` 拿到同一个建造器。
   同理 **`AssociationEnd<T>()` 每调一次就新增一个关联端**：同一个端要配多次（配映射、配关联引用、配延迟加载）必须先把返回值存进变量再复用；对同一个类型连写两遍 `AssociationEnd<T>()` 会得到**两个端**，不是"同一个端配两次"。
2. **隐式关联至少要有两个关联端**才能建成（`AssociationEnd<T>()` 至少调两次）。
3. **`HasKeyIsSelfIncreased(true)` 只对单一主键有效，且主键类型须是 `short`/`int`/`long`/`ushort`/`uint`/`ulong` 之一**。联合主键不能自增；`string` 主键不自增。反过来：**只有一个 `int` 或 `long` 主键且你没显式调用 `HasKeyIsSelfIncreased` 时，Obase 会自动把它推断为自增**——业务上不该自增就必须显式写 `false`。
4. **推断只在"没有显式配置"时生效**，显式配置永远优先。所以配置的目标不是"写全"，而是**只写推断不出来的那部分**。

**另有四条同等级、但只在特定场景才触发的硬约束**（写过配置的人几乎都在这里栽过，命中时按硬约束对待）：

- **继承是显式开关，不是注册出来的**：只有调用了 `DeriveFrom<TBase>()` 才是继承；没调用的子类只是普通实体型，会**把父类的属性全部落进自己那张表**（`_derivingFrom == null` 时反射建模不跳过继承属性）。**判定的方向不是"默认不配"，而是"能对齐就配"**（实测两个族：关联型 46 → 33、表 44 → 36）。对齐有两条通道：**带参构造逐位对齐**（每级同个数、第 i 位元素类型相同），或 **无参构造 0 == 0 对齐**（每级都显式 `HasConstructor(Ctors.Get<T>()).End()`，纯 `protected` 的也算）。两条都过不了才按"每个具体类一张表"配。详见 `references/advanced-configs-modeling.md` §1.1 与 `worked-examples.md` 范例十二。
- **基元类型的集合属性（`string[]`、`List<string>`、`float[]`）默认不进模型**：`AsElement` 只看属性类型本身（`List<string>` 不是基元类型），`FindConfiguration(string)` 也是 null，于是该属性被静默丢弃、连列都不会建。要存就必须显式 `Attribute(p => p.X, typeof(string)).UseSerializer<T>(new ...)`，详见 `references/advanced-configs-modeling.md` §5。**这条只针对元素类型是基元类型的集合**；元素类型是实体型的 `List<District>` / `District[]` 是合法的关联引用（见 ③-bis 自关联），不受此条影响、也不会被丢弃。
- **纯 `protected` 的无参构造：推断实测也会选中它，但显式配置更稳**。源码 `DefaultTypeAnalyzer.Configurate`（`DefaultTypeAnalyzer.cs:57-104`）的循环里，"首个无参构造"会先被暂存（`isFirst`），随后那串可见性判断只决定"要不要继续换成后面的候选"——纯 `protected`（`IsFamily`）**不在那串判断里，因此保留下来的正是被暂存的那个**。实测：只有 `protected T()` 的类型，不写任何构造器配置也能 `Build()` 通过。**但不要依赖这个"恰好"**：它依赖"纯 protected 无参构造是唯一/第一个候选"这一前提，一旦类里还有 `public T(int)` 之类的重载、或候选顺序变化，行为就不再直观。所以实测过的做法仍然保留为**首选补救**：`cfg.HasConstructor(Ctors.Get<T>()).End()` 显式钉住那个无参构造（0 个参数，不用 `Map`）。实测 `DisplayCategory`/`ImageGroup`/`Thirdparty`/`Voice`/`LogisticsCompany`/`MTO.OrderItem` 六个类型都只有纯 `protected` 无参构造，全部靠这一行通过。详见 `constructors.md`「构造器与构造参数：推断能做什么、不能做什么」。
- **配置构造器一律优先 `HasConstructor(ConstructorInfo)`，委托重载不推荐使用**。凡是要显式配构造器，都写成 `cfg.HasConstructor(Ctors.Get<T>(typeof(...))).Map(...).End()`；**不要用** `HasConstructor(Func<TStructural>)`、`HasConstructor(IInstanceConstructor)`、`HasConstructor<T>(...)` 等委托重载——它们绕过类内构造函数与 Obase 的构造参数管道（`Map` 队列、`End()` 校验、继承参数对齐检查），配错了**不报错**、只静默改变行为。详见 `configuring.md`「三个必查项 ①」与 `references/api-reference.md` §2.2。
- **类型多/包多时，分段配置与验证**：建造期异常是"抛第一个就停"，**全量配完再验证等于串行往返**。按**依赖方向拓扑分层**（入度为 0 的先配），逐层放开、逐层验证，错误范围被压到很小一块。**两条纪律**：① 交付前必须在**全部放开**的状态下再跑一次完整验证（分段通过 ≠ 全量通过）；② 分段只调**调用顺序**，不能为让某段先过而删配置或 `Ignore` 类型。**系统性错误（整批缺构造器等）要一次列全，不要靠分段验证逐个发现**。详见 `configuring.md`「分段配置与验证：先底层、后上层」。
- **显式关联型的"联合主键实体化"是窄口例外，不是常规手段**。领域语义上是显式关联型的类型，**默认一律配成显式关联型**；只有两条**结构性硬约束**才允许改判实体型：**① 它除了两端之外还引用了第三个实体型/关联型**（关联型不能再引用别的类型）；**② 它的类型被第三方属性当引用类型用、而引用方不是它的端**（否则报 `关联引用X的左端未能自动推断`——这条报错只是内部诊断，**左端没有可配的入口、也不需要配**，改判才是修法）。**以下都 NOT 理由**：只有带参构造、属性全只读、联合主键"好配"、多端关联、实体型上有 `List<该关联型>`、被自己的端导航。改判有代价（联合主键列与关联端列常在映射视图里重名、完整性检查与 `OdmValidator` 都不报、语义从"关系"变"实体"），交付报告必须写明依据。详见 `domain-analysis.md`「联合主键实体化的限定条件」与 `references/inference-and-validation.md` §1.2 ④ / ⑤-bis。
- **注册顺序有两条硬依赖**：**① 隐式关联的端类型必须先 `Entity<T>()` 注册**——`AssociationEnd<T>()` **在调用那一刻**就校验，写反了当场抛 `XXX类型还未注册,不能参与构建隐式关联.`（`AssociationConfiguratorBuilder.cs:114`），不是等 `Build()`；**② 继承必须先配父类**——`DeriveFrom<TBase>()` 本身不校验，但顺序写反必定失败（**6.5.5 起抛可读 `ArgumentException`，直接告诉你"继承要求父类在前,子类在后"；6.5.5 之前是裸 `NullReferenceException`，看堆栈 `GetDerivingConfigChain` / `GetDerivingConcreteTypeValue`**）。父类还必须配全 `HasConcreteTypeDiscriminator` + **自身**的 `HasConcreteTypeSign`，否则 6.5.5 抛 `存在派生类型,作为基类型却没有配置具体类型判别值`。其余顺序问题 `Build()` 会自动按"复杂类型 0 / 实体型按继承链深度 / 关联型 50"重排，但**排序只改构建次序、救不了注册时刻**。固定写法：被引用的实体型 → 继承链父先子后 → 复杂类型 → 显式关联型 → 隐式关联。详见 `ordering-and-decisions.md`「配置顺序：两类必须先行的依赖」。
- **`object` 类型的属性会被静默丢弃，`object` 类型的主键直接报错**。属性类型是 `object`（`public object SkuId { get; set; }` 这种"多态外键"）时，反射建模既不建列、也不报任何错误、映射视图里根本没有这条属性；一旦 `object` 属性被当成主键，完整性检查报 `实体X的主键Y没有对应属性`。**所以判类型时必须显式扫一遍 `object` 属性**：能用具体类型替代就替代，不能替代就在报告里写明"该类型因主键为 `object` 无法建模"。
