# Obase 建模类进阶配置（.NET 6.5+）

> 溯源：各节末尾的「原文」给出官方文档仓库的相对路径。在线查看请拼在
> https://github.com/lechengruangong/ObaseDoc/blob/main/ 之后（中文文件名需 percent 编码）。

**适用版本：Obase 6.5+**；本文件只收**建模期配置**（写在 `CreateModel(ModelBuilder modelBuilder)` 里），继承、多条隐式关系、自关联、隐式关联显式化、属性简单/复杂序列化六类进阶写法。**所有完整示例都已用 `Obase.Core` 实际编译并通过 `OdmValidator` 的完整性检查**，与源码不一致的写法一律以源码为准。

| 场景 | 去哪节 |
|---|---|
| 有基类/子类，查询父类时要一并查出子类对象 | §1 继承关系配置 |
| 同一个实体型对之间有多个引用属性（如员工的工作房间 / 管理的房间） | §2 两个类之间的多个不同隐式关系 |
| 类引用自身（省-市-区、树形/层级结构） | §3 一个类和自己的关联 |
| 关系上要挂属性、要按关系属性直接筛选 | §4 隐式关联的显式化 |
| 某个属性要以 JSON / 逗号分隔等格式整段存进一个字段 | §5 属性简单序列化 |
| 一个对象整体（含互相引用的多个对象）序列化后存一个字段 | §6 属性复杂序列化 |
| 本文件涉及的场景写完后的易错自查 | §7 本节易错清单（**只有本文件这六类场景**；交付前的通用自检见 `post-generation-checklist.md`） |
| 逻辑删除 / 多租户 / 并发 / 变更通知 / DI / 事务 / 连接池 / 映射模块 / 看模型 | `advanced-configs-runtime.md` |

---

## 1. 继承关系配置

**【建模期】** 写在 `CreateModel` 里。

**什么场景该用**：只有当这些类表示"同一个类型的一般到特殊关系"、要存进同一张表、且查询父类时要把子类对象一起查出来时才需要配继承。文档给出的判据是：**如果继承关系中的基类没有引用其他类或被其他类引用，则不需要配置继承关系，否则都需要配置继承关系**。仅仅为了复用父类属性和方法的继承，按普通的不同类分别配置即可。

**四个必须知道的规则**：

1. `DeriveFrom<TBase>()` **只有子类需要调用**，用来声明父类是谁；基类也必须被配置为结构化类型（`modelBuilder.Entity<TBase>()`），否则推断链条断掉。**注意这条只在"决定配继承"之后才成立**：不配继承时子类就是普通实体型、基类不用注册（见 §1.1）。
2. 子类与父类的 `ToTable` **必须一致**——都写同一个表名，子类独有字段才落在这张表里。文档原文："这些类都存储于 Bike 表中"。
3. `HasConcreteTypeDiscriminator` 配在**所有需要把子类混合查出的类型**上，`HasConcreteTypeSign` 配在**每个参与判别的具体类型**上。举例：A 有子类 B、C，B 又有子类 D，则 **A 和 B 都要配判别器**——A 的判别器负责 A/B/C/D，B 的判别器负责 B/D。只配 A 时，单独查 B 就只能查出 B 自己，查不到 D。
4. **子类独有的字段不能设为非空**，因为插入其他子类时这些字段会被置空（文档明确提示）。

判别值只能是 `string` / `short` / `int` / `long` 之一，抽象类型不会被创建，配一个用不到的哨兵值（如 `-1`）即可。

### 1.1 先判断：这条链到底能不能配继承（构造器对齐）

**继承是显式开关，不是"注册出来的"。** 注册了一个子类但**没有**调用 `DeriveFrom<TBase>()`，它就是普通实体型：反射建模不跳过继承属性（`StructuralTypeConfiguration.ReflectionModeling`，判据是 `properties.DeclaringType != _clrType && _derivingFrom != null`），于是**父类的所有属性都落进子类自己的表**——这就是"每个具体类一张表"（TPC），一列不丢，只是没有判别列、不能把子类混查出来。

所以面对一条"子类→父类"的关系，先做一次判定，**不要默认不配、也不要无条件配**：

| 判定 | 结论 |
|---|---|
| 只要父类属性存在即可、不要求混查，且**父类不被任何类型引用、自己也不引用别的类型** | **不配继承**（TPC）。父类不必注册，子类自己一张表带走全部列 |
| 要求"查父类能查出所有子类" | **配继承**，但先过下面的构造器对齐检查；过不了就退回 TPC，并在交付报告里说明原因 |
| **父类是某个关联端或被别的类型引用**（`CategoryOfContent.Content` 是 `Content`、`InvoiceApplying.Orders` 是 `Order`） | **优先配继承**：不配的话基类表里永远没有行（子类各自落自己的表），那条引用等于悬空。这是"必须配"而不是"值得配" |
| 其余情况（基类带导航、有多个子类） | **能对齐就配继承**：不配会让基类上的每条导航被每个子类各复制一条关联（实测 `Content` 一族 2 → 12 条、`Order` 一族 1 → 4 条） |

> **实测（`Domain.*` 五包 44 个实体型）**：`Order` 链（`Order`/`CargoOrder`/`OfflineServiceOrder`/`OnlineServiceOrder`）与 `Content` 链（`Content` + 5 个子类）都配成继承后，**关联型 46 → 33、表 44 → 36**，实体型与关联引用数不变，`OdmValidator` 通过。两个链分别走的是下面两条对齐通道。

**判据（源码 `ObjectType.CommonIntegrityCheck`）：**

1. **个数相同**：`Utils.GetConstructorParameterCount(子) == Utils.GetConstructorParameterCount(父)`（`ObjectType.cs:238-248`）。`AbstractConstructor` 末尾那个类型判别参数会被扣掉（`Utils.cs:439-447`），所以配父类时写的 N 个参数，子类也必须写 N 个。
2. **逐位类型相同**：个数相同后，比较 `_constructor.Parameters[i].GetType()`（`ObjectType.cs:251-260`），而 `Parameter.GetType()` 返回的是**该参数绑定元素的 CLR 类型**（`Parameter.cs:117-120`），**不是**构造函数的形参类型。
3. **为什么必须一致**：`AbstractConstructor.Construct` 把父类收到的实参 `arguments.Take(arguments.Length - 1)` **按位置**原样转给具体类型的构造器（`AbstractConstructor.cs:74-77`）——位置 i 的语义在两处必须对应同一个东西。

**可绑定的边界（最容易在这里白试一轮）：**

- 参数绑定的元素**必须能被解析到**：子类的 `Elements` 是**合并了继承链**的（`StructuralType.cs:145-160`），所以子类构造参数绑到父类声明的属性（如 `p => p.Code`）是合法且正确的。
- 参数**不能绑到接口类型的属性**：`Map(p => p.Goods)` 里 `Goods` 是 `IGoods`（接口不能注册、也就不是元素），`Parameter.GetElement()` 返回 null，完整性检查里 `GetType()` 直接抛 **`NullReferenceException`**（不是可读的错误信息）。
- 参数**不要绑到关联引用**：`Parameter.GetType()` 取的是 `ValueType.ClrType`，引用元素没有这层类型，同样 NRE。要绑就给该级换一个绑定属性元素的构造器。

> **0 参通道：`0 == 0` 也算对齐，而且是外部包继承链最实用的一条。** 判据只比较"个数"和"第 i 个位置的元素类型"，参数个数为 0 时两者都成立；而外部包里"带参构造对不齐"是常态（`ImageGroup(string,string,string[])` vs `Content(string,string,long)`）。用 `cfg.HasConstructor(Ctors.Get<T>()).End()` 给**每一级**显式指定它自己的无参构造（纯 `protected` 的也行），整条链立刻对齐，并且**属性既有 setter、又没有只读属性要 `Map`** 时这样配最省事。实测 `Content` 一族 6 个类型靠这条从"对不齐"变成"能配"，把 10 条复制出来的关联收回成 2 条。

