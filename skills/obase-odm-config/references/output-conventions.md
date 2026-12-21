# 输出约定（完整版）

> 本文件是 `SKILL.md`「输出与交付要点」对应的输出约定完整版（原「输出约定」），包含：交付形态（独立静态类 + 静态方法）、拆分的两条理由与两种拆分方式、调用方入口、新建 `<领域>.Infrastructure` 项目、校验工程放哪儿、引用哪个 Obase 版本、其余约定（命名/注释/ToTable/别名等）。

## 输出约定

### 交付形态：独立静态类 + 静态方法

配置代码**写在一个独立的静态类的静态方法里**，不要直接写进上下文类：

```csharp
namespace <领域项目>.Infrastructure
{
    /// <summary>
    ///     <领域>的对象数据模型配置
    /// </summary>
    public static class OdmConfiguration
    {
        /// <summary>配置对象数据模型</summary>
        /// <param name="modelBuilder">对象数据模型建造器</param>
        public static void Configure(ModelBuilder modelBuilder)
        {
            //配置班级
            var classEntityConfiguration = modelBuilder.Entity<Class>();
            classEntityConfiguration.HasKeyAttribute(p => p.Id).HasKeyIsSelfIncreased(true);
            classEntityConfiguration.ToTable(nameof(Class));

            //……其余配置
        }
    }
}
```

### 拆分的两条理由，任意一条成立就拆

**不要把所有类型堆进一个 `Configure`**。命下面任意一条就要拆成多个静态类：

| 触发条件 | 说明 |
|---|---|
| **① 要配的包不止一个** | 典型如 `Domain.*` 这组包：各包普遍有同名类型（`Attribute`、`Sku`、`OrderItem`、`IGoods`……），堆在一起必然撞 `CS0104`；更要紧的是**顺序**——下层包的类型必须在上层包被注册前就 `Entity<T>()` 过 |
| **② 只有一份领域模型，但配置写出来太长** | **单个项目、单个包、没有同名冲突时也照样拆**。几百行挤在一个方法里，读者只能靠肉眼滚屏找类型，评审时也没法按主题看 diff。这是**可读性**要求，和多包无关——两者地位相同，不要因为"只有一个包"就默认不拆 |

**判据（机械可查，别凭感觉）**：`Configure` 方法体超过 **约 120 行**，或者**单体类的类型数超过 ~10 个**，或者类里已经出现"//—— 分隔注释——"在给同一方法分段，就拆。**宁可拆早，不要拆晚**：拆分对调用方完全透明（入口只多一行调用），事后再拆则要动所有已验证过的代码。

> **拆分同时解决验证效率问题**：拆成多个静态类之后，入口里可以**逐层放开调用**、每层跑一次校验，把错误收敛到刚放开的那一层——这就是 `configuring.md`「分段配置与验证：先底层、后上层」的做法。所以拆分不只是为了可读性，也是**分段验证的前提**（一个巨型 `Configure` 里没法只验证一部分）。

> **拆分不是"每个类型一个文件"**：一个静态类可以放同一主题下的若干个类型（如"客户相关"、"商品相关"、"订单相关"），只要成员数按上面判据控制在可读范围内。文件数爆炸到"一个类型一个类"同样是种不可读。

### 拆分方式一（多包）：一个包一个静态类，集中在一个文件夹里，由 `OdmConfiguration` 按引用链从上到下调用

**结构：配置放一个独立文件夹，一个包一个文件、一个包一个静态类。**

```
<领域项目>.Infrastructure/
├─ OdmConfigurations/
│   ├─ OdmConfiguration.cs                          //唯一入口，按引用链顺序调用各包
│   ├─ DomainCommonOdmConfiguration.cs          //1. Domain.Common
│   ├─ DomainAuthenticationOdmConfiguration.cs  //2. Domain.Authentication（依赖 Common）
│   ├─ DomainBuyingOdmConfiguration.cs          //3. Domain.Buying（依赖 Common）
│   ├─ DomainGoodsOdmConfiguration.cs           //4. Domain.Goods
│   └─ DomainMtoOdmConfiguration.cs             //5. Domain.Mto
└─ MyDomain.Infrastructure.csproj
```

**入口只做编排，不写任何类型配置**：

