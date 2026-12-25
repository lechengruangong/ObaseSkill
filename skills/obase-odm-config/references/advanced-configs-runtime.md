# Obase 运行期配置与扩展点（.NET 6.5+）

> 溯源：各节末尾的「原文」给出官方文档仓库的相对路径。在线查看请拼在
> https://github.com/lechengruangong/ObaseDoc/blob/main/ 之后（中文文件名需 percent 编码）。

**适用版本：Obase 6.5+**；本文件蒸馏自 Obase 官方文档，覆盖运行期配置（逻辑删除、多租户、并发、通知、DI、结构映射、连接池、事务、预热）与扩展点（映射模块、建模管道、兼容 Sql 数据源、模型查看器）。纯建模内容（继承、序列化等）见 `advanced-configs-modeling.md`。

| 场景 | 去哪节 |
|---|---|
| 数据不真删，只置标记位 | §1 逻辑删除 |
| 多客户共用一套表，按客户隔离 | §2 多租户 |
| 多人同时改同一行，要自动合并不报错 | §3 并发处理策略 |
| 对象增删改后要通知外部系统 | §4 对象更改通知 |
| 给 Obase 注入自己的实现，或理解 Obase 自己的 IoC | §5 依赖注入 |
| 改了领域类想让数据库表跟着变 | §6 结构映射 |
| 连接池名称/大小要调，或要看池内状态 | §7 连接池 |
| 一段业务要跨多次 SaveChanges 原子提交 | §8 事务处理 |
| 想让首次请求不背建模型/建池的开销 | §9 预热器 |
| 要打印 SQL、拦截删除、看管道事件 | §10 映射模块 |
| 要给所有表加前缀、批量改配置 | §11 建模管道扩展 |
| 用非官方驱动连兼容 Sql 语法的库（达梦等） | §12 连接兼容的 Sql 数据源 |
| 想人工核对配出来的模型到底长什么样 | §13 查看模型映射关系 |

---

## 1. 逻辑删除

**【建模期】+【上下文/DI 注册期】**

**什么场景该用**：某些对象不允许从数据源真实删除，只能用某个字段标识状态，已置位的记录不再参与查询（如"访问记录可被用户删除，但后台分析仍需要这些数据"）。引入包（引用传递通常只需数据源提供器 + 插件）：

```xml
<!-- 下面的 x.x.x 必须替换：与项目里 Obase.Core 一致；没有现成引用时看 `output-conventions.md`「引用哪个 Obase 版本」，现查官方 NuGet 的最新正式版 -->
<PackageReference Include="Obase.LogicDeletion" Version="x.x.x" />
<PackageReference Include="Obase.Providers.MySql" Version="x.x.x" />
```

引用插件后，模型配置中多出扩展配置 `LogicDeletionExtensionConfiguration<TEntity>`，由实体型或关联型配置对象调用 `HasExtension` 取得。

**代码方式与标注方式的区别**：
- **代码方式**（写在 `CreateModel` 里）：`HasDeletionMark` 指定类内哪个属性是删除标记；`HasDeletionField` 指定数据源里的删除字段名。二者按需选择，但 **Sql 数据源下两种情况都要求映射表内存在该字段**。
- **标注方式**（`LogicDeletionAttribute(string deletionField)` 打在**类**上给出数据源字段名；`LogicDeletionMarkAttribute` 打在**属性/字段**上把该成员声明为删除标记）。标注的删除属性**必须是 `bool`**，否则抛 `ArgumentException("逻辑删除属性必须为bool类型")`。标注方式本质是把上述两个方法的入参交给特性。

```csharp
using System;
using Microsoft.AspNetCore.Builder;
using Microsoft.Extensions.DependencyInjection;
using Obase.Core;
using Obase.Core.Odm.Builder;
using Obase.LogicDeletion;
using Obase.Providers.MySql;

/// <summary>访问记录：类内定义了逻辑删除属性</summary>
[LogicDeletion("Deleted")]                  // 标注方式：数据源中用于逻辑删除的字段名
public class VisitRecord
{
    public int OwnerId { get; set; }
    public int VisitorId { get; set; }
    public DateTime VisitTime { get; set; }

    [LogicDeletionMark]                     // 标注方式：本属性即删除标记
    public bool Deleted { get; set; }
}

public class DataContextConfigProvider : MySqlContextConfigProvider
{
    protected override string ConnectionString => "数据库连接字符串";

    protected override void CreateModel(ModelBuilder modelBuilder)
    {
        // 用了标注方式则此处无需再配逻辑删除；下列为等价的代码方式
        var visitRecord = modelBuilder.Entity<VisitRecord>();
        visitRecord.HasKeyAttribute(p => p.OwnerId).HasKeyAttribute(p => p.VisitorId)
            .HasKeyIsSelfIncreased(false);
        visitRecord.ToTable(nameof(VisitRecord));

        var ext = visitRecord.HasExtension<LogicDeletionExtensionConfiguration<VisitRecord>>();
        ext.HasDeletionMark(p => p.Deleted);        // 类内有该属性
        // ext.HasDeletionField("Deleted");         // 数据源字段名与属性名不一致时再补这一行

        // 类内没有定义该属性时：只配 HasDeletionField，不配 HasDeletionMark
        // var other = modelBuilder.Entity<OtherRecord>();
        // other.HasExtension<LogicDeletionExtensionConfiguration<OtherRecord>>().HasDeletionField("Deleted");
    }
}

public class DataContext : ObjectContext
{
    public DataContext() : base(new DataContextConfigProvider())
    {
        this.EnableLogicDeletion();   // 希望本上下文一直启用，就写在构造函数里
    }
}

public class Program
{
    public static void Main(string[] args)
    {
        var builder = WebApplication.CreateBuilder(args);
        builder.Services.AddTransient<DataContextConfigProvider>();
        builder.Services.AddTransient<DataContext>();
        var app = builder.Build();

        var context = app.Services.GetService<DataContext>();
        context.EnableLogicDeletion();   // 启用后查询默认过滤删除标记为 true 的记录，保存时为该字段赋值

        // 查询会自动附加「删除字段 == false」条件
        var record = context.CreateSet<VisitRecord>().FirstOrDefault(p => p.OwnerId == 1 && p.VisitorId == 2);

        context.CreateSet<VisitRecord>().RemoveLogically(record);    // 标记移除
        context.CreateSet<VisitRecord>().RecoveryLogically(record);  // 标记恢复
        context.CreateSet<VisitRecord>().DeleteLogically(p => p.OwnerId > 50);     // 直接逻辑删除符合条件的对象
        context.CreateSet<VisitRecord>().RecoveryLogically(p => p.OwnerId > 50);
        context.SaveChanges();

        app.Run();
    }
}
```

**逻辑删除只生效于查询基点**：在 A 上配置逻辑删除，`CreateSet<A>()` 会过滤掉已逻辑删除的 A；但 B 引用了 A、查询 B 时用 `Include` 一并查出的 A **不会**被处理。`RemoveLogically(实体)` / `RecoveryLogically(实体)` 仅适用于上下文查出的对象；未在类内定义删除属性的类型，新对象请用 `DeleteLogically` / `RecoveryLogically`。

> 原文（ObaseDoc）：Obase进阶使用/Obase如何配置逻辑删除_dotNet.md

---

## 2. 多租户

**【建模期】+【上下文/DI 注册期】**

**什么场景该用**：一套系统服务多个租户，业务对象需按租户区分，每个租户只查到自己（以及被标为全局）的数据。

```xml
<!-- 下面的 x.x.x 必须替换：与项目里 Obase.Core 一致；没有现成引用时看 `output-conventions.md`「引用哪个 Obase 版本」，现查官方 NuGet 的最新正式版 -->
<PackageReference Include="Obase.MultiTenant" Version="x.x.x" />
<PackageReference Include="Obase.Providers.MySql" Version="x.x.x" />
```

引用后模型配置中多出 `MultiTenantExtensionConfiguration<TEntity>`，同样由实体型或关联型配置对象调用 `HasExtension` 取得。**Sql 数据源下无论类内是否定义租户属性，映射表内都必须存在租户字段。**

