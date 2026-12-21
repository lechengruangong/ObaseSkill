# 配置顺序与写配置前的三件事（完整版）

> 本文件包含 SKILL.md 第 2 步的「配置顺序：两类必须先行的依赖」与「另外三件写配置前就要定下来的事」。拆分到多个静态类时，调用顺序就是注册顺序——动手前先读本文件。

#### 配置顺序：两类必须先行的依赖

**"注册了"和"写在前面"是两件事，但有两条规则是"必须写在前面"。** 其余情况 Obase 会自己排序，这两条不会。

##### ① 隐式关联的参与方，必须先注册为实体型

`modelBuilder.Association()` 的 `AssociationEnd<T>()` **在调用的那一刻就校验端类型是否已注册**，不是等 `Build()`：

```csharp
// ❌ 先写关联、后注册实体型 → AssociationEnd<Client>() 这一行就抛
var assoc = modelBuilder.Association();
assoc.AssociationEnd<Client>().HasMapping("ClientId", "ClientId");   // ArgumentException
var c = modelBuilder.Entity<Client>();
```

实测报错（`AssociationConfiguratorBuilder.cs:114`）：

```
System.ArgumentException: VOrder.Client类型还未注册,不能参与构建隐式关联.
   at ...AssociationConfiguratorBuilder.AssociationEnd(Type endType)
   at ...AssociationConfiguratorBuilder.AssociationEnd[TEntity]()
```

**报错可读、点名了类型**，但它是**在 `AssociationEnd<T>()` 调用点**抛的，不在 `Build()` 里——如果你按"先配关系再配类型"的习惯写，会在配置方法中途就炸。

```csharp
// ✅ 先把两个端类型都注册为实体型，再建隐式关联
var client = modelBuilder.Entity<Client>();
client.HasKeyAttribute(p => p.ClientId).HasKeyIsSelfIncreased(true);
client.ToTable("Client");
var order = modelBuilder.Entity<Order>();
order.HasKeyAttribute(p => p.OrderId).HasKeyIsSelfIncreased(true);
order.ToTable("Order");

var clientOrderAssociation = modelBuilder.Association();   // 到这里两个端都已注册
clientOrderAssociation.AssociationEnd<Client>().HasMapping("ClientId", "ClientId");
clientOrderAssociation.AssociationEnd<Order>().HasMapping("OrderId", "OrderId");
clientOrderAssociation.ToTable("ClientOrder");
```

> **注意这里说的是"注册"，不是"配完"**：要点是 `Entity<T>()` 已经被调用过。但实践中把它写成"整个实体型配完再写关联"最省心——反正后面的配置不依赖关联。
>
> **不是问题的情况**：显式关联型（`modelBuilder.Association<TAssociation>()`）的端**不要求**先注册——实测两端都没注册也能 `Build()` 通过（`EntityTypeConfiguration`/`AssociationTypeConfiguration` 里那几条"未注册"检查，走的是 `Build()` 时按名字取类型，晚注册也能取到）。但**同一个类型既要当隐式关联的端、又要当显式关联的端**时，按隐式关联那条办理。

##### ② 继承中必须先配置父类

`DeriveFrom<TBase>()` 本身**不校验**父类是否已注册（`StructuralTypeConfiguration.cs:1443-1450` 只做 `IsAssignableFrom` 判断然后记下 `_derivingFrom`），所以写的时候不会报错，问题会拖到 `Build()`。

| 写法 | 6.5.5 之前 | 6.5.5 |
|---|---|---|
| **父类先配完整**（`HasKeyAttribute` + `HasConcreteTypeDiscriminator` + `HasConcreteTypeSign` + `ToTable`），再配子类 | **`Build()` 通过**，得到 `[Animal, Dog]` | 同样通过（行为不变） |
| 子类先写 `DeriveFrom<Animal>()`（父类完全没注册） | **裸 `NullReferenceException`**，堆栈指向 `ModelBuilder.GetDerivingConcreteTypeValue` | **可读 `ArgumentException`**（见下方文案 ①） |
| 子类先配、父类后配（两边都配齐） | **仍然抛裸 `NullReferenceException`**，但更早，堆栈指向 `Utils.GetDerivingConfigChain` ← 在 `HasConcreteTypeSign` 那一行就炸 | **可读 `ArgumentException`**（同下方文案 ①） |
| 父类注册了，但**没配判别值**（`HasConcreteTypeSign`） | 裸 `NullReferenceException`，堆栈在 `GetDerivingConcreteTypeValue` | **可读 `ArgumentException`**（见下方文案 ②） |