```csharp
namespace MyDomain.Infrastructure.OdmConfigurations
{
    /// <summary>
    ///     对象数据模型配置入口：按引用链从上到下逐个调用各包的配置
    /// </summary>
    public static class OdmConfiguration
    {
        /// <summary>配置全部包的对象数据模型</summary>
        /// <param name="modelBuilder">对象数据模型建造器</param>
        public static void Configure(ModelBuilder modelBuilder)
        {
            //顺序 = 包引用链的方向：被依赖的包在前，依赖方在后。
            //这样下层包的类型一定已经 Entity<T>() 注册过，上层包推断关联时不会报"未在模型中注册"。
            //注意：这就是"注册顺序"本身——隐式关联的端必须先注册，写成 AssociationEnd<T>() 时就会校验。
            DomainCommonOdmConfiguration.Configure(modelBuilder);          //Common 在最底层，谁都不依赖
            DomainAuthenticationOdmConfiguration.Configure(modelBuilder);  //依赖 Common
            DomainBuyingOdmConfiguration.Configure(modelBuilder);          //依赖 Common
            DomainGoodsOdmConfiguration.Configure(modelBuilder);
            DomainMtoOdmConfiguration.Configure(modelBuilder);
        }
    }
}
```

**每个包一个静态类**，只放这个包的类型，命名 `Domain<包名>OdmConfiguration`：

```csharp
namespace MyDomain.Infrastructure.OdmConfigurations
{
    /// <summary>Domain.Common 的对象数据模型配置</summary>
    public static class DomainCommonOdmConfiguration
    {
        /// <summary>为该包的全部领域类型写配置</summary>
        /// <param name="modelBuilder">对象数据模型建造器</param>
        public static void Configure(ModelBuilder modelBuilder)
        {
            //只出现 Domain.Common 里的类型
        }
    }
}
```

| 要点 | 说明 |
|---|---|
| 调用顺序 | **按包引用链从上到下**：`Domain.X` 依赖 `Domain.Y` 时，**Y 在前、X 在后**。顺序依据取自各包 nuspec 的 `dependency`（实测这组包：`Common` 谁都不依赖；`Authentication` / `Buying` 依赖 `Common`；`Goods` / `MTO` 无领域包依赖） |
| 为什么要这个顺序 | 推断在给上层包建关联时，端类型必须**已在模型里注册**。下层包配晚了，轻则 `XX未在模型中注册.`，重则被推断成隐式关联、表归属全错 |
| 类名 | `Domain<包名>OdmConfiguration`，带包名才能一眼看出归属；同一个包版本不同也天然分开 |
| 别名范围 | 从"文件内"缩小到"**每个静态类文件内**"——同名类型（`Attribute`、`Sku`、`OrderItem`）在不同文件里各写各的别名，互不干扰 |
| 表名 | `ToTable` 用业务名（`"Attribute"`、`"Sku"`），**别把别名写进映射表** |
| 单包但配置很长 | 用下面的「拆分方式二」按**主题**拆，不要因为"只有一个包"就退回一个大方法 |
| 校验入口 | 仍只调 `OdmConfiguration.Configure(modelBuilder)`，拆分对调用方透明 |

### 拆分方式二（单个模型、单个包）：按主题拆静态类

**只有一个领域模型、也不涉及多个包，但类型多到 `Configure` 写不下**时，按**业务主题 / 类型族 / 领域模块**切分，维度任选一个、保持一致即可：

```
<领域项目>.Infrastructure/
├─ OdmConfigurations/
│   ├─ OdmConfiguration.cs                  //唯一入口，只做编排
│   ├─ MemberOdmConfiguration.cs            //客户、会员、账户
│   ├─ GoodsOdmConfiguration.cs             //商品、类目、规格、属性
│   ├─ OrderOdmConfiguration.cs             //订单、订单项、支付、发货
│   └─ CommonOdmConfiguration.cs            //行政区域、媒体资源、字典等公共类型
└─ <领域项目>.Infrastructure.csproj
```

**入口只做编排**，和方式一完全一样：

```csharp
public static class OdmConfiguration
{
    public static void Configure(ModelBuilder modelBuilder)
    {
        //顺序按"谁先被谁引用"排：被引用的类型先注册。
        //彼此不引用的主题之间顺序无所谓；有依赖的主题（如订单里引用商品）必须把被引用的放前面。
        //两条硬依赖同样落在这个调用顺序上：隐式关联的端要先 Entity<T>()、继承要父类在子类之前。
        CommonOdmConfiguration.Configure(modelBuilder);
        MemberOdmConfiguration.Configure(modelBuilder);
        GoodsOdmConfiguration.Configure(modelBuilder);
        OrderOdmConfiguration.Configure(modelBuilder);
    }
}
```

**每个主题一个静态类**，命名 `<主题>OdmConfiguration`：

```csharp
namespace <领域项目>.Infrastructure.OdmConfigurations
{
    /// <summary>商品主题的对象数据模型配置：商品、类目、规格、属性</summary>
    public static class GoodsOdmConfiguration
    {
        /// <summary>配置商品主题的全部类型</summary>
        /// <param name="modelBuilder">对象数据模型建造器</param>
        public static void Configure(ModelBuilder modelBuilder)
        {
            //一个主题放 10 个类型以内为宜，超了就换模型再开一个类
        }
    }
}
```