**租户字段类型**：`string` / `int` / `long` / **`Guid`** 四种。`HasTenantIdMark` 有四个重载，分别对应这四种类型；直接用 `HasTenantIdField` 时第二个参数传 `typeof(string)` / `typeof(int)` / `typeof(long)` / `typeof(Guid)`；`HasGlobalTenantId` 的取值同样受这四种类型约束。

类型不符的报错分两种（均在**调用配置方法时立刻**抛出，不是等到构造模型）：
- 传了四种之外的类型 → `ArgumentException("多租户主键属性必须为string,int,long,Guid类型中的一种")`
- **`HasGlobalTenantId(x)` 的 `x` 类型与已配置的租户 ID 类型不符** → `ArgumentException("多租户主键属性与全局租户ID值类型不符.")`；此外没先配 `HasTenantIdMark`/`HasTenantIdField` 就调 `HasGlobalTenantId`，会先抛 `ArgumentException("需要先设置多租户主键属性.")`

> 注意：`ITenantIdReader.GetTenantId()` 的返回值**不参与**这个类型校验——它只在查询/保存时经依赖注入被现取、用来算过滤条件与写入值。

**隔离如何生效**：`EnableMultiTenant()` 向上下文注册映射模块——在**查询**管道 `BeginQuery` 上追加"租户字段 == 当前租户ID"（启用全局租户时再多 `OrElse` 一个全局 ID）；在**保存**管道 `BeginSavingUnit` 上为主对象与映射对象写入租户字段值。租户 ID 每次经依赖注入的 `ITenantIdReader` 现取。

```csharp
using System;
using Microsoft.AspNetCore.Builder;
using Microsoft.AspNetCore.Http;
using Microsoft.Extensions.DependencyInjection;
using Obase.Core;
using Obase.Core.Odm.Builder;
using Obase.MultiTenant;
using Obase.Providers.MySql;

public class RoutePageVisitRecord
{
    public int RecordId { get; set; }
    public int VisitorId { get; set; }
    public DateTime VisitTime { get; set; }
}

public class DataContextConfigProvider : MySqlContextConfigProvider
{
    protected override string ConnectionString => "数据库连接字符串";

    protected override void CreateModel(ModelBuilder modelBuilder)
    {
        var routeRecord = modelBuilder.Entity<RoutePageVisitRecord>();
        routeRecord.HasKeyAttribute(p => p.RecordId).HasKeyIsSelfIncreased(true);
        routeRecord.ToTable(nameof(RoutePageVisitRecord));

        var ext = routeRecord.HasExtension<MultiTenantExtensionConfiguration<RoutePageVisitRecord>>();
        ext.HasTenantIdField("TenantId", typeof(string));   // 类内无租户字段
        // ext.HasTenantIdMark(p => p.TenantId);            // 类内有租户属性时改用这个（string/int/long/Guid 四个重载）
        // ext.HasGlobalTenantId("00000000");               // 需要"全局租户"对象时配置
        // ext.HasLoadingGlobal(true);                      // 配了全局 ID 后，要让每个租户查到它需置 true
    }
}

public class DataContext : ObjectContext
{
    public DataContext() : base(new DataContextConfigProvider())
    {
        this.EnableMultiTenant();   // 希望一直启用就写在构造函数里
    }
}

/// <summary>租户ID读取器</summary>
public class TenantIdReader : ITenantIdReader
{
    private readonly IHttpContextAccessor _contextAccessor;

    public TenantIdReader(IHttpContextAccessor contextAccessor) => _contextAccessor = contextAccessor;

    public object GetTenantId()
    {
        var context = _contextAccessor?.HttpContext;
        return context?.Request.Query["TenantId"];   // 也可从请求头等位置取
    }
}

public class Program
{
    public static void Main(string[] args)
    {
        var builder = WebApplication.CreateBuilder(args);
        builder.Services.AddControllers();
        builder.Services.AddTransient<DataContextConfigProvider>();
        builder.Services.AddTransient<DataContext>();
        builder.Services.AddHttpContextAccessor();   // 供读取器取当前请求信息

        var app = builder.Build();

        // 为 Obase 注入租户ID读取器；注意注入类型必须是 ITenantIdReader，不能只注入实现类
        var oBuilder = ObaseDependencyInjection.CreateBuilder<DataContext>();
        oBuilder.AddSingleton<ITenantIdReader, TenantIdReader>(_ =>
            new TenantIdReader(app.Services.GetService<IHttpContextAccessor>()));
        oBuilder.Build();

        var context = app.Services.GetService<DataContext>();
        context.EnableMultiTenant();

        var record = new RoutePageVisitRecord { VisitTime = DateTime.Now, VisitorId = 1 };
        context.Attach(record);   // 保存时自动写入租户字段
        context.SaveChanges();

        app.Run();
    }
}
```

> 原文（ObaseDoc）：Obase进阶使用/Obase如何配置多租户_dotNet.md

---

## 3. 并发处理策略

**【建模期】**

**什么场景该用**：多进程/线程并发写同一数据源，需要 Obase 自动处理冲突而不是直接抛异常（如订单登记人数：多线程同时把 b 改成 b+1，结果应累加到 b+2）。

冲突分三类：**重复创建**（创建主键相同的对象）、**版本冲突**（修改时对象已被其他线程/进程修改）、**更新幻影**（修改时对象已被删除）。**重复创建与更新幻影可由数据源返回信息判断**（重复插入相同主键异常、未能更新任何数据）；**版本冲突一般表现为数据错误，不能靠数据源返回信息判断**，必须靠版本键。

`EConcurrentConflictHandlingStrategy` 取值行为：

| 取值 | 行为 | 能处理哪些冲突 |
|---|---|---|
| `Ignore` | 发生并发时不做任何处理 | 全部三类 |
| `ThrowException` | 抛特定异常告知调用方；**默认策略，用它可以不配置** | 全部三类 |
| `Overwrite` | 用当前对象覆盖原有对象 | 重复创建、版本冲突 |
| `Combine` | 将当前对象与旧对象的属性合并 | 重复创建、版本冲突 |

（文档另列第 5 种"重建对象策略"：发生异常时将当前对象作为新对象创建，用于处理更新幻影。源码枚举里的对应取值是 **`Reconstruct`**，所以该枚举是 `Ignore` / `ThrowException` / `Overwrite` / `Combine` / `Reconstruct` 五个值。）

**版本键**：`HasVersionAttribute` 配置，用于检测修改时的版本冲突；**要处理版本冲突必须配版本键**，可配多个。可用会发生并发冲突的属性，或用时间戳标识最后修改时间，凡能区分对象最后被谁修改的属性都可以。**属性合并策略**：仅在并发策略为 `Combine` 时对相关属性配 `HasCombinationHandler`——**它挂在属性配置对象上**（`entity.Attribute(p => p.Xxx).HasCombinationHandler(...)`），不在实体型配置上。取 `EAttributeCombinationHandlingStrategy` 三值——`Overwrite`（覆盖，强制覆盖对方版本的值，**默认**）、`Ignore`（忽略当前属性，承认对方版本的值）、`Accumulate`（把当前版本属性值的增量累加到对方版本，**只支持数值型属性**）。已预见不会发生版本冲突就不必配版本键；并发策略不是 `Combine` 就不必配属性合并策略。