**为什么"子类先配"也不行**：`HasConcreteTypeSign` 需要沿 `Utils.GetDerivingConfigChain` **向上回溯父类的配置项**（`ModelBuilder.cs:493` 的排序也用它）。父类配置项还不存在时，链拿不到，6.5.5 之前直接空引用。所以**不是"先后都行、只是报错时机不同"，而是必须父类先配**。

**6.5.5 起这两条都变成可读报错（实测原文，可直接按消息里的改法处理）：**

① 父类未注册时（`Utils.GetDerivingConfigChain` 新增判空）：

```
VFix.Dog声明继承自VFix.Animal,但VFix.Animal尚未在模型中注册.
请先为VFix.Animal调用Entity<>()/Association<>()/Complex<>()完成注册,
并配置好继承判别器(先调用HasConcreteTypeDiscriminator配置判别字段,
再调用HasConcreteTypeSign配置判别值),然后再配置其子类VFix.Dog:继承要求父类在前,子类在后.
```

② 父类已注册但自身没配判别值时（`ModelBuilder.GetDerivingConcreteTypeValue` 新增判空，**区分两种情形**）：

```
VFix.Animal存在派生类型,作为基类型却没有配置具体类型判别值.
请先调用HasConcreteTypeDiscriminator配置判别字段,再调用HasConcreteTypeSign配置判别值,
例如:cfg.HasConcreteTypeDiscriminator("XxxType");cfg.HasConcreteTypeSign(0);
(抽象类型不会被创建,配置一个不会被使用的值即可)
```

> 若该类型**自身声明了** `DeriveFrom` 却没配判别值，措辞会是 `配置为继承{父类}，却没有配置具体类型判别值`；作为基类型没配则是上面那句。两者改法相同。
>
> **报错里已经点明了"父类在前、子类在后"**，所以 6.5.5 上这条基本不用再靠猜堆栈了。6.5.5 之前则要看堆栈里有没有 `GetDerivingConfigChain` / `GetDerivingConcreteTypeValue` 来判断。

```csharp
// ✅ 父类在前，且判别器/判别值都要配
var animal = modelBuilder.Entity<Animal>();
animal.HasKeyAttribute(p => p.Id).HasKeyIsSelfIncreased(true);
animal.HasConcreteTypeDiscriminator("AnimalType");
animal.HasConcreteTypeSign(0);          // 父类自己也要有判别值
animal.ToTable("Animal");

var dog = modelBuilder.Entity<Dog>();
dog.HasKeyAttribute(p => p.Id).HasKeyIsSelfIncreased(true);
dog.DeriveFrom<Animal>();               // 父类配置项已存在
dog.HasConcreteTypeSign(1);
dog.ToTable("Animal");                  // 整条链同表
```

**这条规则对整条链都成立**：`A → B → C` 三级继承，顺序必须是 `A`、`B`、`C`。中间层也得先于它的子类。

> **报错特征（分版本）**：
> - **6.5.5 起**：抛 `ArgumentException`，消息里**直接点名子类与父类，并写明"继承要求父类在前,子类在后"**，照着改即可，不用看堆栈。
> - **6.5.5 之前**：抛出的是**裸 `NullReferenceException`**，消息里没有类型名、没有"基类"字样。此时**看堆栈里有没有 `GetDerivingConfigChain` 或 `GetDerivingConcreteTypeValue`**——有，就回头查注册顺序，几乎可以断定是"子类写在了父类前面"。

##### 其余情况：Obase 会自己排序，但不要依赖