| 要点 | 说明 |
|---|---|
| 顺序 | 按"**谁先被谁引用**"排（与包引用链同一套道理）：订单引用商品，商品就在前。互不引用的主题之间顺序无所谓，但**别依赖"碰巧能跑"**——被引用者一律前置 |
| 类名 | `<主题>OdmConfiguration`；主题名用**业务词**（`Order` / `Goods` / `Member`），不要用 `Part1` / `Part2` / `More` 这类无意义后缀 |
| 一个类放多少 | 一个主题 10 个类型以内为宜；某主题特别大（如订单）就按子领域再拆（`OrderOdmConfiguration` + `PaymentOdmConfiguration` + `ShippingOdmConfiguration`） |
| 跨主题的引用 | 关联两端的类型在不同文件里是正常的——只要两个 `Entity<T>()` 都在、顺序对即可；显式关联若跨两个主题，把它放在**两端都已注册之后**的那个文件里，或统一收进一个 `RelationsOdmConfiguration` |
| 别用文件夹套文件夹 | 一个 `OdmConfigurations/` 平铺即可；真到需要二级目录时，说明拆分粒度该重估了 |


### 调用方只留一行

调用方已有的 `CreateModel(ModelBuilder modelBuilder)` **只保留一行调用**（两种拆分方式都一样）：

```csharp
protected override void CreateModel(ModelBuilder modelBuilder)
{
    OdmConfiguration.Configure(modelBuilder);
}
```

**这样做的原因**：同一个静态方法既是被调用的配置入口，又是自检验证的输入——校验器直接调它，**不存在"线上配置"与"校验副本"两份代码**。所以**不得**在校验工程里重抄一遍配置。

### 调用方没有上下文配置类时：新建 `<领域项目名>.Infrastructure` 项目

若调用方**没有**提供上下文配置类（`ContextConfigProvider` 的子类）及其所在项目，则新建一个项目承载配置本体：

1. **新建一个项目，命名为「领域类项目名称 + `.Infrastructure`」**。领域类项目叫 `MyDomain`，新项目就叫 **`MyDomain.Infrastructure`**；若方案里已有 `<领域项目>.Infrastructure`（或等价的 `Infrastucture` 拼写），**复用它**，不要另起一个。
2. **在该项目里引用 Obase**——引用哪个版本见下节「引用哪个 Obase 版本」；需要数据库驱动时再加对应包。
3. 该项目引用领域类项目。
4. 目标框架跟随领域类项目；领域类项目是 `netstandard2.x` 时，Infrastructure 项目可用 `netstandard2.x` 或更高的现代 TFM（如 `net9.0`）——取方案里其他项目通用的那个。

### 校验工程放哪儿：先看解决方案里有没有能"跑一次"的工程

**动手建之前先看一眼方案**——方案里往往已经有现成的位置，别为了校验再新建一个：

| 方案现状 | 校验器放哪 |
|---|---|
| 已有测试工程 | 写成一条测试用例（推荐，能随 CI 复跑） |
| 有可 `dotnet run` 的入口工程 | 放进入口工程，`dotnet run` 时跑一遍 |

> 用命令行驱动构建与校验时，**判定通过的唯一依据是落盘日志里的 `IsValid = True`，不是"命令没报错"**：`dotnet build 2>&1 \| Select-String ...` 这类写法的退出码来自管道最后一段，失败会被吞掉；`Select-Object -First N` 会提前掐断程序。完整清单见 `references/post-generation-checklist.md` C2.2。
| **一个可运行的工程都没有**（常见于纯类库解决方案：只有几个 `TargetFramework=net10.0` 的类库，解决方案里没有 exe） | **在交付目录之外**建一个临时控制台工程（如 `<方案根>/.odmvalidation/xxx.Validation`）只用于校验；交付报告里说明"校验工程是临时的、未纳入解决方案"，别把它塞进调用方的解决方案里当产出 |
| 没有可运行工程 | **在交付目录之外**建一个临时控制台工程（如 `<方案根>/.odmvalidation/<项目>Validation`）只用于校验；交付报告里说明"校验工程是临时的、未纳入解决方案"，别把它塞进调用方的解决方案里当产出 |

不管放哪儿，校验器都只干一件事：`OdmConfiguration.Configure(modelBuilder)` 一行。**不要为了"能跑起来"改交付的配置静态类**（例如把校验器塞进领域项目、或让领域项目去引用 `Obase.Core`）。

**新项目里只产出两样东西：**

| 产出 | 说明 |
|---|---|
| **配置静态类** | `OdmConfiguration.cs`（多包时为 `OdmConfigurations/` 下的入口 + 各包静态类），即 `Configure(ModelBuilder)` 本体 |
| **校验工程** | `OdmValidator` 子类 + 可 `dotnet run` 的入口（见 `SKILL.md` 第 4 步与 `post-generation-checklist.md` C2） |