```csharp
using System.Collections.Generic;
using Obase.Core.Odm.Builder;
using Obase.Providers.MySql;

/// <summary>订单</summary>
public class Order
{
    public int OrderId { get; set; }
    public int Signed { get; set; }                 // 已登记人数
    public List<SignUp> SignUpList { get; set; }
}

/// <summary>订单登记</summary>
public class SignUp
{
    public int OrderId { get; set; }
    public int SignUpNum { get; set; }
}

public class DataContextConfigProvider : MySqlContextConfigProvider
{
    protected override string ConnectionString => "数据库连接字符串";

    protected override void CreateModel(ModelBuilder modelBuilder)
    {
        var orderConfiguration = modelBuilder.Entity<Order>();
        orderConfiguration.HasKeyAttribute(p => p.OrderId).HasKeyIsSelfIncreased(true);
        orderConfiguration.ToTable(nameof(Order));

        // 并发策略配置为版本合并
        orderConfiguration.HasConcurrentConflictHandlingStrategy(
            EConcurrentConflictHandlingStrategy.Combine);
        // Signed 会因并发出错，配置为版本键
        orderConfiguration.HasVersionAttribute(p => p.Signed);
        // 为 Signed 配置版本合并策略为累加
        orderConfiguration.Attribute(p => p.Signed)
            .HasCombinationHandler(EAttributeCombinationHandlingStrategy.Accumulate);

        // 此处省略订单登记的实体型配置，以及订单与订单登记之间关系的配置
    }
}

public class DataContext : ObjectContext
{
    public DataContext() : base(new DataContextConfigProvider()) { }
}
```

调用时正常执行"新增订单登记 + 修改订单已登记人数 + 一起保存"即可，Obase 会按配置把已登记人数累加至正确值。

> 原文（ObaseDoc）：Obase进阶使用/Obase如何配置并发处理策略_dotNet.md

---

## 4. 对象更改通知

**【建模期】+【上下文/DI 注册期】**

**什么场景该用**：创建、修改、删除对象并保存后，需要向其他系统或中间件发通知实现内部协作（如点击广告的记录落库时同步向统计中间件发消息）。**该功能包含在 Obase 本体中，不需要额外引用软件包。**

**开启方式**（`noticeEntityConfig` 即要通知的实体型或关联型配置对象）：
- `HasNoticeAttributes(new List<string> { "Description", "Background" })`：参数为属性名，这些属性的值会包含在通知内。
- `HasNoticeAttributes()`：无参版本通知所有属性，**会覆盖有参方法配置的属性**。
- `HasNotifyCreation(true)`：新对象在上下文中保存时通知。
- `HasNotifyDeletion(true)`：旧对象被删除后于上下文中保存、或使用就地删除方法（`Delete`）时通知。
- `HasNotifyUpdate(true)`：旧对象被修改后于上下文中保存、或使用就地修改方法（`NewAttribute` 和 `IncreaseAttribute`）时通知。

**通知里包含哪些值**：`IChangeNoticeSender.Send` 的参数 `ChangeNotice` 是抽象类，按变更类型有两个实现类——`ObjectChangeNotice`（`EChangeNoticeType.ObjectChange`）与 `DirectlyChangingNotice`（`EChangeNoticeType.DirectlyChanging`）。通知对象内部包含对象变更行为、对象的属性及其取值、对象标识等信息，按需取值即可。

```csharp
using System;
using Microsoft.AspNetCore.Builder;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Logging;
using Newtonsoft.Json;
using Obase.Core;
using Obase.Core.MappingPipeline;
using Obase.Core.Odm.Builder;
using Obase.Providers.MySql;

public class AdvRecord
{
    public string UserId { get; set; }
    public string AdvId { get; set; }
    public DateTime ClickTime { get; set; }
}

public class DataContextConfigProvider : MySqlContextConfigProvider
{
    protected override string ConnectionString => "数据库连接字符串";

    protected override void CreateModel(ModelBuilder modelBuilder)
    {
        var record = modelBuilder.Entity<AdvRecord>();
        record.HasKeyAttribute(p => p.UserId).HasKeyAttribute(p => p.AdvId).HasKeyIsSelfIncreased(false);
        record.ToTable(nameof(AdvRecord));

        record.HasNoticeAttributes();      // 通知所有属性；只通知部分属性改用具参重载
        record.HasNotifyCreation(true);    // 创建时通知
        // record.HasNotifyDeletion(true); // 删除时通知
        // record.HasNotifyUpdate(true);   // 修改时通知
    }
}

public class DataContext : ObjectContext
{
    public DataContext() : base(new DataContextConfigProvider())
    {
        this.EnableChangeNotice();   // 希望默认启用就写在构造方法里
    }
}

/// <summary>更改消息发送器</summary>
public class ChangeNoticeSender : IChangeNoticeSender
{
    private readonly ILoggerFactory _logger;

    public ChangeNoticeSender(ILoggerFactory logger) => _logger = logger;

    public void Send(ChangeNotice notice)
    {
        // notice.Type 为 ObjectChange 时是 ObjectChangeNotice（Attributes / ObjectKeys）；
        // 为 DirectlyChanging 时是 DirectlyChangingNotice（Criteria / DirectlyChangeType / NewValues）
        _logger?.CreateLogger<ChangeNoticeSender>().LogWarning(JsonConvert.SerializeObject(notice));
    }
}

public class Program
{
    public static void Main(string[] args)
    {
        var builder = WebApplication.CreateBuilder(args);
        builder.Services.AddControllers();
        builder.Services.AddTransient<DataContextConfigProvider>();
        builder.Services.AddTransient<DataContext>();

        var app = builder.Build();

        // 注入类型必须是 IChangeNoticeSender，不能只注入实现类
        var oBuilder = ObaseDependencyInjection.CreateBuilder<DataContext>();
        oBuilder.AddSingleton<IChangeNoticeSender, ChangeNoticeSender>(_ =>
            new ChangeNoticeSender(app.Services.GetService<ILoggerFactory>()));
        oBuilder.Build();

        var context = app.Services.GetService<DataContext>();
        context.EnableChangeNotice();

        var record = new AdvRecord { UserId = "U1", AdvId = "A1", ClickTime = DateTime.Now };
        context.Attach(record);
        context.SaveChanges();   // 按配置调用 IChangeNoticeSender 发送通知

        app.Run();
    }
}
```

> 原文（ObaseDoc）：Obase进阶使用/Obase如何配置对象更改通知_dotNet.md

---

## 5. 依赖注入

**【上下文/DI 注册期】**

**什么场景该用**：需要为 Obase 的扩展点（`IChangeNoticeSender`、`ITenantIdReader`、`IObaseConnectionPoolConfiguration`、`ILoggerFactory`）提供具体实现；或应用层本身没引用依赖注入框架。Obase 的 DI 服务分**单例**（只在首次获取时创建，此后同一对象）与**多例**（每次获取都新建）。它一开始就是为上下文服务的，所以**注册服务要先按上下文类型创建配置建造器，获取服务也要提供上下文类型**。

**与 Microsoft.Extensions.DependencyInjection 的关系**：两者互不替代。多数情况下应用层已引用 MS DI，用 Obase DI 只是为了实现 Obase 要求的那个接口；若应用层没有引用 DI 框架，也可以直接用 Obase DI。典型组合：上下文与配置提供器交给 MS DI（按**多例 Transient** 注册），Obase 自己的扩展点交给 Obase DI；扩展点实现需要 MS DI 管理的服务时，用**委托重载**注册，在委托里从 `app.Services` 取出并手工构造。

**服务容器建造器 API**（`ServiceContainerBuilder`，经 `ObaseDependencyInjection` 静态方法获得，也可自行构造）：

```csharp
public static ServiceContainerBuilder CreateBuilder(Type contextType);
public static ServiceContainerBuilder CreateBuilder<TContext>() where TContext : ObjectContext;

// AddSingleton / AddTransient 各有 6 个重载（下列以 AddSingleton 为例，AddTransient 完全对称）
public ServiceContainerBuilder AddSingleton(Type serviceType);
public ServiceContainerBuilder AddSingleton(Type serviceType, Type implementType);
public ServiceContainerBuilder AddSingleton<TService>();
public ServiceContainerBuilder AddSingleton<TService, TServiceImplement>() where TServiceImplement : TService;
public ServiceContainerBuilder AddSingleton<TService>(Func<ServiceContainer, object> factory);
public ServiceContainerBuilder AddSingleton<TService, TServiceImplement>(Func<ServiceContainer, object> factory);

public ServiceContainer Build();
```