**对齐检查怎么做（逐级做，任一级不过就整条链都不配）：**

1. 把链上每一级（含中间基类、含抽象基类）**所有**构造器列出来，标出参数个数与参数类型；
2. 找一个**每一级都有**的参数个数 N；
3. 对每一级，找那条 N 参构造器，逐个参数确认它**能绑到一个属性元素**（不是接口属性、不是关联引用），且第 i 个位置在各级绑定的元素 CLR 类型相同；
4. 参数**个数**对不上是最常见的原因（"父类 1 参、子类只有无参"），**换不了**——这两级之间就是不能配继承。

实测过的一类形态（供对照，不是固定规律）：

| 链 | 各级可用构造器 | 能否配继承 |
|---|---|---|
| `Order(code)` → `CargoOrder(code)` → `ProductExpressOrder(code)` 等 | 1 / 1 / 1 | **能**（整族都有"仅用于反持久化"的单参数构造）。实测 `CargoOrder`/`OfflineServiceOrder`/`OnlineServiceOrder` 同型，1/1/1/1 通过 |
| `Content()` → `Advertisement()`/`Article()`/`ImageGroup()`/`Thirdparty()`/`Voice()` | 0 / 0 / 0 / 0 / 0 / 0 | **能**——带参构造对不齐（`ImageGroup` 第 3 参是 `string[]`，基类第 3 参是 `long`），但**每级都有无参构造**：全都显式 `HasConstructor(Ctors.Get<T>()).End()`，0 == 0 直接算对齐，实测通过（详见下面"0 参通道"） |
| `Goods(goodsId, categoryId)` → `Product()` | 2 / 0 | 不能（个数对不上） |
| `Role(code)` → `Role(code, name, isPreset)` + `Role()` | 1 / 0、3 | 不能 |
| `OrderItem(itemId)` → `OrderItem(itemId)` → `QuotationItem()` | 1 / 1 / 0 | 不能（最末一级没有 1 参构造） |
| `OrderItem(IGoods, short)` 这类首参是接口的 | 2 / 2 / 2 | 不能（首参绑定不到元素，NRE） |
| `DeliveryAddress(street, detail, receiver, mobile, ownerId)` → `DeliveryAddress(street, detail, receiver, mobile, consumer)` | 1、5 / 0、5 | 不能（5 参虽同个数，第 5 参一个是 `long` 一个是关联引用） |

**决定配继承之后，还有四个坑：**

1. **父类要先配**：`HasConcreteTypeSign` 会沿 `Utils.GetDerivingConfigChain` 回溯父类的**配置项**，父类还没 `Entity<TBase>()` 就直接 **`NullReferenceException`**。所以配置写法上把"外部包/基类这一族"整体放在子类之前（把 `Configure` 拆成几个静态方法时，注意调用顺序）。
2. **子类作为关联端时，自动映射是 0 条——只能靠显式 `Association()` + `HasMapping` 修，`HasKeyAttribute` 修不了。** 隐式关联端生成映射用的是 `entityTypeConfigurator.GetKeyAttributesFiled()`（`DefaultTypeMemberAnalyzer.cs:303`），它只查**该类型自己的配置项**里的元素配置。
   **实测**：`CargoOrder` 上已经写了 `DeriveFrom<Order>()` + `HasKeyAttribute(p => p.Code)`，`Packages`/`ReceiverDistrict` 两条关联**仍然**报下面这组错误——
   ```
   类型ImplicitAssociation_CargoOrder_Package<>25存在2个完整性检查错误:
   1. [ODM]关联型ImplicitAssociation_CargoOrder_Package<>25的关联端End1没有映射.
   2. [ODM]…关联端End1(端类型Domain.Buying.CargoOrder)的标识属性Code应有且仅有1个映射,实际有0个.
   ```
   把这两条关系改成显式关联、端上补 `HasMapping("Code", "CargoOrderCode")` / `HasMapping("Code", "Code")` 之后立刻通过。所以**旧版"给子类也 `HasKeyAttribute` 即可"的说法不成立**，给子类配主键只是顺手无害，不是修法。
3. **判别列会自己补**：类里没有判别属性时不必造一个 property，`HasConcreteTypeDiscriminator("OrderType")` 里的名字会被补成一个 `obase_gen_ct` 属性、映射字段就是 `OrderType`。链上**每个有派生类型的类**都要配判别器，字段名要一致，否则报"判别字段名称冲突"。
4. **别混着配**：同一条 CLR 继承链里，一部分类型 `DeriveFrom`、一部分不 `DeriveFrom`，会得到"一个祖先两种落表方式"的怪模型（子类表里既有父类列、又和父类表不是同一张）。要么整条链配，要么整条链不配。

### 1.2 完整示例：Bike 家族

**完整示例**：`Bike`（基类）+ `MyBikeA` / `MyBikeB`（两个子类）+ `MyBikeC`（`MyBikeA` 的孙类），统一用 `Type` 字段判别。