**不产出上下文配置类**——`ContextConfigProvider` 子类（即 `CreateModel` 的宿主）**由调用方自己建立**。交付时只需说明一句话的接法：

```csharp
protected override void CreateModel(ModelBuilder modelBuilder)
{
    OdmConfiguration.Configure(modelBuilder);   // 配置本体在这个静态方法里
}
```

目录与命名沿用方案既有风格；方案里没有可参考的先例时，按本文件「输出约定」的判据决定：需要拆分（多包，或单模型但配置过长）就用 `OdmConfigurations/` 文件夹 + 一个主题/包一个静态类，否则用单个 `OdmConfiguration.cs`，校验入口用 `<领域项目名>.OdmValidation`（与该 Infrastructure 项目同级或作为其子工程均可）。

### 引用哪个 Obase 版本

除 `Obase.Core` 外，还要按需引用 `Obase.Providers.Sql` / 具体数据库提供器 / `Obase.LogicDeletion` / `Obase.MultiTenant` 等扩展包——**所有 Obase 包引用同一个版本**，不要混版本。

**版本从哪儿来，按下面的顺序定：**

| 顺序 | 来源 | 怎么做 |
|---|---|---|
| 1 | **要被配置的项目（及其所在解决方案）已引用了 Obase** | **沿用它现有的版本**——查 `PackageReference`、`Directory.Packages.props`（集中式包管理）、`Directory.Build.props`，以及 `obj/project.assets.json` 里解析出的实际版本。**同一解决方案内各项目必须一致**，不要在一个项目里换成别的版本 |
| 2 | **项目没有引用 Obase、但机器上有可用的包源** | 引用**官方 NuGet 上的最新正式版**：查 `https://api.nuget.org/v3-flatcontainer/<包名>/index.json` 的 `versions` 列表，取**最后一个不含 `-` 的版本号**（带 `-rc` / `-beta` / `-preview` 的是预发布版，不要用） |
| 3 | **查不到（离线、源被墙、私有源无此包）** | **停下来向调用方要版本号**，不要凭记忆写一个、也不要写下"最新版"这类占位符——`PackageReference` 的 `Version` 必须是确定值，否则还原直接失败 |

两个 `Obase.Core` 的取值示例（**示例用本 Skill 支持的最低版本 6.5.0，不是让你照抄的固定值**；实际写配置时按上面的规则 2 现查，查到几就写几）：

```xml
<!-- 需要数据库驱动时，驱动包与 Obase.Core 用同一个版本 -->
<PackageReference Include="Obase.Core" Version="6.5.0" />
<PackageReference Include="Obase.Providers.Sql" Version="6.5.0" />
```

**注意别把"技能适用版本"和"包引用版本"搞混**：本 Skill 适用于 Obase **6.5+**，但工程里引用的必须是**一个具体版本**（上面规则 2 得到的那个，通常就是最新正式版）。**只在显式配置了 6.5 之前的版本时才需要提示调用方升级**——本 Skill 的写法（尤其是 6.5 的继承判别器写法）在 6.4 及更早版本上不成立；6.5 及之后各版本之间按推断与 API 的差异不足以影响选择，直接取最新正式版即可。

### 其余约定

- 沿用调用方已有的变量命名风格；没有既有风格时用 `<类型名>Configuration`（显式关联/隐式关联可用 `<端1><端2>Configuration`）。
- 每段配置前加一行注释说明配的是哪个类型/哪条关系，例如 `//配置班级`、`//配置班级和学生的关系`。
- 映射表名与类型名相同时，`ToTable(nameof(User))` 与 `ToTable("User")` 均可；与类型名不同时用字符串字面量。
- 表名/列名**可以是 SQL 保留字**（例如领域类 `Order` → `ToTable("Order")`）：Obase 的 SQL 提供器给所有标识符加 `[]`（SqlServer）或反引号（MySql/Sqlite），见 `SqlStorageStructMappingProvider` 里 `CREATE TABLE [{name}]` / `CREATE TABLE \`{name}\``。所以别为了避开保留字去改表名，改了反而与既有库不一致。
- **同名类型的消歧顺序**：先按「多包时」拆成每包一个静态类文件（物理隔离），文件内仍重名的再起 `using` 别名（`GoodsAttributeType`、`BuyingOrderItem`、`GoodsSku`…）。**别名只用于代码里的类型名，`ToTable` 仍写业务名**（`"Attribute"`、`"Sku"`），别把别名写进映射表。
- 只输出改动涉及的配置，不要顺手重排或重写调用方已有的其他配置。
- 用中文注释，与被配置代码的语言保持一致。