不带委托的版本一律"根据反射获取到的**第一个公开或非公开构造函数**创建"；`(serviceType, implementType)` / `<TService, TServiceImplement>` 把**注册类型**与**构造类型**分开；委托版本的创建方式由委托决定，其参数是当前服务容器，可用它的 `GetService` 取已注册的服务实例。生命周期由 `EServiceLifetime` 表示，只有 `Singleton` 与 `Transient` 两个值（`AddSingleton` / `AddTransient` 与之对应；枚举定义见源码 `Obase.Core/DependencyInjection\EServiceLifetime.cs`）。

获取服务用 `Obase.Core.Common` 命名空间下 `Utils` 的两个方法：`GetDependencyInjectionService<T>(contextType)` 找不到时抛异常，`GetDependencyInjectionServiceOrNull<T>(contextType)` 找不到时返回空；取到的实例行为取决于注册时是单例还是多例。**`Build()` 应在应用程序域中仅调用一次，重复调用会抛异常。**

```csharp
using System;
using Obase.Core;
using Obase.Core.Common;

/// <summary>服务A：构造函数无参数</summary>
public class ServiceA
{
    public DateTime Now { get; } = DateTime.Now;
}

/// <summary>服务B：构造函数依赖服务A</summary>
public class ServiceB
{
    public ServiceA ServiceA { get; }
    public ServiceB(ServiceA serviceA) => ServiceA = serviceA;
}

/// <summary>服务C：构造函数需要一个 DateTime 参数</summary>
public class ServiceC
{
    public DateTime CreateTime { get; }
    public ServiceC(DateTime createTime) => CreateTime = createTime;
}

public class SampleContext : ObjectContext
{
    public SampleContext(ContextConfigProvider provider) : base(provider) { }
}

public static class Demo
{
    public static void Run()
    {
        // Obase 的 DI 可将已注册的服务类型作为其他服务的构造参数，故 A、B 无需指定构造方式；
        // C 需要一个 DateTime，必须用委托确定构造方式。这段代码应当只被调用一次。
        ObaseDependencyInjection.CreateBuilder<SampleContext>()
            .AddTransient<ServiceA>().AddTransient<ServiceB>()
            .AddTransient<ServiceC>(_ => new ServiceC(DateTime.Now))
            .Build();

        var serviceA = Utils.GetDependencyInjectionService<ServiceA>(typeof(SampleContext));
        // ServiceB 已注册、Program 未注册，所以此处返回 null
        var program = Utils.GetDependencyInjectionServiceOrNull<Program>(typeof(SampleContext));
    }
}
```

> 原文（ObaseDoc）：Obase进阶使用/Obase如何配置依赖注入_dotNet.md
> 原文（ObaseDoc）：Obase基础知识/Obase的依赖注入建造器Api_dotNet.md

---

## 6. 结构映射

**【上下文/DI 注册期】**

**什么场景该用**：新建或修改了领域模型之后，还需要对存储数据源做相应修改，过程繁琐且容易出错。结构映射会根据当前配置的对象数据模型在数据源内**建立和修改表结构**。

**注意事项（照文档如实转述）**：结构映射需要**多次探测数据源的表结构，性能开销很大**，应当作为**开发时迁移数据库或建立数据库时的工具**使用，**不要在生产环境中使用**。某个上下文的对象数据模型只会建造一次，所以**结构映射也只会执行一次**。此外它**需要对应数据源的管理权限**，凭据没有此权限会抛出相应的异常。（他处补充：启用后会在模型首次构建后建表，推荐仅在需要建表时使用一次。）

**开启方式**：在上下文配置提供器中重写 `protected override bool EnableStructMapping { get; }`，返回 `true` 时，在建造对象数据模型之后就会执行结构映射。

**涉及的提供程序接口**：提供器侧是 `protected virtual IStorageStructMappingProvider CreateStorageStructMappingProvider(StorageSymbol storageSymbol)`（基类默认返回 `null`，Sql 抽象层在 `EnableStructMapping` 为真时返回其实现），`IStorageStructMappingProvider` 负责建表、加字段、扩字段、探测表/字段/索引是否存在；执行侧由 `StorageStructMappingExecutor` 驱动整条流程。

> 命名澄清：Obase 中**不存在** `IStorageStructMappingExecutor` 这个类型（`Obase.Core` 下与之最接近的是 `IStructMappingExecutor`，`StorageStructMappingExecutor.cs` 直接实现它）。请以 `IStorageStructMappingProvider`（提供器规范，`Obase.Core/IStorageStructMappingProvider.cs`）与 `IStructMappingExecutor`（执行器，`Obase.Core/Odm/Builder/IStructMappingExecutor.cs`）两个类型为准。

**影响字段定义的三类属性配置**：

```csharp
attrConfig.HasMaxcharNumber(500);  // 最大字符数，仅限字符串类型
attrConfig.HasPrecision(10);       // 精度，只支持为映射类型 decimal 设置精度
attrConfig.HasNullable(true);      // 是否可空，对主键不生效
```

字符串长度超过 255（SqlServer 为 500）时会被升级为 Text 字段以保存长文本；默认字符串长度 MySql/SqlServer/PostgreSQL 均为 40（Sqlite 不适用）。`decimal` 精度取值应在 0–28 之间；默认精度 MySql (65,0)、SqlServer (38,0)、PostgreSQL (65,0)，Sqlite 不适用。

```csharp
using Obase.Core;
using Obase.Core.Odm.Builder;
using Obase.Providers.MySql;

public class Goods
{
    public int GoodsId { get; set; }
    public string Name { get; set; }
    public decimal Price { get; set; }
    public string Remark { get; set; }
}

public class DataContextConfigProvider : MySqlContextConfigProvider
{
    protected override string ConnectionString => "数据库连接字符串";

    // 开启结构映射：建造对象数据模型之后立即建表/改表。仅供开发时迁移或建库，严禁生产环境启用
    protected override bool EnableStructMapping => true;

    protected override void CreateModel(ModelBuilder modelBuilder)
    {
        var goods = modelBuilder.Entity<Goods>();
        goods.HasKeyAttribute(p => p.GoodsId).HasKeyIsSelfIncreased(true);
        goods.ToTable(nameof(Goods));

        goods.Attribute(p => p.Name).HasMaxcharNumber(100).HasNullable(false);
        goods.Attribute(p => p.Price).HasPrecision(10);
        goods.Attribute(p => p.Remark).HasMaxcharNumber(1000);   // 超过 255，升级为 Text 字段
    }
}

public class DataContext : ObjectContext
{
    public DataContext() : base(new DataContextConfigProvider()) { }
}
```

> 原文（ObaseDoc）：Obase进阶使用/Obase如何配置结构映射_dotNet.md

---

## 7. 连接池

**【上下文/DI 注册期】**

**什么场景该用**：默认连接池配置已能较好完成连接池化，但某些情况下需调整配置；或需查看连接池状态分析问题。Obase 用**依赖注入配置接口实现**的方式配置连接池，可配项只有两个：`Name`（连接池名称，为空或空字符串时用默认值 `Obase ConnectionPool`）与 `MaximumPoolSize`（最大大小，小于等于 0 时用默认值 100）。

**查看连接池信息**：经 `ObaseConnectionPool.Current` 获取当前应用程序域的连接池，其上有 `Statistics`（简要）与 `StatisticsFully`（完整）。简要输出的典型形式为 `MySql ConnectionPool / Pool: 5/5, Get wait: 0, GetAsync wait: 0`，四段依次是连接池名称、"池内可用连接数/当前池大小"、同步获取等待队列长度、异步取等待队列长度。完整信息第一行与简要相同，从第二行起每行一个连接，含连接对象类型、从池中被获取过的次数 `Times`、最后归还/最后获取此连接的线程 ID `ThreadId(R/G)`、最后归还/最后获取此连接的时间 `Time(R/G)`。

**与预热器同用时的顺序约束**：必须在预热逻辑执行**之前**向 Obase 注入连接池配置，否则预热器预热连接池时会因尚无配置而使用默认配置构造连接池。