`ModelBuilder.Build()` 在构建前会把配置项按类型重排（`ModelBuilder.cs:302-305`，`GetCreateStructuralTypeSort`：**复杂类型 0、实体型按继承链深度 +1、关联型 50**）。所以"关联型写在实体型前面""子类写在父类前面（在不涉及 `HasConcreteTypeSign` 的前提下）"这类顺序问题，绝大多数会被自动抹平。

**但不要因此随手乱排**，两个理由：

1. **排序的前提是配置项已经在字典里**——它排的是"谁先构建"，不是"谁先注册"。上面两条规则卡的是**注册那一刻**或**配置项内容**，排序救不了；
2. **同分项之间没有保证**：同为实体型且都没有继承时 `chain.IndexOf + 1` 都等于 1，谁先谁后取决于字典遍历顺序，**不要依赖这个顺序有任何业务含义**。

**结论：按下面这个固定顺序写，就不用逐条推敲。**

| 顺序 | 内容 |
|---|---|
| 1 | 所有**被其他类型引用**的实体型（也就是可能成为关联端的那些） |
| 2 | 继承链：**父类在前、子类在后**，逐级推进 |
| 3 | 复杂类型 |
| 4 | 显式关联型（`Association<T>()`，含它的端映射与关联引用） |
| 5 | 隐式关联（`Association()`，此时所有端都已注册过） |

**拆分到多个静态类时，这个顺序由入口的调用次序决定**——`OdmConfiguration.Configure` 里先调谁就决定了谁先注册。所以拆分方式是"按包 / 按主题"都行，但**入口里必须按上面的依赖方向排**（见 `output-conventions.md`「输出约定 · 拆分方式」里两处关于 `Configure` 调用顺序的说明）。

**注意 `Ignore<T>()` 会把已注册的同名类型一并移除**（它在 `Build()` 第一步执行），所以"先 `Entity<T>()` 再 `Ignore<T>()`"同样会报 `XX未在模型中注册.`——顺序救不了，要改的是"到底该不该忽略"。

这两项的逐条自检见 `references/post-generation-checklist.md` 的 A7 / A8 / B8；完整推演见 `references/worked-examples.md` 范例五。

**②-bis 多包一起配时，第一道坎是 C# 的简单名冲突，不是 Obase。** 同一个解决方案里同时为好几个领域包配模型时，各包往往有同名类型（实测五个包里 `Attribute` / `Sku` / `OrderItem` / `IGoods` 各撞一次，`Attribute` 还和 `System.Attribute` 冲突）。`modelBuilder.Entity<Attribute>()` 这种泛型入口要求先解析出唯一类型，于是编译直接报 `CS0104: "X"是"A.X"和"B.X"之间的不明确的引用`——看着像 Obase 不认这个类型，其实是命名解析问题。**在文件顶部一次写全别名**（`using GoodsAttributeType = Domain.Goods.Attribute;` 之类），配置体里一律用别名；并把 `ToTable` 的名字定成业务名而不是别名。详见 `references/worked-examples.md` 范例十。

**②-ter 验证阶段有两层"假通过"，都要防。** 一层是**增量构建**（改了文件但没重新编译，`dotnet run --no-build` 跑的还是旧 DLL）；另一层是**命令行的退出码与输出**（`dotnet build 2>&1 | Select-String error` 的 `$LASTEXITCODE` 来自 `Select-String`；`Select-Object -First N` 会让程序被提前杀掉；中文输出用英文 `error` grep 永远 0 命中；`Get-ChildItem -Include` 少了 `-Recurse` 静默返回空）。**做法：`-t:Rebuild` + 输出 `Out-File` 落盘 + 显式打印 `$LASTEXITCODE` + 读日志文件里的 `IsValid = True`**。逐条对照见 `references/post-generation-checklist.md` C2.1 / C2.2。

**③-bis 自关联：一律手写，不许依赖推断。** 只要一个类型**引用了它自己**（`Parent` / `Children`、`Superior` / `Subordinates`、`Parent` / `IReadOnlyList<自类型>` 这类），就照下面**固定的四步**把隐式自关联显式写出来，**哪怕两条引用的类型看起来完全"符合推断规则"**。集合端写成 `List<自类型>`、`自类型[]` 还是 `IReadOnlyList<自类型>`**一视同仁**——数组是受支持的关联引用形态，写法与 `List<T>` 一字不差，不需要任何特殊处理。