```csharp
using System.Collections.Generic;
using Obase.Core;
using Obase.Core.Odm;
using Obase.Core.Odm.Builder;
using Obase.Providers.Sql;   // 数据源提供器按实际使用的库替换

/// <summary>自行车</summary>
public class Bike
{
    public string Code { get; set; }
    public string Name { get; set; }

    /// <summary>1-普通车 2-MyBikeA 3-MyBikeB 4-MyBikeC</summary>
    public int Type { get; protected internal set; }

    public virtual BikeLight Light { get; set; }
    public string LightCode { get; set; }
    public virtual List<BikeWheel> Wheels { get; set; }
}

/// <summary>车轮</summary>
public class BikeWheel
{
    public string Code { get; set; }
    public string BikeCode { get; set; }
}

/// <summary>车灯</summary>
public class BikeLight
{
    public string Code { get; set; }
    public int Value { get; set; }
}

/// <summary>车旗</summary>
public class BikeFlag
{
    public string Code { get; set; }
    public string Value { get; set; }
}

/// <summary>车筐</summary>
public class BikeBucket
{
    public string Code { get; set; }
    public string Sp { get; set; }
}

/// <summary>特殊的自行车 A：多一个旗子</summary>
public class MyBikeA : Bike
{
    public virtual BikeFlag Flag { get; set; }
    public string FlagCode { get; set; }
}

/// <summary>特殊的自行车 B：多一个车筐</summary>
public class MyBikeB : Bike
{
    public virtual BikeBucket Bucket { get; set; }
    public string BucketCode { get; set; }
}

/// <summary>特殊的自行车 C：A 的子类，可共享</summary>
public class MyBikeC : MyBikeA
{
    public bool CanShared { get; set; }
}

/// <summary>上下文配置提供器（仅示例骨架，继承自实际使用的数据源提供器）</summary>
public class SampleContextConfigProvider : SqlContextConfigProvider
{
    protected override string ConnectionString => "数据库连接字符串";

    protected override void CreateModel(ModelBuilder modelBuilder)
    {
        // ---- 基类：类型判别的根，必须配判别字段 ----
        var bikeEntity = modelBuilder.Entity<Bike>();
        bikeEntity.HasKeyAttribute(p => p.Code).HasKeyIsSelfIncreased(false);
        // 没有特殊逻辑时只传判别字段名，使用 Obase 内置判别器
        bikeEntity.HasConcreteTypeDiscriminator("Type");
        // Bike 的 Type 字段是 1；若基类是抽象类，配一个如 -1 的哨兵值即可
        bikeEntity.HasConcreteTypeSign(1);
        bikeEntity.ToTable("Bike");

        // ---- 普通实体型 ----
        modelBuilder.Entity<BikeLight>().HasKeyAttribute(p => p.Code).HasKeyIsSelfIncreased(false);
        modelBuilder.Entity<BikeWheel>().HasKeyAttribute(p => p.Code).HasKeyIsSelfIncreased(false);
        modelBuilder.Entity<BikeFlag>().HasKeyAttribute(p => p.Code).HasKeyIsSelfIncreased(false);
        modelBuilder.Entity<BikeBucket>().HasKeyAttribute(p => p.Code).HasKeyIsSelfIncreased(false);

        // ---- 子类 A：既派生自 Bike，又自己还有子类，所以判别器它也要配 ----
        var myBikeAEntity = modelBuilder.Entity<MyBikeA>();
        myBikeAEntity.HasKeyAttribute(p => p.Code).HasKeyIsSelfIncreased(false);
        myBikeAEntity.DeriveFrom<Bike>();
        myBikeAEntity.HasConcreteTypeSign(2);
        // 关键：A 的判别器负责把 A（2）和 C（4）区分开，否则单查 A 查不到 C
        myBikeAEntity.HasConcreteTypeDiscriminator("Type");
        myBikeAEntity.ToTable("Bike");

        // ---- 子类 B：叶子类型，只需要判别值 ----
        var myBikeBEntity = modelBuilder.Entity<MyBikeB>();
        myBikeBEntity.HasKeyAttribute(p => p.Code).HasKeyIsSelfIncreased(false);
        myBikeBEntity.DeriveFrom<Bike>();
        myBikeBEntity.HasConcreteTypeSign(3);
        myBikeBEntity.ToTable("Bike");

        // ---- 孙类 C：派生自 A，但表仍然一致 ----
        var myBikeCEntity = modelBuilder.Entity<MyBikeC>();
        myBikeCEntity.HasKeyAttribute(p => p.Code).HasKeyIsSelfIncreased(false);
        myBikeCEntity.DeriveFrom<MyBikeA>();
        myBikeCEntity.HasConcreteTypeSign(4);
        myBikeCEntity.ToTable("Bike");

        // ---- 车灯的关联（Bike 与 BikeLight 一对一，落在 Bike 表） ----
        var bikeAssLight = modelBuilder.Association();
        // 关联端存进变量：同一个端要配多次时，必须复用这个对象
        var bikeEnd1 = bikeAssLight.AssociationEnd<Bike>();
        bikeEnd1.AssociationReference(p => p.Light).HasEnableLazyLoading(true);
        bikeEnd1.HasMapping("Code", "Code");
        bikeAssLight.AssociationEnd<BikeLight>().HasMapping("Code", "LightCode");
        bikeAssLight.ToTable("Bike");

        // ---- 车轮的关联（一对多，独立关联表） ----
        var bikeAssWheel = modelBuilder.Association();
        var bikeEnd2 = bikeAssWheel.AssociationEnd<Bike>();
        bikeEnd2.AssociationReference(p => p.Wheels).HasEnableLazyLoading(true);
        bikeEnd2.HasMapping("Code", "BikeCode");
        bikeAssWheel.AssociationEnd<BikeWheel>().HasMapping("Code", "Code");
        bikeAssWheel.ToTable("BikeWheel");

        // ---- 旗子的关联（只有 A 有旗子，落在 Bike 表） ----
        var mybikeAssFlag = modelBuilder.Association();
        var myBikeEnd1 = mybikeAssFlag.AssociationEnd<MyBikeA>();
        myBikeEnd1.AssociationReference(p => p.Flag).HasEnableLazyLoading(true);
        myBikeEnd1.HasMapping("Code", "Code");
        mybikeAssFlag.AssociationEnd<BikeFlag>().HasMapping("Code", "FlagCode");
        mybikeAssFlag.ToTable("Bike");

        // ---- 车筐的关联（只有 B 有车筐，落在 Bike 表） ----
        var mybikeAssBucket = modelBuilder.Association();
        var myBikeEnd2 = mybikeAssBucket.AssociationEnd<MyBikeB>();
        myBikeEnd2.AssociationReference(p => p.Bucket).HasEnableLazyLoading(true);
        myBikeEnd2.HasMapping("Code", "Code");
        mybikeAssBucket.AssociationEnd<BikeBucket>().HasMapping("Code", "BucketCode");
        mybikeAssBucket.ToTable("Bike");
    }
}
```

> **`AssociationEnd<T>()` 每调一次就新增一个关联端**（源码 `AssociationConfiguratorBuilder.AssociationEnd(Type)` 里 `_endCount++` 并 `Add`）。所以「同一个端配多次」必须先把返回值存进变量再复用，绝不能对同一个类型连写两遍 `AssociationEnd<Bike>()`——那会变成 3 个端，而 3 端隐式关联的端标签会变成 `ImplicitAssociation_Bike_Bike_Bike<>n` 这种形式，完整性检查随即报「关联端 End1 没有映射」。

**带参构造的继承链（实测通过）**：领域类的"仅用于反持久化"带参构造，只要**每级都能用同一个形态**，照样能配继承。以 `Order(code)` 一族为例：

```csharp
// ---- 根：抽象基类，只声明主键/表名/判别器，构造器与子类逐位对齐 ----
var orderEntityConfiguration = modelBuilder.Entity<Order>();
orderEntityConfiguration.HasKeyAttribute(p => p.Code).HasKeyIsSelfIncreased(false);
orderEntityConfiguration.ToTable("Order");                       // 链上所有类型都用这张表
orderEntityConfiguration.HasConcreteTypeDiscriminator("OrderType");  // 类里没有该属性时由 Obase 补 obase_gen_ct
orderEntityConfiguration.HasConcreteTypeSign(-1);                // 抽象类型不会被创建，给个哨兵值
orderEntityConfiguration.HasConstructor(Ctors.Get<Order>(typeof(string)))   //统一用 ConstructorInfo 重载
    .Map(p => p.Code).End();

// ---- 中间基类：自己也有派生类型，所以判别器 + 判别值都要配 ----
var cargoOrderEntityConfiguration = modelBuilder.Entity<CargoOrder>();
cargoOrderEntityConfiguration.DeriveFrom<Order>();               // 父类配置项必须已存在，否则 NRE
cargoOrderEntityConfiguration.HasKeyAttribute(p => p.Code).HasKeyIsSelfIncreased(false);
cargoOrderEntityConfiguration.HasConcreteTypeDiscriminator("OrderType");
cargoOrderEntityConfiguration.HasConcreteTypeSign(1);
cargoOrderEntityConfiguration.ToTable("Order");
cargoOrderEntityConfiguration.HasConstructor(Ctors.Get<CargoOrder>(typeof(string)))
    .Map(p => p.Code).End();

// ---- 叶子子类：判别值 + 同表 + 同形态（1 参、绑定到 string 元素）的构造器 ----
var expressOrderEntityConfiguration = modelBuilder.Entity<ProductExpressOrder>();
expressOrderEntityConfiguration.DeriveFrom<CargoOrder>();
expressOrderEntityConfiguration.HasKeyAttribute(p => p.Code).HasKeyIsSelfIncreased(false); // 见下方坑 2
expressOrderEntityConfiguration.HasConcreteTypeSign(2);
expressOrderEntityConfiguration.ToTable("Order");
expressOrderEntityConfiguration.HasConstructor(Ctors.Get<ProductExpressOrder>(typeof(string)))
    .Map(p => p.Code).End();                                     // 绑到父类声明的属性也解析得到
```