```csharp
using Microsoft.AspNetCore.Builder;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Obase.Core;
using Obase.Providers.Sql;
using Obase.Providers.Sql.ConnectionPool;

/// <summary>连接池配置：从 ASP.NET 的 IConfiguration 读取</summary>
public class ConnectionPoolConfiguration : IObaseConnectionPoolConfiguration
{
    private readonly IConfiguration _configuration;
    public ConnectionPoolConfiguration(IConfiguration configuration) => _configuration = configuration;

    /// <summary>连接池名称，为空或空字符串则使用默认值 Obase ConnectionPool</summary>
    public string Name => _configuration.GetValue<string>("PoolName");

    /// <summary>连接池最大大小，小于等于 0 则使用默认值 100</summary>
    public int MaximumPoolSize => _configuration.GetValue<int>("PoolSize");
}

public class DataContextConfigProvider : MySqlContextConfigProvider
{
    protected override string ConnectionString => "数据库连接字符串";
    protected override void CreateModel(ModelBuilder modelBuilder) { /* 模型配置代码 */ }
}

public class DataContext : ObjectContext
{
    public DataContext() : base(new DataContextConfigProvider()) { }
}

/// <summary>预热器：必须在注入连接池配置之后执行</summary>
public class ObasePreHeater : SqlContextPreHeater { }

public class Program
{
    public static void Main(string[] args)
    {
        var builder = WebApplication.CreateBuilder(args);
        builder.Services.AddTransient<DataContextConfigProvider>();
        builder.Services.AddTransient<DataContext>();
        builder.Services.AddSingleton<ConnectionPoolConfiguration>();

        var app = builder.Build();

        var poolConfig = app.Services.GetService<ConnectionPoolConfiguration>();

        // 构造 Obase 的依赖注入容器并注入连接池配置
        var obuilder = ObaseDependencyInjection.CreateBuilder<DataContext>();
        obuilder.AddSingleton<IObaseConnectionPoolConfiguration, ConnectionPoolConfiguration>(_ => poolConfig);
        obuilder.Build();

        // 与预热器一同使用时，必须在此之后预热
        var context = app.Services.GetService<DataContext>();
        var result = new ObasePreHeater();
        result.PreHeat(context);

        // 查看连接池信息
        var statistics = ObaseConnectionPool.Current.Statistics;
        var statisticsFully = ObaseConnectionPool.Current.StatisticsFully;
        System.Console.WriteLine(statistics);
        System.Console.WriteLine(statisticsFully);

        app.Run();
    }
}
```

> 原文（ObaseDoc）：Obase进阶使用/Obase如何配置连接池_dotNet.md
> 原文（ObaseDoc）：Obase进阶使用/Obase如何查看连接池信息_dotNet.md

---

## 8. 事务处理

**【上下文/DI 注册期】**

**什么场景该用**：需要控制并发下的最小单元，让一组修改要么全成、要么全不成。文档给出三种模式：

- **自动事务**：Obase 自动附加的事务。每次 `SaveChanges` 会把**此次保存和上次保存之间**所有上下文管理的对象修改操作包含在一个事务块内；首次 `SaveChanges` 则是从构造上下文开始的所有上下文管理对象修改（上下文管理的对象指附加到上下文的新对象和由上下文查询得到的旧对象）。**不需调用任何方法**；连接和事务控制都由 Obase 负责。
- **手动事务**：调用 Obase 的手动事务方法自己控制事务，遵循 ADO.NET 的 try-Begin-Commit-Catch-RollBack-Finally-Release 模式。连接由 Obase 负责，事务控制由调用方负责。
- **已有连接事务**：由调用方提供连接来构造上下文配置提供者并由调用方管理连接事务。**连接和事务控制都由调用方负责。** 用于与旧系统事务对接——原逻辑是"一个事务里先执行 A 语句再执行 B 语句最后一起提交"，新引入的 C 部分交给 Obase 后，改为先执行 A、再执行 Obase 的 C、最后执行 B 再提交；Obase 提供 ADO.NET 层的兼容方案，令其也使用旧系统提供的连接处理事务。

事务方法：`context.BeginTransaction()` 手动开启、`context.Commit()` 提交、`context.RollbackTransaction()` 回滚、`context.Release()` 释放资源。

**嵌套与多数据源限制**：已启用本地事务时**不能再创建另一个存储提供程序实例**，否则抛 `InvalidOperationException("你已启用本地事务，不能再创建另一个存储提供程序实例。如果需要多个存储提供程序实例，可以使用环境事务")`——跨多个存储提供程序要用环境事务，不能靠再开本地事务。

已有连接事务不用额外方法控制事务，仅用 ADO.NET 的事务方法，但需继承 `SqlContextConfigurator` 实现使用已存在连接的上下文配置；构造时传入 `ExistingConnectionSqlExecutor` 接收已有连接，其参数依次为：**数据提供器工厂、数据源连接、数据源类型、数据源连接已开启的事务**（未开启事务时不需要该参数）。若需要特定事务处理逻辑，可自行实现 `ISqlExecutor` 接口后再传入继承 `SqlContextConfigurator` 的提供器构造函数。

```csharp
using System;
using System.Data.Common;
using System.Linq;
using MySql.Data.MySqlClient;
using Obase.Core;
using Obase.Core.Odm.Builder;
using Obase.Providers.Sql;

public class DomainClass
{
    public int Id { get; set; }
    public long LongNumber { get; set; }
}

public class Context : ObjectContext
{
    public Context() : base(new ContextConfigProvider()) { }
}

public class ContextConfigProvider : MySqlContextConfigProvider
{
    protected override string ConnectionString => "数据库连接字符串";
    protected override void CreateModel(ModelBuilder modelBuilder)
    {
        var domain = modelBuilder.Entity<DomainClass>();
        domain.HasKeyAttribute(p => p.Id).HasKeyIsSelfIncreased(true);
        domain.ToTable(nameof(DomainClass));
    }
}

public static class TransactionDemo
{
    // 1) 自动事务：不调用任何事务方法
    public static void Auto(Context context)
    {
        var list = context.CreateSet<DomainClass>().ToList();
        list[0].Id = 11;
        list[1].Id = 12;
        list[2].Id = 13;
        // 保存时若数据源抛异常，这三个对象处于同一事务块内，所以都不会保存
        context.SaveChanges();
    }

    // 2) 手动事务
    public static void Manual(Context context)
    {
        var list = context.CreateSet<DomainClass>().ToList();
        try
        {
            context.BeginTransaction();      // 手动开启事务
            list[0].LongNumber = 14;
            list[1].LongNumber = 15;
            list[2].LongNumber = 16;
            context.SaveChanges();           // 保存之前的修改
            OuterMethod();                   // 抛异常则走回滚，不抛则走提交
            context.Commit();                // 提交修改
        }
        catch (Exception)
        {
            context.RollbackTransaction();   // 发生异常，回滚
        }
        finally
        {
            context.Release();               // 最后释放资源
        }
    }

    private static void OuterMethod() { }
}

/// <summary>已有连接事务：使用已存在连接的上下文配置</summary>
public class MySqlExistingConnectionContextConfigurator : SqlContextConfigurator
{
    public MySqlExistingConnectionContextConfigurator(ISqlExecutor sqlExecutor, bool enableStructMapping = false)
        : base(sqlExecutor, enableStructMapping) { }

    protected override void CreateModel(ModelBuilder modelBuilder)
    {
        var domain = modelBuilder.Entity<DomainClass>();
        domain.HasKeyAttribute(p => p.Id).HasKeyIsSelfIncreased(true);
        domain.ToTable(nameof(DomainClass));
    }
}

public class MySqlExistingConnectionContext : ObjectContext
{
    /// <param name="providerFactory">用于创建数据提供程序类实例的工厂</param>
    /// <param name="connection">连接</param>
    /// <param name="transaction">当前连接中已执行命令的事务，没有开启事务时不需要此参数</param>
    public MySqlExistingConnectionContext(DbProviderFactory providerFactory, DbConnection connection,
        DbTransaction transaction = null)
        : base(new MySqlExistingConnectionContextConfigurator(
            new ExistingConnectionSqlExecutor(providerFactory, connection, EDataSource.MySql, transaction))) { }
}

public static class ExistingConnectionDemo
{
    public static void Run(DbConnection connection)
    {
        try
        {
            var transaction = connection.BeginTransaction();
            // 原有的执行逻辑 A（数据库操作 XXX）

            // 用现有的连接和事务构造上下文
            var exContext = new MySqlExistingConnectionContext(MySqlClientFactory.Instance, connection, transaction);
            exContext.SaveChanges();     // Obase 的保存

            // 原有的执行逻辑 B（数据库操作 XXX）
            transaction.Commit();
        }
        finally
        {
            connection.Close();
            connection.Dispose();
        }
    }
}
```