```csharp
//自关联固定写法：一个建造器、两个端各一次 HasMapping、两个端各一次 AssociationReference、最后定映射表
var superiorAssociation = modelBuilder.Association();
var superiorEnd = superiorAssociation.AssociationEnd<District>();
superiorEnd.HasMapping("Code", "Code");               //第一个端：本表主键列
superiorEnd.AssociationReference(p => p.Superior);
var subordinatesEnd = superiorAssociation.AssociationEnd<District>();
subordinatesEnd.HasMapping("Code", "SuperiorCode");   //第二个端：本表外键列
subordinatesEnd.AssociationReference(p => p.Subordinates);
superiorAssociation.ToTable(nameof(District));
```

**只有一个方向的自引用（有 `Parent`、没有 `Children`）同样必须手写，但只绑一个端。** 推断会为它建出一个「两端同名、且没有映射表」的隐式关联，完整性检查**一次报五条**：

```
类型X存在4个完整性检查错误:
1. [ODM]X的关联引用Parent的左端未能自动推断,请手动配置此关联引用的左端.
2. [ODM]X的关联引用Parent的左端无法与关联端的名字相匹配,请检查关联端的名称和左端名称是否一致.
3. [ODM]X的关联引用Parent的右端无法与关联端的名字相匹配,请检查关联端的名称和右端名称是否一致.
4. [ODM]X的关联引用Parent的左端和右端不能相同.
类型ImplicitAssociation_X_X<>16存在1个完整性检查错误:
1. [ODM]ImplicitAssociation_X_X<>16未配置映射表.
```

> **别被第 1 条的"请手动配置此关联引用的左端"误导。** 左端/右端是框架内部字段，**配置面没有入口、也不需要设置**：`AssociationReference(...)` 会自动把左端设为本端名、右端按端数与多重性推断（`api-reference.md` §8.19 有实测）。这五条一起出现，本质是"这个自关联没手写清楚"，按下面的四步重建两个端即可，**不要去动左右端**。

正解仍然是两个端，但**第二个端不绑任何 `AssociationReference`**（该方向上领域类本来就没有导航属性，绑了反而会覆盖掉第一条）：

```csharp
//ContentCategory 只有 Parent（上级分类），没有子集合导航
var contentCategoryParentAssociation = modelBuilder.Association();
var parentEnd = contentCategoryParentAssociation.AssociationEnd<ContentCategory>();
parentEnd.HasMapping("Code", "Code");                      //本表主键列
parentEnd.AssociationReference(p => p.Parent);             //只绑这一条
var subEnd = contentCategoryParentAssociation.AssociationEnd<ContentCategory>();
subEnd.HasMapping("Code", "ParentCode");                   //本表外键列，不绑引用
contentCategoryParentAssociation.ToTable(nameof(ContentCategory));
```

实测：`ContentCategory` 按这段配置后 `IsValid = true`，`Parent` 导航保留。

为什么不能交给推断：

1. **两个端类型相同，推断分不清哪个端配哪个角色**。自关联的两个 `AssociationEnd` 端类型一模一样，"哪个端是本表主键列、哪个是外键列"完全由**写配置的顺序和 `AssociationReference` 的绑定**决定——推断没有依据可依；一旦还有一个端被别处的引用占用（`Category` 同时被 `CategoryAttribute` 引用，就是这种情况），推断出来的端对应关系直接就错；
2. **漏写 `AssociationReference` 不会报错，只会静默丢一条引用**。两个端绑同一条引用属性、另一条落空，`Build()` 才抛 `无法为X的属性Y配置关联引用`；
3. **两条引用的元素类型相同时（自关联必然如此），推断一律建不出第 2 条**：`GenerateEndsTag` 给两条属性算出同一个端标签，第一条登记后第二条命中 `FindProperty(endTags) != null`，`Build()` 抛 `无法为X的属性Y配置关联引用,已存在相同关联端标签的关联引用.`（`EntityTypeConfiguration.cs:397-401`）。集合端写成 `List<T>`、`T[]` 还是 `IReadOnlyList<T>` **报的是同一句**——**数组不是"不被支持"**，`Utils.GetIsMultiple` 对 `T[]` 走的就是 `IsArray ? GetElementType() : GenericTypeArguments[0]` 这条分支（`Utils.cs:181-203`），与 `List<T>` 同一条路。