> 这条链配出来以后：五个类型只有一张 `Order` 表，多出一个 `obase_gen_ct`（映射字段 `OrderType`）判别列；**父类上的集合属性只在父类配一次**——`Order.OrderItems` 只需要一条 `Order↔OrderItem` 关联、`CargoOrder.Packages` 只需要一条 `CargoOrder↔Package` 关联，不用给每个子类各配一遍。反过来，**关联端是子类时**（`CargoOrder`、`ProductExpressOrder` 当端）自动映射取不到主键，见 §1.1 的"坑 2"，要显式 `HasMapping`。


判别器的实际行为：配好上面这套之后，**查 `Bike` 会查出 Bike、MyBikeA、MyBikeB、MyBikeC 的全部对象；查 `MyBikeA` 会查出 MyBikeA 和 MyBikeC；查 `MyBikeB`、`MyBikeC` 只查出自己**。这正是"A 和 B 都要配判别器"的由来。

`HasConcreteTypeDiscriminator` 的第二个参数是可选的判别器实例，接口是 `IConcreteTypeDiscriminator`，只有一个方法 `StructuralType Discriminate(object typeCode)`。内置判别器覆盖不了时才自己实现并传入：

```csharp
using System;

/// <summary>自定义具体类型判别器：把 typeCode 映射为本上下文中的结构化类型</summary>
public class BikeConcreteTypeDiscriminator : IConcreteTypeDiscriminator
{
    public StructuralType Discriminate(object typeCode)
    {
        if (typeCode == null)
            throw new ArgumentException("未能获取类型判别参数.");

        // 从模型里取具体的类型；此处获取模型的参数是此配置所属的上下文类型
        var model = GlobalModelCache.Current.GetModel(typeof(SampleContext));

        if (typeCode.ToString() == "1") return model.GetStructuralType(typeof(Bike));
        if (typeCode.ToString() == "2") return model.GetStructuralType(typeof(MyBikeA));
        if (typeCode.ToString() == "3") return model.GetStructuralType(typeof(MyBikeB));
        if (typeCode.ToString() == "4") return model.GetStructuralType(typeof(MyBikeC));

        throw new ArgumentException($"未知的类型判别参数值{typeCode}.");
    }
}

// 在 CreateModel 中这样使用（其余配置不变）：
// bikeEntity.HasConcreteTypeDiscriminator("Type", new BikeConcreteTypeDiscriminator());
```

> 6.4 差异：6.4 的 `HasConcreteTypeSign` 必须传字段名与值（`HasConcreteTypeSign("Type", 1)`），`HasConcreteTypeDiscriminator` 的参数顺序为"判别器在前、字段名在后"；6.5 改为 `HasConcreteTypeDiscriminator("Type")` + `HasConcreteTypeSign(1)`，**字段名只在配置判别器时写一次、由基类统一下发**。本文件全部示例按 6.5 写法给出（已用 `OdmValidator` 实测通过）。

> 原文（ObaseDoc）：Obase进阶使用/Obase如何配置继承关系_dotNet.md

---

## 2. 两个类之间的多个不同隐式关系

**【建模期】** 写在 `CreateModel` 里。

**什么场景该用**：两个类之间有不止一个引用属性（如员工既"工作的房间"又"管理的房间"）。Obase 默认认为两个类之间只存在**一种**隐式关系——由"两端类型"这一对标签决定——所以多条隐式关联会被推断成同一条，必须显式建多个隐式关联建造器，并**逐个声明关联端上的关联引用**，才能让不同的引用落到不同的隐式关联型上。

**关键点**：`modelBuilder.Association()` **每调用一次返回一个全新建造器**；`AssociationEnd<T>()` 在同一个建造器里分别取到各自那一端。文档原话："对于当两个类间有多种关系时 必须配置关联引用以保证不同的引用使用不同的隐式关联型"——即在该端上调用 `AssociationReference(p => p.Xxx)`，用属性本身来区分"这一端指的是哪个引用"。

**完整示例**：`Employee` ↔ `OfficeRoom`，两种关系——工作房间（一对一，随员工存在员工表）、管理的房间（一对多，独立关联表）。

```csharp
using System.Collections.Generic;
using Obase.Core;
using Obase.Core.Odm.Builder;
using Obase.Providers.Sql;   // 数据源提供器按实际使用的库替换

/// <summary>员工</summary>
public class Employee
{
    public string EmployeeCode { get; set; }
    public string Name { get; set; }

    /// <summary>工作的房间编码（冗余映射字段）</summary>
    public string WorkRoomCode { get; set; }

    /// <summary>工作的房间（一对一）</summary>
    public virtual OfficeRoom WorkRoom { get; set; }

    /// <summary>管理的房间（一对多）</summary>
    public virtual List<OfficeRoom> ManageRooms { get; set; }

    public override string ToString() => $"Employee;{{EmployeeCode-{EmployeeCode},Name-{Name}}}";
}

/// <summary>办公室房间</summary>
public class OfficeRoom
{
    public string RoomCode { get; set; }
    public string Name { get; set; }

    public override string ToString() => $"Room;{{RoomCode-{RoomCode},RoomName-{Name}}}";
}

public class SampleContextConfigProvider : SqlContextConfigProvider
{
    protected override string ConnectionString => "数据库连接字符串";

    protected override void CreateModel(ModelBuilder modelBuilder)
    {
        // ---- 配置 Employee ----
        var employeeConfig = modelBuilder.Entity<Employee>();
        employeeConfig.HasKeyAttribute(p => p.EmployeeCode).HasKeyIsSelfIncreased(false);
        employeeConfig.ToTable("Employee");

        // ---- 配置 OfficeRoom ----
        var officeRoomConfig = modelBuilder.Entity<OfficeRoom>();
        officeRoomConfig.HasKeyAttribute(p => p.RoomCode).HasKeyIsSelfIncreased(false);
        officeRoomConfig.ToTable("OfficeRoom");

        // ---- 关系 1：管理的房间（一对多，独立关联表 ManageRoom） ----
        var manageAssociationTypeConfiguration = modelBuilder.Association();
        var manageEndConfig = manageAssociationTypeConfiguration.AssociationEnd<Employee>();
        manageEndConfig.HasMapping("EmployeeCode", "EmployeeCode");
        // 两个类之间有多种关系时，必须配关联引用以区分隐式关联型
        manageEndConfig.AssociationReference(p => p.ManageRooms);
        manageAssociationTypeConfiguration.AssociationEnd<OfficeRoom>().HasMapping("RoomCode", "WorkRoomCode");
        manageAssociationTypeConfiguration.ToTable("ManageRoom");

        // ---- 关系 2：工作的房间（一对一，随 Employee 存进 Employee 表） ----
        var workAssociationTypeConfiguration = modelBuilder.Association();
        var workEndConfig = workAssociationTypeConfiguration.AssociationEnd<Employee>();
        workEndConfig.HasMapping("EmployeeCode", "EmployeeCode");
        // 同样是"Employee 端 + OfficeRoom 端"，靠这里的关联引用把它和上面的关系区分开
        workEndConfig.AssociationReference(p => p.WorkRoom);
        workAssociationTypeConfiguration.AssociationEnd<OfficeRoom>().HasMapping("RoomCode", "WorkRoomCode");
        workAssociationTypeConfiguration.ToTable("Employee");
    }
}
```

要点：

- **两个建造器必须来自两次独立的 `modelBuilder.Association()` 调用**，写在同一变量上会把第二条关系覆盖掉。
- `AssociationReference` 只要出现在**一端**上就足以区分该隐式关联型；另一端按映射推断即可。
- `ToTable` 决定关系落在哪张表：一对一且随员工存储时写 `"Employee"`；一对多需要独立表时写关联表名 `"ManageRoom"`。文档示例中两条关系都写成 `HasMapping("RoomCode", "WorkRoomCode")`，实际列名按库表结构写。