> 原文（ObaseDoc）：Obase进阶使用/Obase如何进行事务处理_dotNet.md

---

## 9. 预热器

**【上下文/DI 注册期】**

**什么场景该用**：默认配置中模型和连接池都是**懒加载**（首次访问时加载，之后用首次加载创建的对象）。一般网站平时只有零散请求、某些时刻才高并发，懒加载能省资源；但若要在应用启动时就把模型和连接池加载好以保证访问速度，就用预热器——它会尝试访问上下文的模型和对应连接池，提前生成，不再占用首次访问的性能。

**配置方式与收益**：定义一个继承 `SqlContextPreHeater` 的类（不需要额外成员），启动时取出上下文并调用 `PreHeat(context)`。若还需查看连接池或预热器输出，可向 Obase 的依赖注入框架注入日志工厂，此时日志中会出现类似 `XXX Has Initialized` 的输出。

> 源码要点（`Obase.Providers.Sql/SqlContextPreHeater.cs`）：`SqlContextPreHeater` 是 **`Obase.Providers.Sql`** 里的抽象类，**不在 `Obase.Core`**，所以使用前必须引用 `Obase.Providers.Sql`（或具体数据库包，它们会传递引用它）。
> `PreHeat(ObjectContext)` 是 `void`，内部顺序是：先 `context.Model` 触发建模，比对全局模型缓存不一致时抛 `ArgumentException("预热失败,模型未创建.")`；再对 `SqlContextConfigProvider` 取连接池，取不到抛 `ArgumentException("预热失败,连接池未创建.")`；最后若注入了 `ILoggerFactory` 才输出 `<连接池策略名> Has Initialized`。
> **预热不会替你做模型配置**，它只是"提前触发一次懒加载"；连接池相关配置也必须在 `PreHeat` 之前完成注册。

```csharp
using Microsoft.AspNetCore.Builder;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Logging;
using Obase.Core;
using Obase.Providers.Sql;

/// <summary>Obase 预热器：继承预热器抽象类即可</summary>
public class ObasePreHeater : SqlContextPreHeater { }

public class DataContextConfigProvider : MySqlContextConfigProvider
{
    protected override string ConnectionString => "数据库连接字符串";
    protected override void CreateModel(ModelBuilder modelBuilder) { /* 模型配置代码 */ }
}

public class DataContext : ObjectContext
{
    public DataContext() : base(new DataContextConfigProvider()) { }
}

public class Program
{
    public static void Main(string[] args)
    {
        var builder = WebApplication.CreateBuilder(args);
        builder.Services.AddTransient<DataContextConfigProvider>();
        builder.Services.AddTransient<DataContext>();   // 上下文以多例模式注入

        var app = builder.Build();

        // 需要输出预热日志时才注入日志工厂；同时提醒：连接池配置必须在预热之前注入
        var obuilder = ObaseDependencyInjection.CreateBuilder<DataContext>();
        obuilder.AddSingleton<ILoggerFactory, LoggerFactory>(_ => LoggerFactory.Create(p => p.AddConsole()));
        obuilder.Build();

        var context = app.Services.GetService<DataContext>();   // 获取 ASP.NET 容器管理的上下文
        var result = new ObasePreHeater();
        result.PreHeat(context);                                // 执行预热逻辑

        app.Run();
    }
}
```

> 原文（ObaseDoc）：Obase进阶使用/Obase如何配置预热器_dotNet.md

---

## 10. 映射模块

**【扩展实现期】**

**什么场景该用**：需要在保存、删除、查询、就地修改的特定时机查看或修改 Obase 内部对象。Obase 有四条映射管道，各自触发事件并抛出事件数据：

- **"保存"管道**：开始保存 `BeginSaving`、开始保存映射单元 `BeginSavingUnit`、执行 Sql 语句前 `PreExecuteCommand`、执行 Sql 语句后 `PostExecuteCommand` 等。
- **"删除"管道**：开始删除 `BeginDeleting`、开始一组删除 `BeginDeletingGroup`、`PreExecuteCommand`、`PostExecuteCommand` 等。
- **"查询"管道**：开始查询 `BeginQuery`、结束查询 `EndQuery`、`PreExecuteCommand`、`PostExecuteCommand` 等。
- **"就地修改"管道**：开始就地修改 `BeginDirectlyChanging`、结束就地修改 `EndDirectlyChanging`、`PreExecuteCommand`、`PostExecuteCommand` 等。

实现 `IMappingModule` 的 `Init` 方法即可为传入的四条管道注册事件处理器，再用上下文上的 `RegisterModule` 注册模块实例。模块**仅对当前上下文有效**，要全局生效就把注册代码放进上下文构造函数。

### 示例一：查看执行的 Sql 语句

```csharp
using System;
using Obase.Core;
using Obase.Core.MappingPipeline;
using Obase.Providers.Sql;
using Obase.Providers.Sql.SqlObject;

/// <summary>用于显示 Sql 语句的模块</summary>
public class QueryTestModule : IMappingModule
{
    private readonly EDataSource _dataSource;

    public QueryTestModule(EDataSource dataSource) => _dataSource = dataSource;

    /// <summary>初始化映射模块</summary>
    public void Init(ISavingPipeline savingPipeline, IDeletingPipeline deletingPipeline,
        IQueryPipeline queryPipeline,
        IDirectlyChangingPipeline directlyChangingPipeline, ObjectContext objectContext)
    {
        queryPipeline.PreExecuteCommand += (sender, args) =>
        {
            // 用 SqlParameterizedView 进行处理
            var view = SqlParameterizedView.GetSqlParameterizedView((QuerySql)args.Context.Command, _dataSource);
            // SimpleViewString 已按数据源格式化为可直接执行的 SQL 字面量（SQL Server 字符串带 N 前缀、MySQL 额外转义反斜杠与控制字符等）
            Console.WriteLine(view.SimpleViewString);
            // 另可用 SqlString 取得带参数的 Sql 语句、Parameters 取得参数字典
        };
    }
}

public static class QueryTestModuleUsage
{
    public static void Run(ObjectContext context, EDataSource dataSource)
    {
        // 模块仅对当前上下文有效；如果需要都生效，把注册代码放置于构造函数中
        context.RegisterModule(new QueryTestModule(dataSource));
    }
}
```

### 示例二：禁止执行删除语句

`PreExecuteCommand` 的事件参数是 `PreExecuteCommandEventArgs`，其 `Command` 属性是 `object`，需按管道强转成对应的 Sql 对象：查询管道里是 `QuerySql`，保存/删除/就地修改管道里是 `ChangeSql`（`Obase.Providers.Sql.SqlObject`），`ChangeSql.ChangeType` 取值 `Insert` / `Update` / `Delete`。

> 源码已核对：`PreExecuteCommandEventArgs` 只有 `Expression`（`System.Linq.Expressions.Expression`）与 `Command`（`object`）两个属性；`IMappingModule.Init` 的五个参数顺序为 `ISavingPipeline, IDeletingPipeline, IQueryPipeline, IDirectlyChangingPipeline, ObjectContext`；`ObjectContext.RegisterModule(IMappingModule)` 返回 `void`，另有 `PostRegisterModule` 事件。