`AssociationReference` 的形参是 **`out PropertyInfo`**，**不能串在 `HasMapping(...)` 的长链上**（编译报 `CS1503`）——先把端存进变量，再分两行写。

实测结论：`District`（`Superior` + `IReadOnlyList<District>`）、`Category`、`DisplayCategory`、`Permission`（`Parent` + `IReadOnlyList<Permission>`）**四个自关联全部手工配置并通过 `OdmValidator`**，导航一个都没丢。其中 `Category` / `DisplayCategory` 的两条引用本来都是可推断类型——**仍然手写**，理由见第 1 条。**补充实测：把 `District.Subordinates` 换成 `District[]`，同一段四步写法 `IsValid = true`，2 条关联引用、`SuperiorCode` 列与 `List<District>` 版本逐项一致**——数组与 `List<T>` 在自关联里没有任何区别，不要因为"是数组"就判成不支持、跳过自关联。完整实测见 `references/worked-examples.md` 范例九。

**③ 建造期异常不带类型名与文件行号。** 上面两类"硬报错"（无合格构造、属性没有设值器、关联引用无法推断……）都是 `Build()` 里直接 `throw new ArgumentException(...)`，**没有**完整性检查那样的"逐类型错误汇总"，报出来就是一行：

```
Unhandled exception. System.ArgumentException: 无法为District的属性Subordinates配置关联引用,请检查是否为此属性关联引用对应的关联型(...). (Parameter 'Subordinates')
```

所以**看到建造期异常，第一件事是把异常原文完整读一遍再动手**：它通常已经点名了**类型 + 属性**（上例是 `District.Subordinates`）。反过来，**不要**根据"我刚才改了哪个类型"去猜——一次校验只能暴露**一个**这类异常，猜错一轮就要多跑一轮。

**这种情况的定位顺序**（实测有效，比逐条试快得多）：

1. **先跑一次**，记下异常原文里的类型与属性名；
2. **查这个属性所在包的元数据**（本地 DLL 或 XML 文档），确认它到底是什么——是"类型本身没被配成关联型/没注册"，还是"属性类型是集合/接口、推断建不出关联引用"（见 `references/inference-and-validation.md` §6.1）；
3. 按结论改**这一类**配置，而不是只改这一个属性；
   - 若异常是 `无法为X的属性Y配置关联引用`，**先判断是不是自关联**（同一对端类型的两条引用）：是 → 按 `configuring.md`「三个必查项 → ③ 自关联」的固定四步补一条显式自关联并分别 `AssociationReference`，**能建出来就别忽略**；不是（比如两条引用指向的端类型根本对不上）→ 再考虑 `Ignore` 并记进报告；
4. 重跑，看下一个异常——**每轮只前进一步**属于正常现象，把每轮的异常原文记下来，最后写进交付报告。

#### 另外三件写配置前就要定下来的事

**① 每条"子类→父类"的关系，先做对齐检查；`能对齐就配继承`，对不齐才退回"每个具体类一张表"。** 不配继承（不调 `DeriveFrom`）时子类会把父类属性全部映射进自己的表（TPC，一列都不丢），看起来更省事；但**基类上的引用属性会被每个子类各复制一条关联**，而且子类表里存的父类主键列与父类表**不是同一列**，跨子类查询全部落空。