> **审阅提示（Obase 6.6.0 实测）**：上面这种合法的多条隐式关系在 `ValidationResult.ToString()` / `Configuration.ImplicitAssociationConfigurators` 里会表现为"同一端标签有 2 块"（`issues` 里出现「隐式关联重复: 端标签 Employee/OfficeRoom 共有 2 块」）。这不是缺陷：两条 `ImplicitAssociation_*` 都被各自导航引用，模型正常。判定冗余要看是否存在**没有任何实体导航引用的孤儿隐式关联型**，或同一关系的两个方向被错误拆成两块；不要把这里的多块误删成一块。

> 原文（ObaseDoc）：Obase进阶使用/Obase如何配置两个类之间的多个不同隐式关系_dotNet.md

---

## 3. 一个类和自己的关联

**【建模期】** 写在 `CreateModel` 里。

**什么场景该用**：关系的两个参与者是同一个类，例如省-市-区的父子层级、好友关系、组织树。自关联同样分隐式自关联（父子）和显式自关联（关系上有独有属性，如友好城市的建交时间）。

**关键点**：`AssociationEnd<Area>()` **调用两次都指向同一个类型**，`AssociationEnd<T>()` 靠调用顺序区分两个端——所以两端都必须在**同一个建造器**上依次取到，并且**每个端各自调用 `AssociationReference(...)` 指定自己那端的引用属性**（第一个端指向父级 `ParentArea`，第二个端指向子级集合 `SubAreas`）。父子身份靠**映射字段**区分：父端映射到本表主键 `Code`，子端映射到冗余字段 `ParentCode`。

**完整示例**：`Area` 自关联（父子层级）+ 显式自关联（友好区域）。

```csharp
using System;
using System.Collections.Generic;
using Obase.Core;
using Obase.Core.Odm.Builder;
using Obase.Providers.Sql;   // 数据源提供器按实际使用的库替换

/// <summary>区域（省/市/区）</summary>
public class Area
{
    public string Code { get; set; }
    public string Name { get; set; }

    /// <summary>父级区域代码——用来区分父子</summary>
    public string ParentCode { get; set; }

    /// <summary>父级区域</summary>
    public Area ParentArea { get; set; }

    /// <summary>子区域</summary>
    public List<Area> SubAreas { get; set; }

    /// <summary>友好区域（显式自关联）</summary>
    public List<FriendlyArea> FriendlyAreas { get; set; }
}

/// <summary>友好区域：关系上有独有属性 StartTime，所以是显式关联型</summary>
public class FriendlyArea
{
    public string AreaCode { get; set; }
    public string FriendlyAreaCode { get; set; }
    public DateTime StartTime { get; set; }

    public virtual Area Area { get; set; }
    public virtual Area Friend { get; set; }
}

public class SampleContextConfigProvider : SqlContextConfigProvider
{
    protected override string ConnectionString => "数据库连接字符串";

    protected override void CreateModel(ModelBuilder modelBuilder)
    {
        // ---- 注册区域 ----
        var areaEntity = modelBuilder.Entity<Area>();
        areaEntity.HasKeyAttribute(p => p.Code).HasKeyIsSelfIncreased(false);
        areaEntity.ToTable("Area");

        // ---- 隐式自关联：ParentArea / SubAreas 两端都是 Area，靠调用顺序区分 ----
        var areaArea = modelBuilder.Association();
        // 第一个 Area 端：映射主键 Code -> 本表 Code，引用指向"父级区域"
        var areaEnd1 = areaArea.AssociationEnd<Area>();
        areaEnd1.HasMapping("Code", "Code");
        areaEnd1.AssociationReference(p => p.ParentArea);
        // 第二个 Area 端：映射主键 Code -> 本表 ParentCode，引用指向"子区域集合"
        var areaEnd2 = areaArea.AssociationEnd<Area>();
        areaEnd2.HasMapping("Code", "ParentCode");
        areaEnd2.AssociationReference(p => p.SubAreas);
        // 与区域同表
        areaArea.ToTable("Area");

        // ---- 显式自关联：友好区域，两端用表达式区分（Area / Friend） ----
        var friendlyArea = modelBuilder.Association<FriendlyArea>();
        var friendlyAreaEnd1 = friendlyArea.AssociationEnd(p => p.Area);
        friendlyAreaEnd1.HasMapping("Code", "AreaCode");
        friendlyAreaEnd1.AssociationReference(p => p.FriendlyAreas);
        friendlyArea.AssociationEnd(p => p.Friend).HasMapping("Code", "FriendlyAreaCode");
        friendlyArea.ToTable("FriendlyArea");
    }
}
```

> **自关联一律手写，不要依赖推断。** 只要一个类型引用了它自己（`Parent`/`Children`、`Superior`/`Subordinates`、`Parent`/`IReadOnlyList<自类型>`……），就按下面四步把隐式自关联显式写出来，**不管两条引用的类型看起来多么"符合推断规则"**：
>
> 1. 一个 `modelBuilder.Association()` 建造器；
> 2. 两个 `AssociationEnd<自类型>()`，**各存一个变量**；
> 3. 每个端 `HasMapping(主键名, 列名)` 一次（主键列端写 `Code`/`Id`，外键列端写 `SuperiorCode`/`ParentId`），然后 **分两行** `AssociationReference(p => p.xxx)` 绑到各自的引用属性上；
> 4. 最后 `ToTable(表名)`。
>
> 为什么不能交给推断（三条实测依据）：
>
> - **两个端类型相同，推断分不清哪个端配哪个角色。** 谁是"本表主键列端"、谁是"外键列端"完全由配置顺序 + `AssociationReference` 绑定决定；一旦其中一个端已被别处的引用占用（`Category` 同时被 `CategoryAttribute` 以 `HasMapping("CategoryId", …)` 引用），推断出的端对应关系直接错误；
> - **漏写 `AssociationReference` 不报错、只静默丢引用**：两个端绑到同一条属性上，另一条落空，`Build()` 才抛 `无法为X的属性Y配置关联引用`；
> - **集合端是抽象集合（`IReadOnlyList<T>` / `IEnumerable<T>`）时推断根本建不出来**，只能靠自关联显式绑定（`District`、`Permission` 均属此类）。集合端写成 `List<T>` 或 `T[]` 时同样要手写自关联——两条引用的元素类型相同，推断会抛 `已存在相同关联端标签的关联引用`；**数组是受支持的形态，与 `List<T>` 同等待遇**，不要判成"不支持"。
>
> 另注意 `AssociationReference` 的形参是 `out PropertyInfo`，**不能串在 `HasMapping(...)` 长链上**（`CS1503`），必须先取端再分两行写。
>
> 实测：`District`、`Category`、`DisplayCategory`、`Permission` 四个自关联全部手写配置并通过 `OdmValidator`，导航一条没丢。`Ignore` 只适用于**属性指向接口/结构体、根本没有可绑定的关联型**的情形。
>
> 完整实测过程见 `worked-examples.md` 范例九与 `api-reference.md` §8.22。

要点：

- 隐式自关联的两端类型完全相同，**无法靠类型区分**，只能靠"第几端 + 该端声明的关联引用"来区分，配置顺序本身就是语义。
- 映射字段名（`Code` / `ParentCode`）是父子关系的实际落点：父端列保存父的区域号，子端列保存本行的父区域号，查询时按此回溯层级。
- 显式自关联（`Association<FriendlyArea>()`）两端同样是 `Area`，但可以用 `AssociationEnd(p => p.Area)` / `AssociationEnd(p => p.Friend)` 表达式精确指定，比隐式自关联更易读——**关系上要带属性时必须走显式关联型**。

> 原文（ObaseDoc）：Obase进阶使用/Obase如何配置一个类和自己的关联_dotNet.md

---

## 4. 隐式关联的显式化

**【建模期】** 写在 `CreateModel` 里（其中的取值器/设值器委托也是建模期配置的一部分）。