```csharp
using System;
using Obase.Core;
using Obase.Core.MappingPipeline;
using Obase.Providers.Sql.SqlObject;

/// <summary>禁用删除模块</summary>
public class DisableDeleteModule : IMappingModule
{
    /// <summary>初始化映射模块</summary>
    public void Init(ISavingPipeline savingPipeline, IDeletingPipeline deletingPipeline, IQueryPipeline queryPipeline,
        IDirectlyChangingPipeline directlyChangingPipeline, ObjectContext objectContext)
    {
        savingPipeline.PreExecuteCommand += (sender, args) =>
        {
            // args.Command 是 object，按管道类型强转；保存管道里是 ChangeSql
            if (args.Command is ChangeSql changeSql && changeSql.ChangeType == EChangeType.Delete)
                throw new InvalidOperationException("删除操作已被禁用");
        };
    }
}

public static class DisableDeleteModuleUsage
{
    public static void Run(ObjectContext context)
    {
        // 模块仅对当前上下文有效；如果需要都生效，把注册代码放置于构造函数中
        context.RegisterModule(new DisableDeleteModule());
    }
}
```

> 原文（ObaseDoc）：Obase进阶使用/Obase如何使用映射模块_dotNet.md

---

## 11. 建模管道扩展

**【建模期】**

**什么场景该用**：需要批量修改建模过程本身——给所有映射表加统一前缀、统一改属性配置、决定是否创建某类代理、在所有模型配置完成后做补充处理。建模过程使用管道模式，每条管道由若干解析器负责具体逻辑。四条管道与各自扩展接口：

| 管道 | 扩展接口 | 职责 | 在建模的哪个阶段被调用 |
|---|---|---|---|
| 类型解析管道 | `ITypeAnalyzer` | 处理类型的配置逻辑，可修改所有结构化配置 | 反射建模的**最开始**（建模流程第 7 步"创建结构化类型配置"用此管道） |
| 类型元素解析管道 | `ITypeMemberAnalyzer` | 处理类型上的属性配置逻辑 | 反射建模**创建结构化配置之后**（第 8 步"创建类型元素配置"） |
| 代理解析管道 | `IProxyTypeGenerator` | 决定是否创建某个结构化类型的代理类型、如何定义代理类型 | 反射建模**配置结束后**（第 10 步"处理代理类型"） |
| 补充配置管道 | `IComplementConfigurator` | 在所有模型都配置后处理补充逻辑，可修改已配置的结构化类型及其配置 | 反射建模**最后**（第 12 步"处理补充配置"） |

补充配置管道有一处关键限制：此时**结构化类已经根据配置生成了，修改方法参数中的配置参数不会直接影响结构化类**。

**`Use(...)` 的四种委托重载**：

```csharp
public TypeAnalyticPipelineBuilder Use(Func<ITypeAnalyzer, ITypeAnalyzer> middlewareDelegate);
public TypeMemberAnalyticPipelineBuilder Use(Func<ITypeMemberAnalyzer, ITypeMemberAnalyzer> middlewareDelegate);
public ProxyTypeGenerationPipelineBuilder Use(Func<IProxyTypeGenerator, IProxyTypeGenerator> middlewareDelegate);
public ComplementConfigurationPipelineBuilder Use(Func<IComplementConfigurator, IComplementConfigurator> middlewareDelegate);
```

每个方法接受一个用于创建解析器的委托。**每次调用都会在管道中新增一个子步骤，管道结构为：默认解析器 → 第一次调用加入的解析器 → 第二个 → … → 最后加入的。** 因此自定义节点必须**接受下一个节点（`next`）并保存在 `Next` 属性上**，才能保证调用链继续往下走。

```csharp
using Obase.Core.Odm;
using Obase.Core.Odm.Builder;
using Obase.Providers.MySql;

/// <summary>映射表前缀补充配置器</summary>
public class PrefixComplementConfigurator : IComplementConfigurator
{
    /// <param name="next">下一个补充配置器</param>
    public PrefixComplementConfigurator(IComplementConfigurator next) => Next = next;

    /// <summary>根据类型配置项中的元数据配置指定的类型</summary>
    /// <param name="targetType">要配置的类型</param>
    /// <param name="configuration">包含配置元数据的类型配置项</param>
    public void Configurate(StructuralType targetType, StructuralTypeConfiguration configuration)
    {
        // TargetTable 定义于 ObjectType 上，此处处理 ObjectType
        if (targetType is ObjectType objectType)
        {
            objectType.TargetTable = $"Enc_{objectType.TargetTable}";
        }
    }

    /// <summary>补充配置管道中的下一个配置器</summary>
    public IComplementConfigurator Next { get; }
}

public class DataContextConfigProvider : MySqlContextConfigProvider
{
    protected override string ConnectionString => "数据库连接字符串";

    protected override void CreateModel(ModelBuilder modelBuilder)
    {
        // 向管道中注册新的节点，需在模型配置代码之前进行
        modelBuilder.Use(p => new PrefixComplementConfigurator(p));

        // 以下为模型配置代码
        var goods = modelBuilder.Entity<Goods>();
        goods.HasKeyAttribute(p => p.GoodsId).HasKeyIsSelfIncreased(true);
        goods.ToTable(nameof(Goods));   // 结果：映射表变为 Enc_Goods
    }
}

public class Goods
{
    public int GoodsId { get; set; }
}
```

> 原文（ObaseDoc）：Obase进阶使用/Obase如何扩展建模管道_dotNet.md

---

## 12. 连接兼容的 Sql 数据源

**【上下文/DI 注册期】**

**什么场景该用**：需要使用非官方驱动连接数据源，或所连数据源兼容某数据库语法但要使用自己的连接提供程序。通常做法是引用 `Obase.Providers.MySql` / `Oracle` / `SqlServer` / `Sqlite` / `PostgreSql` 并继承其中的上下文配置抽象类，但这些提供器都引用了相应官方驱动包。Obase 没有在对应数据库的提供器里做 Sql 语句处理，而是有一个单独的抽象层 `Obase.Providers.Sql`——各特定数据源提供器其实派生自 `SqlContextConfigProvider`，所以可以直接引用 `Obase.Providers.Sql` 并自行派生。

**需要重写什么**：除普通的 `CreateModel` 与连接字符串之外，还要重写两个属性——**数据提供程序工厂**（提供 ADO.NET 的 `DbProviderFactory` 实现类，用于创建连接）与**数据源类型**（提供 `EDataSource` 枚举，用于指定 Sql 语句的具体语法类型）。这两个属性就是扩展点；之后正常配置对象数据模型即可，与一般用法相同。

```csharp
using System.Data.Common;
using Obase.Core;
using Obase.Core.Odm.Builder;
using Obase.Providers.Sql;

/// <summary>达梦数据库配置（兼容 MySql 语法，使用达梦自己的驱动）</summary>
public class DmConfiguration : SqlContextConfigProvider
{
    /// <summary>获取特定于数据库服务器（SQL Server、Oracle 等）的数据提供程序工厂</summary>
    protected override DbProviderFactory DbProviderFactory => DmClientFactory.Instance;

    /// <summary>获取数据库连接字符串</summary>
    protected override string ConnectionString => "数据库连接字符串";

    /// <summary>获取数据源类型：指定 Sql 语句的具体语法类型</summary>
    protected override EDataSource SourceType => EDataSource.MySql;

    protected override void CreateModel(ModelBuilder modelBuilder)
    {
        // 此处添加配置，与一般情况下的 Obase 用法相同
        var goods = modelBuilder.Entity<Goods>();
        goods.HasKeyAttribute(p => p.GoodsId).HasKeyIsSelfIncreased(true);
        goods.ToTable(nameof(Goods));
    }
}

public class Goods
{
    public int GoodsId { get; set; }
}

public class DmContext : ObjectContext
{
    public DmContext() : base(new DmConfiguration()) { }
}
```

> 原文（ObaseDoc）：Obase进阶使用/Obase如何连接兼容的Sql数据源_dotNet.md

---

## 13. 查看对象数据模型的映射关系

**【上下文/DI 注册期】**