> **实测（`Domain.*` 五个包，44 个实体型）：把能对齐的两条链配成继承之后，关联型 46 → 33、表 44 → 36，关联引用与实体型数量不变。**
>
> | 阶段 | 实体型 | 关联型 | 关联引用 | 表 |
> |---|---|---|---|---|
> | 全不配继承（TPC） | 44 | 46 | 62 | 44 |
> | 只给 `Order` 链配继承 | 44 | 43 | 62 | 41 |
> | `Order` + `Content` 两条链都配 | 44 | 33 | 62 | 36 |
>
> `Content` 一族原本因 5 个子类各复制 `Categories`/`Tags`，把 `AdvertisementCode`/`ArticleCode`/`ImageGroupCode`/`ThirdpartyCode`/`VoiceCode` 五串外键列灌进同一张 `CategoryOfContent`；配了继承之后这张表只剩 `ContentCode` + `CategoryCode`。**`Order` 一族更关键**：`CategoryOfContent`/`InvoiceApplying` 这类引用的是基类型，不配继承时基类表里永远没有行，引用等于悬空。

**对齐检查必须走完两条通道，任一条成立就算"能对齐"：**

| 通道 | 判据 | 实例 |
|---|---|---|
| **带参构造逐位对齐** | 链上每级都取同参数个数的构造器，且第 i 个参数绑定的**元素 CLR 类型**逐位相同 | `Order(code)` / `CargoOrder(code)` / `OfflineServiceOrder(code)` / `OnlineServiceOrder(code)`：1/1/1/1，实测通过 |
| **无参构造对齐（0 == 0）** | 每级都显式 `HasConstructor(Ctors.Get<T>()).End()` 指定自己的无参构造（纯 `protected` 的也行），参数个数 0 == 0，没有位置要比较 | `Content` / `Advertisement` / `Article` / `ImageGroup` / `Thirdparty` / `Voice`：0/0/0/0/0/0，实测通过 |

**配继承时的六个要点（都实测过）：**
1. **整条链同表**：所有类型的 `ToTable` 都写**同一个**表名（`Order` 族写 `"Order"`、`Content` 族写 `"Content"`）；
2. **每个可能被混淆查出的类型都要配判别器**：根 `HasConcreteTypeDiscriminator("XxxType")` + 自己 `HasConcreteTypeSign(哨兵/序号)`；有子类的中间类型也要配。类里没有该属性时 Obase 自动补 `obase_gen_ct`（映射字段就是传入的名字）；
3. **子类作为关联端时自动映射为 0 条**，必须显式 `Association()` + `HasMapping`——不写就报 `关联端End1没有映射` + `标识属性Code应有且仅有1个映射,实际有0个`（`CargoOrder` 的 `Packages`/`ReceiverDistrict` 就是这两条）；
4. **子类独有字段必须可空**（TPH 语义：插入别的子类时这些列被置空）；
5. **父类配置必须在前**（`HasConcreteTypeSign` 要回溯父类配置项，晚了直接 NRE）；
6. **整条链要么全配、要么全不配**，混着配会得到"一个祖先两种落表方式"的怪模型。

**什么时候仍然不配**：链上只有**一个**具体子类、且基类不是任何关联端/引用类型（`Version` → `FileVersion` 就是这种）——配了只是把表名从 `FileVersion` 换成 `Version`，没有混查收益也没有冗余可收，保持 TPC 更简单。

> **实在对不齐的链才退回 TPC**，此时那串冗余关联仍然存在（`Content` 一族不配继承时：关联型 2 → 12、`CategoryOfContent` 表里多出 `AdvertisementCode`/`ArticleCode`/… 五串外键列；`Order` 一族：`OrderItems` 复制成 4 条）。**这不是错误、值校验照样通过**，但必须在交付报告里写出来——见 `delivery-report.md`「交付时要报告什么」③；对不齐时也可以**在子类型上 `Ignore` 掉从基类继承来的导航**，只让基类保留那条关联。

要配继承，先过一道**构造器对齐**检查：

| 检查 | 判据 | 不满足时 |
|---|---|---|
| 个数 | 链上每级**配置的**构造器参数个数相同 | `XXX的构造器参数个数与父类参数个数不一致,为N个,但父类YYY的构造器参数为M个.` |
| 类型 | 第 i 个参数绑定的**元素 CLR 类型**逐位相同 | `XXX的构造器第i个参数所绑定元素的类型与父类不一致` |
| 可绑定 | 参数必须绑到**属性元素**；绑到接口类型的属性（如 `IGoods`）或关联引用会直接抛 `NullReferenceException` | 该级换用别的构造器 |