**什么场景该用**：多对多的隐式关联默认存于独立关联表。此时若想**按关联一端的属性筛选另一端**（典型例子：按分类名称查该分类下的产品），Obase 默认只能先查有筛选属性的一端、再用 `Include` 加载另一端，多一次联表。把概念上本是隐式关联的关系**加上独属于关系的属性**（如分类名称冗余到关联上），改为"**使用显式关联型的隐式关联**"，就可以直接查关联表再 `Include` 到目标端，把 `Category -> ProductCategory -> Product` 变成 `ProductCategory -> Product`，少一次联表。

**概念与做法**：

1. 该关系概念上仍是隐式关联，但为了能挂在关系上的属性，需要一个**实体化的显式关联型**（如 `ProductCategory`）来承载这些属性。
2. `modelBuilder.Association<ProductCategory>()` 把它配成显式关联型；**不要**设置 `HasVisible(false)`——文档原话："注意此处不需要设置 HasVisible 这里就应该是显式的 因为只有显式的关联型才能增加属性用于查询优化"。
3. 若领域模型里关联引用仍是 `List<Category>`（没有改成 `List<ProductCategory>`），就要把关联引用**指向显式关联型**：在**关联端**上调用 `AssociationReference("属性名", isMultiple)`，再配 `HasValueGetter` / `HasValueSetter` 在两个方向之间转换。这是本配置相比普通关联引用最大的差异：**关联引用的关联型是显式关联型，而不是"另外一端"**——注意这个"指向哪个关联型"是由**调用位置（哪个关联端）+ 取值器/设值器**决定的，不是由泛型实参决定的。
   注意方法的位置——是 `隐式关联建造器.AssociationEnd(...).AssociationReference(...)`，不是 `实体型配置.AssociationReference(...)`（后者不存在）；**关联引用上也不要写 `HasLeftEnd` / `HasRightEnd`——左右端是框架内部字段，配置时不必也不该设置**。详见下方「关联引用配在哪」。
4. 如果概念建模阶段就把关联引用定义成 `List<ProductCategory>` 了，则这一步转换不需要做，直接按普通显式关联配即可。

**完整示例**：`Product` ↔ `Category` 多对多，关联上带冗余属性 `CategoryName`。

```csharp
using System.Collections.Generic;
using System.Linq;
using Obase.Core;
using Obase.Core.Odm;
using Obase.Core.Odm.Builder;
using Obase.Providers.Sql;   // 数据源提供器按实际使用的库替换

/// <summary>产品</summary>
public class Product
{
    public string Code { get; set; }
    public string Name { get; set; }

    /// <summary>所属的分类</summary>
    public List<Category> Categories { get; set; }
}

/// <summary>产品分类</summary>
public class Category
{
    public int CategoryId { get; set; }
    public string Name { get; set; }

    /// <summary>分类下的产品</summary>
    public List<Product> Products { get; set; }
}

/// <summary>显式化的产品分类隐式关联型：把查询要用的分类名称冗余到这里</summary>
public class ProductCategory
{
    public string ProductCode { get; set; }
    public int CategoryId { get; set; }
    public string CategoryName { get; set; }

    public Product Product { get; set; }
    public Category Category { get; set; }
}

public class SampleContextConfigProvider : SqlContextConfigProvider
{
    protected override string ConnectionString => "数据库连接字符串";

    protected override void CreateModel(ModelBuilder modelBuilder)
    {
        // ---- 将产品配置为实体型 ----
        var productEntity = modelBuilder.Entity<Product>();
        productEntity.HasKeyAttribute(p => p.Code).HasKeyIsSelfIncreased(false);
        productEntity.ToTable("Product");

        // ---- 将分类配置为实体型 ----
        var categoryEntity = modelBuilder.Entity<Category>();
        categoryEntity.HasKeyAttribute(p => p.CategoryId).HasKeyIsSelfIncreased(true);
        categoryEntity.ToTable("Category");

        // ---- 配置显式化的隐式多对多关联型（不设 HasVisible） ----
        var implicitMultiAssociation = modelBuilder.Association<ProductCategory>();
        implicitMultiAssociation.AssociationEnd(p => p.Product).HasMapping("Code", "ProductCode");
        implicitMultiAssociation.AssociationEnd(p => p.Category).HasMapping("CategoryId", "CategoryId");
        implicitMultiAssociation.ToTable("ProductCategory");

        // ---- 产品端的关联引用：元素类型是关联型 ProductCategory ----
        // 关联引用配在关联端上；泛型实参是"被引对象组成的元组类型"，按目标元素的类型写
        implicitMultiAssociation.AssociationEnd(p => p.Product)
            .AssociationReference<ProductCategory>("Categories", true)
            // 取值器：List<Category> -> List<ProductCategory>
            .HasValueGetter(new DelegateValueGetter<Product, List<ProductCategory>>(p =>
            {
                if (p.Categories == null || p.Categories.Count == 0)
                    return null;
                return p.Categories.Select(q => new ProductCategory
                {
                    Category = q,
                    CategoryId = q.CategoryId,
                    CategoryName = q.Name,
                    Product = p,
                    ProductCode = p.Code
                }).ToList();
            }))
            // 设值器：List<ProductCategory> -> List<Category>
            .HasValueSetter<ProductCategory>((p, impValue) =>
            {
                if (impValue != null)
                {
                    if (p.Categories == null)
                        p.Categories = new List<Category>();
                    // 检查是否为自己的关联 以及去重
                    if (p.Code == impValue.ProductCode
                        && p.Categories.All(q => q != null && q.CategoryId != impValue.CategoryId))
                        p.Categories.Add(impValue.Category);
                }
            }, EValueSettingMode.Appending);
        // 不需要 HasLeftEnd/HasRightEnd：左右端由框架内部自动填，配置时不用管

        // ---- 分类端的关联引用 ----
        implicitMultiAssociation.AssociationEnd(p => p.Category)
            .AssociationReference<ProductCategory>("Products", true)
            .HasValueGetter(new DelegateValueGetter<Category, List<ProductCategory>>(p =>
            {
                if (p.Products == null || p.Products.Count == 0)
                    return null;
                return p.Products.Select(q => new ProductCategory
                {
                    Category = p,
                    CategoryId = p.CategoryId,
                    CategoryName = p.Name,
                    Product = q,
                    ProductCode = q.Code
                }).ToList();
            }))
            .HasValueSetter<ProductCategory>((p, impValue) =>
            {
                if (impValue != null)
                {
                    if (p.Products == null)
                        p.Products = new List<Product>();
                    // 检查是否为自己的关联 以及去重
                    if (p.CategoryId == impValue.CategoryId
                        && p.Products.All(q => q != null && q.Code != impValue.ProductCode))
                        p.Products.Add(impValue.Product);
                }
            }, EValueSettingMode.Appending);
    }
}
```

**关联引用配在哪、泛型参数写什么（以源码为准）**：

关联引用只能配在**关联端**上：`EntityTypeConfiguration<T>` 上没有 `AssociationReference` 方法（已用反射核对实际包，并用 `dotnet build` 复现：`CS1061: "EntityTypeConfiguration<Product>" 未包含"AssociationReference"的定义`；官方文档的关联端配置一节也已写明“这组方法只在关联端上提供,实体型配置上没有AssociationReference方法”）。`AssociationReference` 只存在于两个配置类上：

| 位置 | 可用重载 | 用途 |
|---|---|---|
| 显式关联端 `AssociationEndConfiguration<TAssociation, TEntity>` | `AssociationReference(表达式)`（单值/集合两个重载）、`AssociationReference(string name, bool isMultiple)` | 普通显式关联的关联引用 |
| 隐式关联端 `ImplicitAssociationConfigor.AssociationEndConfiguration<TEntity>` | 除上述外**多一个** `AssociationReference<TReferred>(string name, bool isMultiple)`（还多一个非泛型的 `AssociationReference(out PropertyInfo)`） | 按名称/多重性配置关联引用；「隐式关联显式化」用的就是它 |