**什么场景该用**：配置好的对象数据模型很难从配置代码直观看出具体内容（结构化数据可从上下文的 `Model` 访问器获取，但其中的信息需要提取后才能阅读）。内置工具类 `ObjectDataModelViewer` 提供两个方法查看映射关系，用于人工核对配置是否如预期：

- `GetSimpleObjectDataModelMappingView`：仅返回实体型本身和实体型上关联引用的映射关系。
- `GetFullObjectDataModelMappingView`：在简单信息基础上额外包含属性的映射关系。

两者都返回 `StringBuilder`，可自行处理（打印、写文件）。完整信息包含：每个实体型的映射信息（继承关系、主键的映射字段、实体的映射表）、实体关联引用的映射信息（关联引用的关联型、关联型的映射表、关联型各个关联端的主键映射字段）、实体属性的映射信息（属性的映射类型、属性的映射字段）；简单信息只含前两类。

```csharp
using System;
using Obase.Core;
using Obase.Core.Odm;

public class DataContext : ObjectContext
{
    public DataContext() : base(new DataContextConfigProvider()) { }
}

public static class ModelViewDemo
{
    public static void Run(DataContext context)
    {
        // 获取完整的信息
        var full = ObjectDataModelViewer.GetFullObjectDataModelMappingView(context);
        // 获取简单的信息
        var simple = ObjectDataModelViewer.GetSimpleObjectDataModelMappingView(context);

        Console.WriteLine(simple.ToString());
        Console.WriteLine(full.ToString());
    }
}
```

> 原文（ObaseDoc）：Obase进阶使用/Obase如何查看对象数据模型的映射关系_dotNet.md

---

## 14. 本节易错清单

1. 逻辑删除/多租户是独立包，不引用 `Obase.LogicDeletion` / `Obase.MultiTenant` 就没有对应的 `HasExtension<...ExtensionConfiguration<T>>`。
2. `HasDeletionMark` 只配类内属性、`HasDeletionField` 只配数据源字段名，二者不能同时为空，否则建模抛异常。
3. `LogicDeletionMarkAttribute` 标注的属性**必须是 `bool`**，否则抛 `ArgumentException("逻辑删除属性必须为bool类型")`。
4. 逻辑删除字段与租户字段**在 Sql 数据源下映射表里必须真实存在**，否则查询/保存立即报错。
5. `EnableLogicDeletion()` / `EnableMultiTenant()` / `EnableChangeNotice()` 都**按上下文生效**，不调用就不生效；要全局生效得写进上下文构造函数。
6. 逻辑删除**只对查询基点生效**，`Include` 带出的引用对象不会被过滤。
7. 多租户必须注入**接口类型** `ITenantIdReader`，只注入实现类类型无效；`IChangeNoticeSender`、`IObaseConnectionPoolConfiguration` 同理。
8. Obase DI 的注册代码与 `Build()` **全应用域只能执行一次**，重复 `Build()` 抛异常。
9. 租户 ID 类型只能是 `string`/`int`/`long`/**`Guid`**；`HasGlobalTenantId` 的取值类型必须与 `HasTenantIdMark`/`HasTenantIdField` 配的租户 ID 类型一致，不一致**在调用该方法时就抛**异常（不是建模时）。`GetTenantId()` 的返回值不参与该校验。
10. `HasGlobalTenantId(...)` 会**顺带把"包含全局租户查询"置为 true**；不想要该副作用就别调它。
11. 并发策略默认是 `ThrowException`，"什么都不配"等于"冲突就抛异常"；`Overwrite` 处理不了更新幻影，更新幻影要靠重建对象策略。
12. 不配版本键就**无法检测版本冲突**（版本冲突不会由数据源返回信息暴露），此时 `Combine` 也合并不了。
13. `EAttributeCombinationHandlingStrategy.Accumulate` **只支持数值型属性**，配在字符串等类型上是错的。
14. `HasCombinationHandler` 只在并发策略为 `Combine` 时有意义；`Overwrite` 是该策略的默认值，不必显式写。
15. `HasNoticeAttributes()` 无参版本会**覆盖**有参版本配置的属性集合，调用顺序决定最终结果。
16. `HasNotifyUpdate` / `HasNotifyDeletion` 的通知时机包含**就地修改/就地删除方法**，不只是 `SaveChanges`。
17. 结构映射**不要在生产环境使用**：需多次探测表结构、性能开销很大，且需要数据源管理权限，无权限会抛异常。
18. 结构映射只在模型首次构建时执行一次；`HasMaxcharNumber` 超过 255（SqlServer 500）会升级为 Text 字段，默认字符串长度是 40。
19. 与预热器同用时，连接池配置**必须在 `PreHeat` 之前注入**，否则预热出来的是用默认配置构造的连接池。
20. 已启用本地事务时**不能再创建另一个存储提供程序实例**（抛 `InvalidOperationException`），跨提供程序要用环境事务。
21. 手动事务要按 try-Begin-Commit-Catch-RollBack-Finally-Release 写全，`Release()` 别漏，否则连接不归还。
22. 映射模块 `RegisterModule` 只对**当前上下文实例**生效，全局生效必须写进上下文构造函数；`Init` 中未订阅的管道不会有任何行为。
23. 建模管道自定义节点必须接收并保存 `next`（`Next` 属性），否则调用链断掉；每次 `Use(...)` 都追加在默认解析器**之后**，顺序是"默认 → 先加入 → 后加入"。
24. 补充配置管道执行时结构化类**已经生成**，改 `configuration` 参数不影响已建好的结构化类，要改就改 `targetType`（如 `ObjectType.TargetTable`）。
25. 用 `Obase.Providers.Sql` 自建兼容数据源时 `SourceType` 必须显式重写；不重写会按 `DbProviderFactory` 类名猜，猜不中直接抛异常。
26. `ObjectDataModelViewer` 返回 `StringBuilder`，不会自动输出，要自己 `ToString()` 后打印或落盘。
27. **预热器 `SqlContextPreHeater` 在 `Obase.Providers.Sql` 里，不在 `Obase.Core`**；`PreHeat(ObjectContext)` 返回 `void`。它只是提前触发一次模型/连接池的懒加载，模型没配好照样会抛 `ArgumentException("预热失败,模型未创建.")`。
28. `PreExecuteCommandEventArgs.Command` 是 **`object`**，不加强转/模式匹配就用不了它的属性；查询管道里是 `QuerySql`，其余三条管道里是 `ChangeSql`（`EChangeType` 只有 `Insert`/`Update`/`Delete` 三个取值）。
29. 映射模块注册用 **`context.RegisterModule(module)`**（返回 `void`）；它没有返回值可接，也不是"建造器"风格的链式 API。

<details>
<summary>本文件全部原文出处（14 个章节，点开）</summary>

- `Obase进阶使用/Obase如何配置逻辑删除_dotNet.md`
- `Obase进阶使用/Obase如何配置多租户_dotNet.md`
- `Obase进阶使用/Obase如何配置并发处理策略_dotNet.md`
- `Obase进阶使用/Obase如何配置对象更改通知_dotNet.md`
- `Obase进阶使用/Obase如何配置依赖注入_dotNet.md`
- `Obase基础知识/Obase的依赖注入建造器Api_dotNet.md`
- `Obase进阶使用/Obase如何配置结构映射_dotNet.md`
- `Obase进阶使用/Obase如何配置连接池_dotNet.md`
- `Obase进阶使用/Obase如何查看连接池信息_dotNet.md`
- `Obase进阶使用/Obase如何进行事务处理_dotNet.md`
- `Obase进阶使用/Obase如何配置预热器_dotNet.md`
- `Obase进阶使用/Obase如何使用映射模块_dotNet.md`
- `Obase进阶使用/Obase如何扩展建模管道_dotNet.md`
- `Obase进阶使用/Obase如何连接兼容的Sql数据源_dotNet.md`
- `Obase进阶使用/Obase如何查看对象数据模型的映射关系_dotNet.md`

路径相对 [ObaseDoc](https://github.com/lechengruangong/ObaseDoc) 仓库根；在线打开见本文件开头的溯源说明。
</details>