够用的经验：**同一个"编码/主键"形态的一族类**（如 `Order(code)`、`CargoOrder(code)`、`ProductExpressOrder(code)`）通常能对齐，因为整条链都有"仅用于反持久化"的单参数构造；而"父类只有 1 参、子类只有无参构造"或"父 2 参、子 0 参"这类一定对不齐。整条链能对齐才配，任一级对不齐就整条链都不配——**不要混着配**。细节与实测样例见 `references/advanced-configs-modeling.md` §1.1。

**② 基元类型集合属性要单独处理。** `string[]`、`List<string>`、`float[]` 这类属性既不是基元类型、也不是已注册类型，反射建模会**静默丢弃**（连列都不建）。要存就显式配成"JSON 整段存一列"：`cfg.Attribute(p => p.X, typeof(string)).UseSerializer<T>(new JsonTextSerializer()).HasMaxcharNumber(1000)`。示例中的 `JsonTextSerializer` 是自定义类，推荐继承 Obase 提供的 `TextSerializer`，只重写 `DoSerialize` 和 `DoDeserialize`。基类已经实现 `ITextSerializer`，无需再实现流读写；完整示例见 `references/advanced-configs-modeling.md` §5。配完在映射视图里核对一眼，确认这个属性作为"简单属性"出现在列里。**别把元素类型是实体型的集合/数组（`List<District>`、`District[]`）一起改写成 JSON**——那是合法的关联引用，见 ③-bis。

**③ 领域类上已经有外键属性时，先对一下它和"推断出来的列名"是否一致。** 推断给关联端算列名的规则是 `主键名是 id/code → 类名+主键名，否则就是主键名`（`worked-examples.md` 规则二）。领域类里的外键属性名**常常不按这个规则起**，一旦不一致，Obase 会**另生成一列**、而既有的外键列仍然保留——最终每条关系多一列，名字形如 `obase_gen_fk_1`（映射字段是推断出的那个列名）。

| 实例 | 既有外键属性 | 推断出的列名 | 结果 |
|---|---|---|---|
| `EnterpriseContactor` → `ContactPerson` | `ContactorId` | `PersonId`（主键就叫 `PersonId`，不加前缀） | 多出 `obase_gen_fk_1 -> PersonId` |
| `LockingContactor` → `ContactPerson` | `ContactorId` | `PersonId` | 同上 |
| 某业务主单的 `Initiator` → `Client` | `InitiatorId` | `ClientId`（类名+主键名） | 多出 `obase_gen_fk_1 -> ClientId` |

**修法：把这条关系写成显式关联，把端的主键映射到既有的外键属性名**：

```csharp
//EnterpriseContactor(EnterpriseId+ContactorId) ↔ ContactPerson(PersonId)：外键列用既有的 ContactorId
var enterpriseContactorRelation = modelBuilder.Association();
var enterpriseContactorEnd = enterpriseContactorRelation.AssociationEnd<EnterpriseContactor>();
enterpriseContactorEnd.HasMapping("EnterpriseId", "EnterpriseId");
enterpriseContactorEnd.HasMapping("ContactorId", "ContactorId");   //联合主键的端：每个主键都要映射
enterpriseContactorRelation.AssociationEnd<ContactPerson>().HasMapping("PersonId", "ContactorId");
enterpriseContactorRelation.ToTable("EnterpriseContactor");
```

三个要点（都实测过）：
1. **端是联合主键时，每个主键都要 `HasMapping`**，且必须复用同一个端对象；少一个就报 `关联端End1(端类型X)的标识属性Y应有且仅有1个映射,实际有0个`（多个项目的联合主键端都踩过）；
2. 其中 `ContactorId` 这一列**同时是"本端主键"和"指向联系人的外键"**——两边的 `HasMapping` 指向同一个列名是正常的，不要为了避开重名去改名；
3. 改完用模型探针核对 `obase_gen_fk` 是否归零（实测三处改完都是 0），映射视图里看不出这件事。