**泛型参数 `TReferred` 不是"关联型"**：它表示**关联引用值的元组类型**，即被引对象组成的元组。源码把它送进运行时配置类的第二个类型实参——`typeof(AssociationReferenceConfiguration<,>).MakeGenericType(typeof(TEntity), typeof(TReferred))`（`ImplicitAssociationConfigor\AssociationEndConfiguration.cs:1381`），方法注释（`:1356-1360`）原文也是"被引对象组成的元组的类型"；关联型则由配置项的 `AssociationTypeFunc` 委托单独给出（`Builder\AssociationReferenceConfiguration.cs:202-216`）。同名的表达式重载里这个类型参数叫 `TAssociation`，语义相同，都取被引对象的类型。

所以「隐式关联显式化」必须写成 `隐式关联建造器.AssociationEnd(p => p.X).AssociationReference("属性名", isMultiple)`，**泛型实参不用写**——写成 `AssociationReference<ProductCategory>("Categories", true)` 也能编译，但那个类型实参只参与决定配置项的类型实参，取类型推断即可。上面的示例即按此改正，并已用 `OdmValidator` 实测通过（关联引用 `Categories` / `Products` 均正确指向关联型 `ProductCategory`，映射表 `ProductCategory`）。

> **`HasLeftEnd` / `HasRightEnd` 也不要写——左右端是框架内部字段，配置时不需要考虑。** 它们只声明在 `IAssociationReferenceConfigurator` 上（这些 `I*Configurator` 接口是**给建模管道用的**，用于对配置项做特定修改，常规配置不涉及），公共类上是 `internal` + 显式接口实现，链式调用编译不过；而且 `AssociationReference` 创建配置时会自动把左端名设为本端名，右端名由 Obase 依据关联端与多重性推断。详见 `api-reference.md` §8.19。

配好之后，运行期就可以直接按冗余属性筛选、再 `Include` 目标端（只有一次联表）：

```csharp
// 运行期查询：按分类名称查下属产品，借助冗余属性 CategoryName 直接过滤关联表
var productCategories = context.CreateSet<ProductCategory>()
    .Where(p => p.CategoryName == "产品分类B")
    .Include(p => p.Product)
    .ToList();
```

运行期部分见 advanced-configs-runtime.md。

> 原文（ObaseDoc）：Obase进阶使用/Obase如何配置隐式关联的显式化_dotNet.md

---

## 5. 属性简单序列化

**【建模期】** 写在 `CreateModel` 里。

**什么场景该用**：某个属性在类里是一个复合值（数组、集合、自定义格式），但**不需要独立存储**，只要把它整段序列化后塞进**一个字段**即可。典型例子：商品图片集合 `string[] GoodsPhotos` 以 JSON 存在一列里。

**自定义属性序列化器时，优先继承 `Obase.Core.Common.TextSerializer`。** 它是 Obase 为 `ITextSerializer` 提供的默认抽象基类，已实现接口的四个方法：字符串入口直接调用子类的转换方法，流入口由基类按 UTF-8 读写。子类只需重写下面两个方法，不必再声明接口或重复写流处理代码。

| | 实现基类 / 接口 | 需要实现的方法 | 什么时候用 |
|---|---|---|---|
| 一般场景（**推荐**） | `TextSerializer`（抽象基类） | `DoDeserialize(string, Type)`、`DoSerialize(object)`，只处理"对象 ↔ 字符串" | JSON、逗号分隔这类文本格式 |
| 精细控制流 | `ITextSerializer`（接口） | `Deserialize(Stream, Type)`、`Serialize(object, Stream)`、`Deserialize(string, Type)`、`Serialize(object)`，比 `TextSerializer` 多两个针对流的处理方法 | 需要对流本身做特殊处理时 |

**`UseSerializer` 的四个重载**：两个接 `TextSerializer`、两个接 `ITextSerializer`，每类中各有一个用泛型参数给出原始类型、一个用 `Type` 参数给出原始类型。属性类型是 `string[]` 时，用 `UseSerializer<string[]>(new JsonTextSerializer())` 这种"泛型给原始类型"的写法最省事。

**取值器/设值器还要不要配**：`Attribute(p => p.Xxx)` 走表达式配置，会自动配好取值器与设值器，所以**通常不需要再单独配**；只有手动配置（如 `Attribute(name, type)`）时才需要自己补。

**完整示例**：`Goods.GoodsPhotos`（`string[]`）以 JSON 存进单列。

```csharp
using Newtonsoft.Json;
using Obase.Core;
using Obase.Core.Common;     // TextSerializer / ITextSerializer 所在命名空间
using Obase.Core.Odm.Builder;
using Obase.Providers.Sql;   // 数据源提供器按实际使用的库替换

/// <summary>商品</summary>
public class Goods
{
    /// <summary>商品ID</summary>
    public long GoodsId { get; set; }

    /// <summary>商品照片集合</summary>
    public string[] GoodsPhotos { get; set; }
}

/// <summary>
///     普通的 JSON 序列化器
///     通过 TextSerializer 简化实现 只需要处理字符串和对象的转换
///     大多数场景下推荐使用此类
/// </summary>
public class JsonTextSerializer : TextSerializer
{
    /// <summary>对给定的文本实施反序列化，以重建对象（图）。</summary>
    protected override object DoDeserialize(string serializationText, Type objType)
    {
        return JsonConvert.DeserializeObject(serializationText, objType);
    }

    /// <summary>对指定的对象或以该对象为根的对象图实施文本序列化。</summary>
    protected override string DoSerialize(object obj)
    {
        return JsonConvert.SerializeObject(obj);
    }
}

public class SampleContextConfigProvider : SqlContextConfigProvider
{
    protected override string ConnectionString => "数据库连接字符串";

    protected override void CreateModel(ModelBuilder modelBuilder)
    {
        // ---- 配置商品实体型 ----
        var goods = modelBuilder.Entity<Goods>();
        // 主键
        goods.HasKeyAttribute(p => p.GoodsId).HasKeyIsSelfIncreased(true);
        // 自定义 GoodsPhotos 属性
        goods.Attribute(p => p.GoodsPhotos)
            // 使用 Json 序列化器；泛型参数必须是属性的原始类型 string[]
            .UseSerializer<string[]>(new JsonTextSerializer())
            // 设为 255 长：超过 255 会令数据库建表类型变为 Text，方便存储
            .HasMaxcharNumber(255);
        // 映射表
        goods.ToTable("Goods");
    }
}
```

`UseSerializer<TValue>` 的泛型参数是属性的**原始类型**（这里 `string[]`），它会在反序列化时作为 `DoDeserialize` 的第二个参数传入，用于辅助还原。

> 本节代码已在 `Obase.Core` 上实测：`TextSerializer` 与 `ITextSerializer` 两种写法都能通过 `OdmValidator` 的完整性检查。
> 示例里的 `Newtonsoft.Json` 只是为了让序列化器可运行；换成 `System.Text.Json` 或任何序列化库都不影响 Obase 侧的配置写法。

需要精确控制流时改用 `ITextSerializer`（注意它多出的两个流方法也必须实现）：

```csharp
using System;
using System.IO;
using Obase.Core.Common;

/// <summary>
///     逗号分隔的序列化器
///     实现 ITextSerializer 接口 可以较为精细的控制流的读写
///     在需要对流进行特殊处理的场景下可以使用
/// </summary>
public class CommaSplitSerializer : ITextSerializer
{
    /// <summary>对给定的数据实施反序列化，以重建对象（图）。</summary>
    public object Deserialize(Stream serializationStream, Type objType)
    {
        // Utils.GetUtf8StringFromStream 会将流全部读入内存，适用于数据量较小的场景
        return Utils.GetUtf8StringFromStream(serializationStream).Split(",");
    }

    /// <summary>对指定的对象或以该对象为根的对象图实施序列化。</summary>
    public void Serialize(object obj, Stream serializationStream)
    {
        // 此处 obj 肯定是 string[]
        Utils.WriteUtf8StringToStream(string.Join(",", (string[])obj), serializationStream);
    }

    /// <summary>对给定的文本实施反序列化，以重建对象（图）。</summary>
    public object Deserialize(string serializationText, Type objType)
    {
        return serializationText.Split(",");
    }

    /// <summary>对指定的对象或以该对象为根的对象图实施文本序列化。</summary>
    public string Serialize(object obj)
    {
        // 此处 obj 肯定是 string[]
        return string.Join(",", (string[])obj);
    }
}

// 配置写法与上面一致，只是换成接口重载：
// goods.Attribute(p => p.GoodsPhotos)
//     .UseSerializer<string[]>(new CommaSplitSerializer())
//     .HasMaxcharNumber(255);
```

> 原文（ObaseDoc）：Obase进阶使用/Obase如何配置属性简单序列化_dotNet.md

---

## 6. 属性复杂序列化

**【建模期】** 写在 `CreateModel` 里。

**什么场景该用**：要序列化的不只是"一个属性的值"，而是**一个相对独立、内部互相引用的对象整体**——对象之间存在互相引用甚至循环引用，或者属性的定义类型是**接口 / 抽象类**。6.5.0 新增的序列化对象模型（SOdm）就是为此设计的：它用 DTO 存储对象，用**属性 / 构造函数 / 引用**三种配置指导序列化与反序列化；序列化时为每个对象分配唯一临时 ID 存进 DTO 的引用字段，反序列化时再换回具体对象，从而解决循环引用。接口或抽象类属性只要**把具体实现类型/子类注册为序列化实体型**即可（运行时的对象一定是具体类型）。

**与简单序列化的区别**：

- 简单序列化把**原始对象**直接交给用户序列化器；复杂序列化在 `UseSerializationModel(true)` 后会**把 SOdm 生成的 DTO 交给序列化器**。没启用 `UseSerializationModel(true)` 的属性仍然走老逻辑。
- 因此复杂序列化的属性配置要**同时**做两件事：`UseSerializer(...)` 给出序列化器 + `UseSerializationModel(true)` 启用序列化模型。
- 复杂序列化需要额外用 `modelBuilder.SerializationEntity<T>()` 声明每个参与序列化的类型。

**SOdm 的三种配置与硬约束**：

- `Attribute(...)`：**一定存储于 DTO 中**，且只支持 Obase 基元类型。
- `Reference(...)`：**一定不存储于 DTO 中**——只存序列化过程中分配的唯一临时 ID。因此集合成员必须是**已注册的序列化实体**（形式上是内联展开进 DTO，而不是作为 Reference 声明为"另一张表/另一端"）——即把 `Component` 注册为序列化实体后，`List<Component>` 这种成员才会被正确内联。
- `Constructor(...)`：给出**反序列化用的构造函数**，参数要能对上 DTO 里的属性/引用；与建模期 `HasConstructor` 是两件事，别混。

**建模期配置的最小形态**（实测形态）：

```csharp
//1) 声明参与序列化的类型
modelBuilder.SerializationEntity<Component>();

//2) 在属性上启用复杂序列化，并逐项指明 DTO 的构成
var componentPropertyConfiguration = componentEntityConfiguration.Attribute(p => p.Sub, typeof(string));
componentPropertyConfiguration.UseSerializer(new JsonSerializerAdapter());
componentPropertyConfiguration.UseSerializationModel(true);
//Attribute / Reference / Constructor 三种元素配置写在序列化模型里
```

**易错点**：

| 现象 | 原因 |
|---|---|
| 复杂序列化没生效、存的还是原始对象 | 只调了 `UseSerializer(...)`，漏了 `UseSerializationModel(true)` |
| 反序列化后集合成员是 `null` | 成员类型没注册成序列化实体（`SerializationEntity<T>()`），被当成 Reference 只存了 ID |
| 循环引用仍然栈溢出 | 该属性没走复杂序列化（仍是简单序列化），用户序列化器自己处理不了环 |

> 复杂序列化是 6.5.0 才有的能力，**6.4 及更早版本没有**；在旧版本上只能退回简单序列化，并接受"循环引用需由序列化器自行处理"的限制。

---

## 7. 本节易错清单

1. 只给子类写 `DeriveFrom`，忘了把**基类**也 `modelBuilder.Entity<TBase>()` 注册成结构化类型。
2. 子类与父类的 `ToTable` 写了不同的表名，子类独有字段无处存放。
3. 中间基类漏配 `HasConcreteTypeDiscriminator`——A 有子类 B、C、B 又有子类 D 时，A 和 B **都要**配，否则单查 B 查不到 D。
4. 以为基类配了判别器子类就不用配；或反过来给**叶子**子类也配判别器（叶子只需 `HasConcreteTypeSign`）。
5. 判别值用了 `bool` / `double` 等类型——只接受 `string` / `short` / `int` / `long`。
6. 判别字段名在不同层级写得不一致，或忘在基类上配判别字段就直接调 `HasConcreteTypeSign`（会抛"没有找到类型判别字段"）。
7. 把子类独有字段配成非空——插入其他子类时该字段会被置空，必然失败。
8. 两个类之间有多条引用时只写了一次 `modelBuilder.Association()`，第二条关系覆盖了第一条。
9. 多关系场景下忘了调用 `AssociationReference(...)`，两条隐式关联被推断成同一条。
10. 关联引用配到了错误的一端，导致"工作的房间"和"管理的房间"的映射对调。
11. 自关联只调用了一次 `AssociationEnd<Area>()`——隐式关联至少要两个端才能建成。
12. 自关联两端没各自声明 `AssociationReference`，或两端映射都写了 `Code`，父子字段分不开。
13. 隐式关联显式化时顺手写了 `HasVisible(false)`，把关联型降级成隐式，冗余属性失去查询价值。
14. 手动配 `AssociationReference("Xxx", true)` 时名称写错或大小写不符（会抛"无法在实体型内找到关联引用"）。
15. 在关联引用上手写 `HasLeftEnd` / `HasRightEnd`（左右端是内部字段，配置面没有入口也不需要写——见 `api-reference.md` §8.19），或把「隐式关联显式化」的 `AssociationReference` 写到实体型配置上——两者都编译不过（见 §4「关联引用配在哪」）。
16. 手动配置（`Attribute(name, type)`）的序列化属性没配取值器/设值器；序列化器必须在取值器设值器**之后**设置。
17. `UseSerializer<TValue>` 的泛型实参写成容器的具体实现类型而不是属性的声明类型（本例应为 `string[]`）。
18. 序列化字段长度没给足，JSON 被截断——`HasMaxcharNumber` 超过 255 时 MySql/PostgreSql 才会变成 Text 类型（SqlServer 阈值是 500），长期会长的字段直接给足长度。
19. 复杂序列化只写了 `UseSerializer(...)` 却漏了 `UseSerializationModel(true)`，结果原始对象被直接丢给序列化器。
20. SOdm 里把 `HasParameter(..., needStorage: true)` 的取值器当成"反序列化时调用"——`true` 是"序列化时取值存进 DTO"，反序列化注入用 `false`。
21. 复杂序列化时把集合成员当跨表 `Reference` 声明，而不是把成员类型注册成序列化实体让其内联进 DTO。
22. 以为没配的对象也会被序列化——序列化时碰到未配置的对象会**跳过**，反序列化自然也还原不回来。
