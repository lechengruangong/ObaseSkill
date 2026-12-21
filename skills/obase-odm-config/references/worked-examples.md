# 完整推演范例

**适用版本：Obase 6.5+**。

本文件展示**从领域类到配置代码的推导过程**（13 个范例），而不只是最终代码。重点是学会推：怎么判定类型归属、怎么推映射表、怎么推关联端映射字段。

先给两条可机械执行的推导规则，后面所有例子都靠它们。两条规则都直接对照源码 `Odm/Builder/DefaultTypeAnalyzer.cs` 与 `DefaultTypeMemberAnalyzer.cs` 写成，**本文件里每个范例的"成品配置"都已在 Obase 6.5+ 上实测通过 `OdmValidator`**。

## 规则一：隐式关联的映射表落在哪

设 A、B 两个实体型之间存在隐式关联，看 A 上"对 B 的引用"与 B 上"对 A 的引用"各自的多重性（一对一 / 一对多 / 没有）。下表是**源码 `DefaultTypeAnalyzer.GetTargetTable` 的完整判定**，九种组合一种不漏：

| A→B 的引用 | B→A 的引用 | 关联表落点 |
|---|---|---|
| 一对一 | 一对一 | **推断不出来**（返回 null），必须显式 `ToTable` |
| 一对一 | 一对多 | A 的表 |
| 一对一 | 没有 | A 的表 |
| 一对多 | 一对一 | B 的表 |
| 一对多 | 一对多 | 名为 `<A>Ass<B>` 的独立关联表 |
| 一对多 | 没有 | B 的表 |
| 没有 | 一对一 | B 的表 |
| 没有 | 一对多 | A 的表 |
| 没有 | 没有 | **推断不出来**（返回 null），必须显式 `ToTable` |

直觉：**关联表 = 持有对方外键的那一方所在的表**。双方都持有（一对一/一对一）、或双方都不持有（没有/没有，通常是被 Ignore、继承或私有成员导致）时推不出来，必须手写。命名里的 `A` / `B` 对应端的**添加顺序**（`AssociationEnd` 的调用顺序），所以 `<A>Ass<B>` 的顺序与端顺序绑定。

> 端数不等于 2 时（例如 3 个端的多方关联）不走上表，直接推断为 `MultiAss<各端类型名串联>`。
> 若设置了伴随端（`AsCompanion`），伴随端推断出的表名**优先于**上表的推断结果。

## 规则二：关联端映射的字段名

对关联的每个端 E（E 有主键 `K`），比较 **E 自己的映射表** 与 **关联的映射表**：

- **同一张表** → 映射为 `HasMapping("K", "K")`（列名就是主键名）
- **不同表** → 列名规则**分两种情况**（源码 `DefaultTypeMemberAnalyzer.Configurate`）：
  - 主键名（忽略大小写）是 `id` 或 `code` → 列名为 `<E的类名><K>`，例如 `CategoryId`
  - 其他主键名 → 列名就是**主键名本身**，**不加类名前缀**，例如主键 `RoomCode` 仍映射为 `RoomCode`

多主键时对每个主键各推一次。

> 这一条最容易记错：**加类名前缀只发生在主键叫 `Id`/`Code` 的时候**。主键叫 `EmployeeCode` 时，
> 不同表之间的映射字段仍是 `EmployeeCode`，不会变成 `EmployeeEmployeeCode`。
> 也别把"列名"当成"类上的属性名"——它是数据库侧的名字，领域类里没有对应属性也很正常。

推断只是**兜底**：`HasMapping` 一写就以你写的为准，所以有明显业务含义的列名（如 `WorkRoomCode`）应当显式配。

---

## 范例一：班级 / 学生 / 教师（含显式关联与复杂类型）

对应官方文档《Obase如何配置对象数据模型》的示例，此处补上**推导过程**。

### 领域类

```csharp
public class Class
{
    public int Id { get; protected internal set; }
    public string Name { get; set; }
    public List<Student> Students { get; protected internal set; } = [];
    public List<Teaching> Teachings { get; protected internal set; } = [];
}

public class Student
{
    public int Id { get; protected internal set; }
    public string Name { get; set; }
    public int Age { get; set; }
    public Address Address { get; set; }
}

public class Teacher
{
    public int Id { get; protected internal set; }
    public string Name { get; set; }
    public int Age { get; set; }
}

public class Teaching
{
    public string Course { get; set; }
    public int ClassId { get; protected internal set; }
    public int TeacherId { get; protected internal set; }
    public Class Class { get; protected internal set; }
    public Teacher Teacher { get; protected internal set; }
}

public struct Address
{
    public string Province { get; set; }
    public string City { get; set; }
    public string District { get; set; }
    public string Detail { get; set; }
}
```

### 第 1 步：判定归属

| 类型 | 判据 | 结论 |
|---|---|---|
| `Class` | 有 `Id`（`int`） | 实体型 |
| `Student` | 有 `Id`（`int`） | 实体型 |
| `Teacher` | 有 `Id`（`int`） | 实体型 |
| `Address` | 是 `struct`，且 `Student` 有属性 `public Address Address`——**属性类型正是它** | 复杂类型 |
| `Teaching` | 无 `Id`/`Code`，且引用了 `Class`、`Teacher`；自身有独有属性 `Course` | 显式关联型 |
| `Class` ↔ `Student` | `Class` 持有 `List<Student>`，`Student` 不反向引用 | 隐式关联（一对多，无对端） |
| `Class` ↔ `Teacher` | 两者都通过 `Teaching` 相连，关系上有独有属性 `Course` | 由 `Teaching` 这个显式关联型承载，**不另建隐式关联** |

> 关键点：`Class.Teachings` 的类型是显式关联型 `Teaching`，所以 `Class` 与 `Teacher` 之间**不需要**再配一条隐式关联——关系已经由 `Teaching` 显式表达了。

### 第 2 步：推每个实体型的主键、自增、表

| 实体型 | 主键 | 自增 | 表名 |
|---|---|---|---|
| `Class` | `Id`（`int`，单一） | `true` | `Class` |
| `Student` | `Id`（`int`，单一） | `true` | `Student` |
| `Teacher` | `Id`（`int`，单一） | `true` | `Teacher` |

三者都符合推断（类名即表名、单一 `int` 主键即自增），但示例中仍显式写出，属于"可写可不写"的显式化。**注意 `Class` 是 C# 关键字，但在 C# 中作为类型名是允许的；配置里用 `modelBuilder.Entity<Class>()` 没有问题。**

### 第 3 步：推隐式关联

`Class`（一对多对 `Student`）与 `Student`（对 `Class` 无引用）：

- 用规则一：A=`Class` 一对多、B=`Student` 无引用 → 关联表落在 **B 的表** = `Student`。
- 用规则二：
  - `Class` 端：`Class` 的表 = `Class`，关联表 = `Student`，**不同表** → `HasMapping("Id", "ClassId")`
  - `Student` 端：`Student` 的表 = `Student`，关联表 = `Student`，**同表** → `HasMapping("Id", "Id")`

产物与领域类中真实存在的 `Student` 上并无 `ClassId` 属性这一点**不冲突**——`HasMapping` 的第二参数是**数据库列名**，不是类属性名。此处示例采用业界惯例的 `ClassId` 列名；若数据库列名另有约定，以约定为准。

### 第 4 步：推显式关联 `Teaching`

- 关联端一：`Teaching.Class`，主键 `Id`。`Class` 的表 = `Class`，关联表 = `Teaching`，不同表 → `HasMapping("Id", "ClassId")`
- 关联端二：`Teaching.Teacher`，主键 `Id`。`Teacher` 的表 = `Teacher`，关联表 = `Teaching`，不同表 → `HasMapping("Id", "TeacherId")`
- 映射表：显式关联型默认推断为类名 → `Teaching`

### 第 5 步：成品配置

配置写在一个静态类的静态方法里（**不是**写进 `CreateModel`），这样校验器和上下文配置类能共用同一份代码。调用方没有上下文配置类时，新建项目 `<领域项目名>.Infrastructure`（领域项目叫 `MyDomain` 就是 `MyDomain.Infrastructure`），让它引用 `Obase.Core` 与领域类项目——**Obase 包引用哪个版本见 `output-conventions.md` 的「引用哪个 Obase 版本」（项目已有引用就沿用，否则取官方 NuGet 的最新正式版）**；**这个新项目里只放配置静态类与校验工程，上下文配置类由调用方自己建立**。

```csharp
namespace ObaseSkill.Sample.Infrastructure
{
    /// <summary>
    ///     班级/学生/教师模型的对象数据模型配置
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

            //配置学生
            var studentEntityConfiguration = modelBuilder.Entity<Student>();
            studentEntityConfiguration.HasKeyAttribute(p => p.Id).HasKeyIsSelfIncreased(true);
            studentEntityConfiguration.ToTable(nameof(Student));

            //配置教师
            var teacherEntityConfiguration = modelBuilder.Entity<Teacher>();
            teacherEntityConfiguration.HasKeyAttribute(p => p.Id).HasKeyIsSelfIncreased(true);
            teacherEntityConfiguration.ToTable(nameof(Teacher));

            //配置家庭住址复杂类型
            modelBuilder.Complex<Address>();

            //配置班级和学生的关系
            var classStudentConfiguration = modelBuilder.Association();
            classStudentConfiguration.AssociationEnd<Class>().HasMapping("Id", "ClassId");
            classStudentConfiguration.AssociationEnd<Student>().HasMapping("Id", "Id");
            classStudentConfiguration.ToTable(nameof(Student));

            //配置任课关系
            var teachingConfiguration = modelBuilder.Association<Teaching>();
            teachingConfiguration.AssociationEnd(p => p.Class).HasMapping("Id", "ClassId");
            teachingConfiguration.AssociationEnd(p => p.Teacher).HasMapping("Id", "TeacherId");
            teachingConfiguration.ToTable(nameof(Teaching));
        }
    }
}
```

上下文配置类不在本次产出范围内（由调用方自己建立），接法是只留一行调用：

```csharp
protected override void CreateModel(ModelBuilder modelBuilder)
{
    OdmConfiguration.Configure(modelBuilder);
}
```

校验器同样只调这一个方法，不重抄配置：

```csharp
public sealed class SampleOdmValidator : OdmValidator
{
    protected override void CreateModel(ModelBuilder modelBuilder)
    {
        OdmConfiguration.Configure(modelBuilder);
    }
}
```

`Address` 作为 `Student` 的复杂属性，`modelBuilder.Complex<Address>()` 之后无需再配——结构体在实体型上的属性会被推断为复杂属性。若 `Address` 的属性列名需要加前缀，用属性上的 `HasMappingConnectionChar(char)`。

---

## 范例二：文章 / 分类（双向引用，验证规则一）

对应官方文档《最佳实践》。这个例子专门用来验证"关联表落在持有外键的一方"。

### 领域类

```csharp
public class Article
{
    public string Code { get; set; }
    public string Title { get; set; }
    public int CategoryId { get; set; }
    public Category Category { get; set; }
}

public class Category
{
    public int Id { get; set; }
    public string Name { get; set; }
    public List<Article> Articles { get; set; }
}
```

### 推导

- 归属：`Article` 有 `Code`（`string`）→ 实体型；`Category` 有 `Id`（`int`）→ 实体型。
- 主键与自增：`Article` 主键 `Code` 是 `string` → **不自增**，`HasKeyIsSelfIncreased(false)`；`Category` 主键 `Id` 是单一 `int` → 自增 `true`。
- 隐式关联：`Article` 对 `Category` 是**一对一**（单个引用），`Category` 对 `Article` 是**一对多**（集合）→ 用规则一第二行：**关联表落在 `Article` 的表**。
- 关联端映射（用规则二）：
  - `Article` 端：`Article` 表 = `Article`，关联表 = `Article`，**同表** → `HasMapping("Code", "Code")`
  - `Category` 端：`Category` 表 = `Category`，关联表 = `Article`，**不同表** → `HasMapping("Id", "CategoryId")`

`CategoryId` 恰好是 `Article` 上真实存在的属性名——这是常见情形，但**不是** `HasMapping` 的要求。要求只是"列名非空"。

### 成品配置

```csharp
/// <summary>使用指定的建模器创建对象数据模型。</summary>
/// <param name="modelBuilder">对象数据模型建造器</param>
protected override void CreateModel(ModelBuilder modelBuilder)
{
    //配置文章
    var articleEntityConfiguration = modelBuilder.Entity<Article>();
    articleEntityConfiguration.HasKeyAttribute(p => p.Code).HasKeyIsSelfIncreased(false);
    articleEntityConfiguration.ToTable(nameof(Article));

    //配置文章分类
    var categoryEntityConfiguration = modelBuilder.Entity<Category>();
    categoryEntityConfiguration.HasKeyAttribute(p => p.Id).HasKeyIsSelfIncreased(true);
    categoryEntityConfiguration.ToTable(nameof(Category));

    //配置文章和分类的关系
    var articleCategoryConfiguration = modelBuilder.Association();
    articleCategoryConfiguration.AssociationEnd<Article>().HasMapping("Code", "Code");
    articleCategoryConfiguration.AssociationEnd<Category>().HasMapping("Id", "CategoryId");
    articleCategoryConfiguration.ToTable(nameof(Article));
}
```

---

## 范例三：联合主键 + 自关联（多重难点叠加）

### 领域类

```csharp
public class Region
{
    public string Country { get; set; }   //主键1
    public string Code { get; set; }      //主键2
    public string Name { get; set; }
    public string ParentCountry { get; set; }
    public string ParentCode { get; set; }
    public Region Parent { get; set; }
    public List<Region> Children { get; set; }
}
```

### 推导

- 归属：有 `Code`（`string`）→ 实体型。
- 主键：**联合主键** `Country` + `Code`。→ 必须两次 `HasKeyAttribute`，且**不能自增**。
- 自关联：`Region` 引用自身。`Region` 对 `Parent` 是**一对一**，对 `Children` 是**一对多**。
  - 这里两方是同一个实体型，规则一无法直接套用。由领域类给出的 `ParentCountry` / `ParentCode` 可知**父键存在自身表里**，因此关联表 = `Region` 自己的表，两端都在同表内。
- 关联端映射：只有一个端类型 `Region`，它在关系中扮演两个角色，都用同一个映射表 `Region`，因此两端都是**同表**映射：
  - 子端（自己的主键）：`HasMapping("Country", "Country")`、`HasMapping("Code", "Code")`
  - 父端（父的主键）：`HasMapping("Country", "ParentCountry")`、`HasMapping("Code", "ParentCode")`
- **消歧**：两个端的类型都是 `Region`，光调两次 `AssociationEnd<Region>()` 无法区分父子。
  必须给每个端调用 `AssociationReference(表达式)`，各自绑到 `Parent` / `Children` 上
  （官方《Obase如何配置一个类和自己的关联》示例即如此处理）。

### 成品配置

```csharp
//配置区域
var regionEntityConfiguration = modelBuilder.Entity<Region>();
regionEntityConfiguration.HasKeyAttribute(p => p.Country);
regionEntityConfiguration.HasKeyAttribute(p => p.Code);
//联合主键不能自增
regionEntityConfiguration.HasKeyIsSelfIncreased(false);
regionEntityConfiguration.ToTable(nameof(Region));

//配置区域的自关联（父子关系）
var regionRegionConfiguration = modelBuilder.Association();

//第一个端：指向父区域
var parentEndConfiguration = regionRegionConfiguration.AssociationEnd<Region>();
parentEndConfiguration.HasMapping("Country", "Country");
parentEndConfiguration.HasMapping("Code", "Code");
//用关联引用消歧：此端对应 Parent 属性
parentEndConfiguration.AssociationReference(p => p.Parent);

//第二个端：指向子区域
var childrenEndConfiguration = regionRegionConfiguration.AssociationEnd<Region>();
childrenEndConfiguration.HasMapping("Country", "ParentCountry");
childrenEndConfiguration.HasMapping("Code", "ParentCode");
//用关联引用消歧：此端对应 Children 属性
childrenEndConfiguration.AssociationReference(p => p.Children);

regionRegionConfiguration.ToTable(nameof(Region));
```

> 两端都用 `AssociationEnd<Region>()` 时，**端的具体配置顺序决定了哪个端对应哪个引用**；而且**两个端都要写 `AssociationReference`**——少写一个，另一个端会把同一条引用属性覆盖掉，导致漏掉的那条引用找不到关联型，`Build()` 抛 `无法为X的属性Y配置关联引用`（实测见范例九）。另注意 `AssociationReference` 的形参是 `out PropertyInfo`，**不能串在 `HasMapping(...)` 的长链上**，要先取端再分两行写。
> 官方文档的原话是「注意配置两个端的具体配置顺序即可」——顺序反了，父子就会颠倒。
> 若顺序容易搞混，可考虑改用显式关联型承载，让两端的语义在类型上就分得清。

---

## 范例四：两个类之间的多条隐式关系

### 领域类（节选）

```csharp
/// <summary>
///     表示员工
/// </summary>
public class Employee
{
    /// <summary>
    ///     员工编码
    /// </summary>
    public string EmployeeCode { get; set; }

    /// <summary>
    ///     名称
    /// </summary>
    public string Name { get; set; }

    /// <summary>
    ///     管理的房间（一对多）
    /// </summary>
    public virtual List<OfficeRoom> ManageRooms { get; set; }

    /// <summary>
    ///     工作的房间（一对一）
    /// </summary>
    public virtual OfficeRoom WorkRoom { get; set; }

    /// <summary>
    ///     工作的房间编码
    /// </summary>
    public string WorkRoomCode { get; set; }
}

/// <summary>
///     表示办公室房间
/// </summary>
public class OfficeRoom
{
    /// <summary>
    ///     房间号
    /// </summary>
    public string RoomCode { get; set; }

    /// <summary>
    ///     房间名称
    /// </summary>
    public string Name { get; set; }
}
```

> 官方示例用的是「私有字段 + 公开属性」写法并在属性上标 `virtual`。上面的简化写法保留了
> 关键要素（`Employee` 上**两个**指向 `OfficeRoom` 的引用属性、一对一与一对多的差异、
> 主键都是 `string`）。`virtual` 只在要开延迟加载时才必需。

### 推导

- 两条独立关系：`Employee.WorkRoom` ↔ `OfficeRoom`（一对一），`Employee.ManageRooms` ↔ `OfficeRoom`（一对多）。
- 关联表：工作房间关系是一对一 → 落在 `Employee` 表；管理房间关系是一对多 → 落在独立的关联表（示例中命名 `ManageRoom`）。
- 关键点：**两个类之间有多条隐式关系时，光靠 `AssociationEnd<T>()` 无法区分是哪一条**——
  两个建造器里的端类型组合完全相同，Obase 的关联端标签由端类型名排序生成，会认为它们是同一条关系。
  **必须在关联端上调用 `AssociationReference(表达式)` 显式声明这一端对应哪个引用属性**，
  才能让不同的引用各自使用不同的隐式关联型。

### 成品配置

```csharp
//配置员工
var employeeConfiguration = modelBuilder.Entity<Employee>();
employeeConfiguration.HasKeyAttribute(p => p.EmployeeCode).HasKeyIsSelfIncreased(false);
employeeConfiguration.ToTable("Employee");

//配置办公室房间
var officeRoomConfiguration = modelBuilder.Entity<OfficeRoom>();
officeRoomConfiguration.HasKeyAttribute(p => p.RoomCode).HasKeyIsSelfIncreased(false);
officeRoomConfiguration.ToTable("OfficeRoom");

//配置员工管理的房间关系
var manageAssociationConfiguration = modelBuilder.Association();
var manageEmployeeEnd = manageAssociationConfiguration.AssociationEnd<Employee>();
manageEmployeeEnd.HasMapping("EmployeeCode", "EmployeeCode");
//两个类间有多种关系时，必须用 AssociationReference 指明此端对应哪个引用属性
manageEmployeeEnd.AssociationReference(p => p.ManageRooms);
manageAssociationConfiguration.AssociationEnd<OfficeRoom>().HasMapping("RoomCode", "RoomCode");
manageAssociationConfiguration.ToTable("ManageRoom");

//配置员工工作的房间关系
var workAssociationConfiguration = modelBuilder.Association();
var workEmployeeEnd = workAssociationConfiguration.AssociationEnd<Employee>();
workEmployeeEnd.HasMapping("EmployeeCode", "EmployeeCode");
//另一个引用属性
workEmployeeEnd.AssociationReference(p => p.WorkRoom);
workAssociationConfiguration.AssociationEnd<OfficeRoom>().HasMapping("RoomCode", "WorkRoomCode");
workAssociationConfiguration.ToTable("Employee");
```

注意两条关系的 `OfficeRoom` 端映射字段不同（`"RoomCode"` vs `"WorkRoomCode"`），
因为它们落在不同的表里、用途也不同——这正是需要人工确认的「列名约定」。`Employee` 端在两张表里
都映射到 `EmployeeCode`，因为两张表的该列语义一致。

> 另一种可行做法是引入显式关联型来表达其中一条关系（见 `advanced-configs-modeling.md` §4
> 隐式关联的显式化）。关系上有独有属性时，显式关联型是更自然的选择。

---

## 范例五：只有"重建构造"的领域类（构造器与会话补配）

### 为什么单列一个范例

前面的范例都假设类里有**无参构造函数**，所以构造器靠推断就能命中、配置里一个字都不用写。真实项目里相当常见另一种写法：**私有字段 + 一个"仅用于反持久化"的带参构造**，把对象重建的入口收窄。这种写法下推断会**直接失败**，且失败的不是个别类型而是**一整批**——只要用了这个写法，所有实体型和显式关联型都要补构造器。

### 领域类（节选）

```csharp
/// <summary>
///     客户。
/// </summary>
public class Client
{
    private long _clientId;
    private string _name;
    private Ticket _ticket;          // 外部包类型，且属性不是 public

    /// <summary>初始化Client类的新实例。</summary>
    public Client(long clientId) { _clientId = clientId; }

    /// <summary>仅用于对象重建（如反持久化）。</summary>
    protected internal Client(long clientId, string name)
    {
        _clientId = clientId;
        _name = name;
    }

    public long ClientId { get => _clientId; protected internal set => _clientId = value; }
    public string Name { get => _name; set => _name = value; }
}

/// <summary>
///     客户与伙伴企业之间建立的服务关系。
/// </summary>
public class ServiceRelationship
{
    private long _clientId;
    private long _enterpriseId;

    /// <summary>仅用于对象重建（如反持久化）。</summary>
    protected internal ServiceRelationship(long enterpriseId, long clientId)
    {
        _enterpriseId = enterpriseId;
        _clientId = clientId;
    }

    public long ClientId { get => _clientId; protected internal set => _clientId = value; }
    public long EnterpriseId { get => _enterpriseId; protected internal set => _enterpriseId = value; }
    public Client Client { get; protected internal set; }
    public PartnerEnterprise Enterprise { get; protected internal set; }
}
```

### 推导

- 归属：`Client` 有 `ClientId`（注释写明"客户标识"）→ 实体型；`ServiceRelationship` 只引用 2 个实体型、带各端主键 → **显式关联型**（`inference-and-validation.md` §1.2 ②3）。
- 主键：`ClientId` / `EnterpriseId` 都**不命中** `code`/`id`/`类名code`/`类名id` 四种候选名 → 必须显式 `HasKeyAttribute`。
- **构造器：两者都没有无参构造**——`Client` 的两个构造都带参，`ServiceRelationship` 只有一个带参的 `protected internal`。→ 两个都要 `HasConstructor(ConstructorInfo)`。
- 参数绑定：`ServiceRelationship` 的构造参数是 `(enterpriseId, clientId)`，`Map` 的**顺序必须与参数顺序一致**。
- 外部包属性：`Client.Ticket` 是非 public 属性，不进反射管道，不需要为它配任何东西。

### 成品配置

```csharp
using System.Reflection;

//配置客户
var clientEntityConfiguration = modelBuilder.Entity<Client>();
clientEntityConfiguration.HasKeyAttribute(p => p.ClientId).HasKeyIsSelfIncreased(true);
clientEntityConfiguration.ToTable(nameof(Client));
//类里没有无参构造，仅有的 protected internal Client(long, string) 用于反持久化 → 显式指定
//统一用 HasConstructor(ConstructorInfo) + Ctors.Get<T>(参数类型表)
clientEntityConfiguration
    .HasConstructor(Ctors.Get<Client>(typeof(long), typeof(string)))
    .Map(p => p.ClientId)                                        // 第 1 个参数 → ClientId
    .Map(p => p.Name)                                            // 第 2 个参数 → Name
    .End();

//配置服务关系（客户 与 伙伴企业）
var serviceRelationshipConfiguration = modelBuilder.Association<ServiceRelationship>();
serviceRelationshipConfiguration.AssociationEnd(p => p.Client).HasMapping("ClientId", "ClientId");
serviceRelationshipConfiguration.AssociationEnd(p => p.Enterprise).HasMapping("EnterpriseId", "EnterpriseId");
serviceRelationshipConfiguration.ToTable(nameof(ServiceRelationship));
//同样没有无参构造 → 显式指定；注意 Map 的顺序与 (enterpriseId, clientId) 一致
serviceRelationshipConfiguration
    .HasConstructor(Ctors.Get<ServiceRelationship>(typeof(long), typeof(long)))
    .Map(p => p.EnterpriseId)                                    // 第 1 个参数 → EnterpriseId
    .Map(p => p.ClientId)                                        // 第 2 个参数 → ClientId
    .End();
```

### 两个容易连带踩到的坑

1. **`GetConstructor` 漏标志取回 `null`**：不带 `BindingFlags.NonPublic` 时找不到 `protected internal` 构造，返回 `null`，报的是 `传入的XXX构造函数为空.`——和"没有无参构造"那条文案不同，但根因是同一处。
2. **`Map` 数不对会当场抛**：参数没配完就 `End()` 会被 `ParameterConfiguration` 拒绝。参数个数、顺序、由哪个成员接收，三者都要对上，`Map` 不是"声明这属性持久化"，而是"第 i 个构造参数从哪个成员取值"。

---

## 范例六：关系型无无参构造，仍按显式关联型配

### 为什么单列一个范例

范例五讲了"只有重建构造"的**实体型**怎么补 `HasConstructor`。这里回答紧跟着的一个诱惑：**关系型（显式关联型）同样只有重建构造时，是不是就只能退化成"实体型 + 联合主键"？**

**不是。** `HasConstructor(ConstructorInfo).Map(...).End()` 定义在 `StructuralTypeConfiguration<TStructural,TConfiguration>` 上，`EntityTypeConfiguration<T>` 与 `AssociationTypeConfiguration<T>` **共用同一份实现**，显式关联型上用起来一模一样。仅凭"它没有无参构造"就改判类型，属于被技术困难带偏。

### 领域类

```csharp
/// <summary>表示团购报名的认购项</summary>
public class SubscribingItem
{
    private readonly long _clientId;    //报名的客户ID
    private readonly long _goodsId;     //认购商品的ID
    private readonly int _teamBuyId;    //团购的ID

    private int _amount;                //认购数量（关系上的独有属性）
    private Goods _goods;
    private TeamBuySignup _teamBuySignup;

    internal SubscribingItem(TeamBuySignup signup, Goods goods, short amount) { /* ... */ }

    /// <summary>反持久化用构造函数</summary>
    protected SubscribingItem(long clientId, int teamBuyId, long goodsId) { /* ... */ }

    public int Amount { get => _amount; protected internal set => _amount = value; }
    public long ClientId => _clientId;
    public long GoodsId => _goodsId;
    public int TeamBuyId => _teamBuyId;
    public Goods Goods { get => _goods; protected internal set => _goods = value; }
    public TeamBuySignup TeamBuySignup { get => _teamBuySignup; protected internal set => _teamBuySignup = value; }
}
```

### 推导

- 归属：只引用 `TeamBuySignup` 与 `Goods` **两个**实体型，没有自己的 `Id`/`Code`，而 `Amount` 是**独属于这条关系**的属性 → **显式关联型**（§1.2 ②1）。
- 端与映射（规则二）：端类型所在表与关联表 `SubscribingItem` 不同表，两端主键都不叫 `id`/`code` → 列名即主键名。
  - `TeamBuySignup` 端有**两个**主键（`TeamBuyId`、`ClientId`）→ 该端要配**两条** `HasMapping`；
  - `Goods` 端一个主键 → 一条。
- **端复用**：端的多条 `HasMapping` 必须落在**同一个端**上，所以 `AssociationEnd(p => p.TeamBuySignup)` 的返回值要先存进变量。写成两遍 `AssociationEnd(...)` 会得到两个端，报 `关联端End2(...)的标识属性ClientId应有且仅有1个映射,实际有0个.`
- 构造器：只有 `protected SubscribingItem(long clientId, int teamBuyId, long goodsId)` → 三个参数按**原顺序** `Map` 到 `ClientId` / `TeamBuyId` / `GoodsId`。

### 成品配置

```csharp
//配置认购项（团购报名 与 商品 之间的关系）
var subscribingItemConfiguration = modelBuilder.Association<SubscribingItem>();

//报名的标识是两个属性，(TeamBuyId, ClientId) 都要映射 —— 必须复用同一个端的返回值
var subscribingItemEnd = subscribingItemConfiguration.AssociationEnd(p => p.TeamBuySignup);
subscribingItemEnd.HasMapping("TeamBuyId", "TeamBuyId");
subscribingItemEnd.HasMapping("ClientId", "ClientId");

subscribingItemConfiguration.AssociationEnd(p => p.Goods).HasMapping("GoodsId", "GoodsId");
subscribingItemConfiguration.ToTable(nameof(SubscribingItem));

//显式关联型照样能配构造参数映射，写法与实体型完全相同（同样用 HasConstructor(ConstructorInfo)）
subscribingItemConfiguration
    .HasConstructor(Ctors.Get<SubscribingItem>(typeof(long), typeof(int), typeof(long)))
    .Map(p => p.ClientId)
    .Map(p => p.TeamBuyId)
    .Map(p => p.GoodsId)
    .End();
```

实测：上述配置连同"多维端"一起跑 `OdmValidator` 返回 `IsValid = true`，映射视图里该关联型的两个端映射齐全。

### 什么时候才**真的**该改判成实体型

只有下面两条能推翻 ②：

**① 关联型又引用了别的类型（硬性结构约束，必须改判）。** 关联型**不能再引用其他的实体型或关联型**——它只表达"两端之间的那条关系"。所以一旦这个类除了两端之外**还引用了第三个类型**，它就已经不是一个"关联"，而是一个**由关联转成的实体型**：主键取各被引用实体主键组成的**联合主键**，"与那个第三类型的关系"由它自己作为一端另行承载。

一个真实形态：有个类本来表达"团购 ↔ 客户"这条关联，但它**又引用了"商品"**（因为报名时要记录认购了哪些商品）。此时：

```
TeamBuySignup        //本来只想表达"团购 ↔ 客户"这条关联
  ├ TeamBuyId        //团购端
  ├ ClientId         //客户端
  ├ TeamBuy          //→ 团购（关联端）
  ├ Client           //→ 客户（关联端）
  ├ SubscribingItems //→ 认购项  ← 第三个引用！它已经不只是"一条关联"了
  └ ReceiverAddress / SignedTime / ...
```

结论：**判为实体型**，主键 `(TeamBuyId, ClientId)`；"与商品的关系"不放在它内部，而是由**认购项**那个显式关联型（一端是 `TeamBuySignup`、另一端是 `Goods`）来承载。这就是"关联型转实体型"最常见的来源。

**② 这个类自己就是别的关联的端。** 它被另一个关联型/隐式关联当作端引用（且带端映射），此时它必须先是实体型——显式关联型没有主键，无法作为端被 `HasMapping` 映射。

此外，它在业务上**有自己的标识与生命周期**（能脱离两端独立存在、需要单独被查询/引用）时，同样判实体型。

"它没有无参构造""它的属性都是只读的""联合主键不好配"——**都不是理由**：只读属性用"用作构造参数"满足，构造参数用 `HasConstructor(ConstructorInfo).Map(...).End()` 满足。

> 反过来说，如果一个类是实体型（有主键、有自己的生命周期），**不要**因为"它引用了两个实体型、看起来像中间表"就降级成显式关联型——显式关联型没有主键、没有独立标识，配不出来。

> 下面范例八来自 TeamBuy 的实测工程、范例九来自 Domain 包的实测工程（TeamBuy 6 个实体型 + 3 个显式关联型），两条都是"整轮都卡在同一个原因上"的形态：范例八是**9 个类型全部命中**、范例九是**一个类型的两个引用撞在一起**。看懂这两种形态，比记住单条报错有用。

---

## 范例七：有公开无参构造，但仍要另配带参构造（只读属性）

### 为什么单列一个范例

范例五讲的是"一个无参构造都没有"，范例六讲的是"显式关联型没有无参构造"。这个范例补上第三种、也最容易漏掉的形态：**类型明明有可用的无参构造，构造器这一项看起来已经过了，却仍然建模失败**——因为它有**只读属性**。

"有没有无参构造"和"属性能不能被赋上值"是**两件独立的事**，只查前者会漏掉一类问题。下面这份实测报错就是这么来的。

### 领域类（外部包内，节选）

```csharp
//在引用的 NuGet 包里
public class Ticket
{
    public string UserName { get; }              //只有 getter，没有 setter
    public string MobileNO { get; set; }
    public DateTime CreatedTime { get; }         //只有 getter，没有 setter
    public long TicketId { get; protected internal set; }
    public string Password { get; }              //只有 getter，没有 setter

    public Ticket() { }                                                    //有无参构造
    protected internal Ticket(long ticketId, string username,
                             string password, DateTime createdTime) { }    //带参构造
}
```

### 直接按"有无参构造"过掉的后果

```csharp
var ticketEntityConfiguration = modelBuilder.Entity<Ticket>();
ticketEntityConfiguration.HasKeyAttribute(p => p.TicketId).HasKeyIsSelfIncreased(true);
ticketEntityConfiguration.ToTable(nameof(Ticket));
//有无参构造 → 认定"构造器这项没问题"，不配 HasConstructor
```

`OdmValidator` 返回的不是"通过"，而是：

```
类型Domain.Authentication.Ticket存在3个完整性检查错误:
1. [ODM]Domain.Authentication.Ticket的属性UserName没有设值器,且没有在构造函数中使用.
2. [ODM]Domain.Authentication.Ticket的属性CreatedTime没有设值器,且没有在构造函数中使用.
3. [ODM]Domain.Authentication.Ticket的属性Password没有设值器,且没有在构造函数中使用.
```

### 推导

1. **a（有可用构造函数）成立**：`Ticket()` 是 `public`，推断会选中它。
2. **b（每个属性能被赋值）不成立**：`UserName` / `CreatedTime` / `Password` 都只有 getter。判据看的是 **setter 的元数据可见性**：
   - `TicketId` 是 `protected internal set` → **算**有设值器（`IsFamilyOrAssembly`）；
   - `MobileNO` 是 `public set` → 算；
   - 三个只读属性没有任何 setter → **不算**。
3. **解法**：改用那个**带参构造**，把三个只读属性都 `Map` 进去。`HasConstructor(ConstructorInfo)` 会**覆盖**推断选中的无参构造。

> 注意"只读属性"**不限于主键**：这里三个都不是主键。只要报错文案是 `的属性{名}没有设值器,且没有在构造函数中使用.`（主键版本会写成 `的键属性{名}...`），就是 b 没过。
>
> 另外，`internal set` / `protected internal set` / `private protected set` 都**算**有设值器——外部包类型的属性大量是这种可见性，不要因为"从我的程序集访问不到"就误判成只读。

### 成品配置

```csharp
//配置身份凭证
var ticketEntityConfiguration = modelBuilder.Entity<Ticket>();
ticketEntityConfiguration.HasKeyAttribute(p => p.TicketId).HasKeyIsSelfIncreased(true);
ticketEntityConfiguration.ToTable(nameof(Ticket));
//UserName / Password / CreatedTime 是只读属性，靠"用作构造参数"满足设值器要求
ticketEntityConfiguration
    .HasConstructor(Ctors.Get<Ticket>(
        typeof(long), typeof(string), typeof(string), typeof(DateTime)))
    .Map(p => p.TicketId)      //对应第 1 个参数 ticketId
    .Map(p => p.UserName)      //对应第 2 个参数 username
    .Map(p => p.Password)      //对应第 3 个参数 password
    .Map(p => p.CreatedTime)   //对应第 4 个参数 createdTime
    .End();
```

实测：改成本配置后同一次 `OdmValidator.Validate()` 返回 `IsValid = true`。

**`Map` 的顺序必须与构造参数顺序一致**（`Map` 每次从参数队列里取出下一个参数），**成员不限于主键**；少 `Map` 会在 `End()` 抛 `还有参数没有配置，不能返回.`，多 `Map` 被**静默忽略**——两头都不会提示你写错了。

> **但"不限于主键"不等于"什么都能绑"**：`Map` 里的成员必须是**本类型上作为属性落库的成员**（主键、标量、只读标量）。**关联引用与关联端都不能进 `Map`**——这是框架的**确定性限制**：绑到关联引用上，**6.5.5 起在 `Map` 当场抛 `ArgumentException`**（6.5.5 之前是配置期静默、到 `Build()` 抛裸 NRE）；绑到关联端上则报 `[ODM]{类型}的关联端{端名}没有设值器.`。本范例里 `TicketId` / `UserName` / `Password` / `CreatedTime` 全是标量，所以合法。

---

## 范例八：整批类型都缺合格构造器（9 个类型全中）

### 为什么单列一个范例

范例五、范例六、范例七各讲了**一个**类型缺构造器的情形。真实项目里更常见的是**同一份领域模型里所有类型都缺**——因为它们出自同一种写法。这时"跑一次校验、补一个类型、再跑一次"要来回十几轮，**先把整批捞出来一次配全**才是对的节奏。

### 现场：第一次校验就停在第一个类型

域类是 TeamBuy（6 个实体型 + 3 个显式关联型），全部采用"私有字段 + 仅用于重建的带参构造"：

| 类型 | 类里的构造函数 | 有合格的 public 无参构造吗 |
|---|---|---|
| `Client` | `public Client(string, string)`、`protected Client(long)` | 没有 |
| `Goods` | `public Goods(string, float)`、`protected Goods(long)` | 没有 |
| `TeamBuy` | `public TeamBuy(TeamBuyGrade, Client)`、`protected TeamBuy(int)` | 没有 |
| `TeamBuyGrade` | `public TeamBuyGrade(string, int)`、`protected TeamBuyGrade(int, int, DateTime)` | 没有 |
| `Order` | `public Order(Goods[], short[], Client, string)`、`protected internal Order(long)` | 没有 |
| `TeamBuySignup` | `public TeamBuySignup(TeamBuy, Client, string, Goods[], short[])`、`protected TeamBuySignup(int, long)` | 没有 |
| `TeamBuyGoods`（显式关联型） | `private TeamBuyGoods(TeamBuyGrade, Goods, float)`、`protected TeamBuyGoods(int, long)` | 没有 |
| `SubscribingItem`（显式关联型） | `internal SubscribingItem(...)`、`protected SubscribingItem(long, int, long)` | 没有 |
| `OrderingGoods`（显式关联型） | `internal OrderingGoods(...)`、`protected OrderingGoods(long, long)` | 没有 |

第一次 `OdmValidator.Validate()` 直接抛：

```
Unhandled exception. System.ArgumentException: 无法获取TeamBuy.Client的public或protect internal且无参的构造函数,请为其配置构造函数.
   at Obase.Core.Odm.Builder.EntityTypeConfiguration`1.CreateReally(ObjectDataModel buidingModel)
```

**这行异常只说了 `Client` 一个类型**，但真正的问题是九分之一——照着"改一个、跑一次"走，要跑九轮。

### 正确节奏：先把整批捞出来

1. **扫一遍所有会被注册的类型**（实体型 + 显式关联型，**显式关联型一样要**），列出构造函数可见性与参数表；只要**没有一个** `public`/`internal`/`protected internal`/`private protected` 的无参构造，就进"待补"清单；
2. 对每个待补类型，挑那条**只用于重建的带参构造**（通常是参数全是主键/只读属性写法的那条），记下参数**类型与顺序**；
3. **一次配全**，再跑校验。

### 成品：9 个类型一次性配完

```csharp
//配置客户
var clientEntityConfiguration = modelBuilder.Entity<Client>();
clientEntityConfiguration.HasKeyAttribute(p => p.ClientId).HasKeyIsSelfIncreased(true);
clientEntityConfiguration.ToTable(nameof(Client));
clientEntityConfiguration.HasConstructor(Ctors.Get<Client>(typeof(long)))
    .Map(p => p.ClientId)
    .End();

//配置团购等级：Threshold 与 CreatedTime 是只读属性，只能靠构造参数赋值
var gradeEntityConfiguration = modelBuilder.Entity<TeamBuyGrade>();
gradeEntityConfiguration.HasKeyAttribute(p => p.GradeId).HasKeyIsSelfIncreased(true);
gradeEntityConfiguration.ToTable(nameof(TeamBuyGrade));
gradeEntityConfiguration.HasConstructor(
        Ctors.Get<TeamBuyGrade>(typeof(int), typeof(int), typeof(DateTime)))
    .Map(p => p.GradeId)        //第 1 个参数 gradeId
    .Map(p => p.Threshold)      //第 2 个参数 threshold
    .Map(p => p.CreatedTime)    //第 3 个参数 createdTime
    .End();

//……其余 7 个类型同形，略

/// <summary>取构造函数的小工具：类型多时把 BindingFlags 收在一处，避免一个个写错</summary>
internal static class Ctors
{
    public static ConstructorInfo Get<TStructural>(params Type[] parameterTypes)
    {
        return typeof(TStructural).GetConstructor(
            BindingFlags.Instance | BindingFlags.Public | BindingFlags.NonPublic,
            null, parameterTypes, null);
    }
}
```

几个容易漏的点（都来自实测）：

- **显式关联型同样要配构造器**（`TeamBuyGoods` / `SubscribingItem` / `OrderingGoods`）——它们各自只有 `private` 或 `internal` + `protected` 的构造，一个合格无参构造都没有；
- **`Order` 的 `protected internal Order(long)` 也算合格无参？不算**——"protected internal"说的是可见性合格，但它**带一个参数**，推断只认参数个数为 0 的构造；
- **`TeamBuySignup` 是联合主键 + 只读主键属性**：主键 `TeamBuyId` / `ClientId` 只有 `=> _xxx` 的只读表达式体属性，必须`Map` 进构造参数，同时 `HasKeyIsSelfIncreased(false)`；
- 实体型 `Order` 的**主键叫 `Number`**（不叫 `OrderId`），不命中 `id`/`code` 命名，必须显式 `HasKeyAttribute`。

补完之后同一份配置 `OdmValidator` 返回 `IsValid = true`（6 实体型 / 3 显式关联型 / 6 条隐式关联）。

---

## 范例九：同一个类型的两条引用（单值 + 集合，集合端 `List<T>` / `T[]` / 抽象集合都算）——自关联，别急着忽略

### 为什么单列一个范例

外部包类型里最常见的"推断不出来"不是主键、不是构造器，而是**引用属性的类型形态**：`Superior { get; }` 能推断，`Subordinates { get; set; }` 却是 `IReadOnlyList<District>`，于是 `Build()` 直接抛异常。**第一反应应该是"补一条自关联把它显式建出来"，而不是"忽略掉算了"**——忽略能过校验，但对象导航就没了；自关联同样能过校验，导航还在。

### 现场

`Domain.Common.District` 是地区：上级 `Superior`、下级 `Subordinates`。只写 `Entity<District>().HasKeyAttribute(p => p.Code).ToTable("District")`，校验直接抛：

```
Unhandled exception. System.ArgumentException: 无法为District的属性Subordinates配置关联引用,
请检查是否为此属性关联引用对应的关联型(如已存在相同关联端的其他引用或此属性的类型未被配置为显式关联型).
(Parameter 'Subordinates')
```

查元数据才知道两条引用形态不一样：

```csharp
public District Superior { get; internal set; }          //类型就是 District → 能推断成关联引用
public IReadOnlyList<District> Subordinates { get; set; } //抽象集合 → 推断建不出关联引用
```

### 做对的那一版：显式自关联，两个端各绑一条引用

```csharp
var districtEntityConfiguration = modelBuilder.Entity<District>();
districtEntityConfiguration.HasKeyAttribute(p => p.Code).HasKeyIsSelfIncreased(false);
districtEntityConfiguration.ToTable(nameof(District));

//District 是自关联：Superior 指向上级，Subordinates 是下级集合（IReadOnlyList<District>）
var superiorAssociation = modelBuilder.Association();
var superiorEnd = superiorAssociation.AssociationEnd<District>();
superiorEnd.HasMapping("Code", "Code");               //上级：本表 Code 列
superiorEnd.AssociationReference(p => p.Superior);
var subordinatesEnd = superiorAssociation.AssociationEnd<District>();
subordinatesEnd.HasMapping("Code", "SuperiorCode");   //下级：本表 SuperiorCode 列
subordinatesEnd.AssociationReference(p => p.Subordinates);
superiorAssociation.ToTable(nameof(District));
```

实测：`OdmValidator` 返回 `IsValid = true`，`District` 有 **2 个关联引用**（`Superior` / `Subordinates`），都指向同一个关联型 `ImplicitAssociation_District_District<>1`，映射表都是 `District`。**对象导航保住了，一个属性都没忽略。**

三个必须记住的细节：

1. **两个 `AssociationEnd<District>()` 是两个端**（类型相同，靠绑定属性区分左右），不是"同一个端配两次"；
2. **`AssociationReference` 一个都不能少**：只写 `HasMapping` 时，第二个端会把同一条引用属性覆盖掉，`Subordinates` 仍然落空，报的还是那句 `无法为...配置关联引用`；
3. **`AssociationReference` 不能串在链上**：它的形参是 `out PropertyInfo`，`end.HasMapping(...).AssociationReference(p => p.X)` 编译报 `CS1503`。先把端存进变量，再分两行。

### 集合端写成数组（`District[]`）：同一条写法，不需要特殊处理

把 `Subordinates` 的声明从 `IReadOnlyList<District>` 换成 `District[]`，上面那段四步配置**一个字都不用改**，`OdmValidator` 同样返回 `IsValid = true`：`District` 有 **2 个关联引用**（`Superior` / `Subordinates`），都指向 `ImplicitAssociation_District_District<>1`，`SuperiorCode` 列照旧——与 `List<District>` 版本逐项一致（实测）。

不写自关联时，数组抛的报错与抽象集合**不是同一句**：

```
System.ArgumentException: 无法为District的属性Subordinates配置关联引用,已存在相同关联端标签的关联引用.
(Parameter 'Subordinates')
```

原因是同一实体上两条引用的**元素类型相同**，`AssociationConfiguratorBuilder.GenerateEndsTag` 给它们算出同一个端标签，第一条登记进 `_implicitAssoRefProperties` 后第二条命中 `FindProperty(endTags) != null`（`EntityTypeConfiguration.cs:397-401`）。**这句报错的意思是"自关联要手写"，不是"数组类型不支持"**——`Utils.GetIsMultiple` 对 `T[]` 取 `GetElementType()`、对 `List<T>` 取 `GenericTypeArguments[0]`，两者都判成"多重"（`Utils.cs:181-203`），`AssociationEndConfiguration.AssociationReference` 系列重载对两者也是同一套处理。`List<T>` 版本不写自关联时抛的是同一句。

**看到 `已存在相同关联端标签` 就这么办**：不要判"这个引用配不了"、更不要 `Ignore`，直接照上面的四步把自关联写出来。

### 同类的另外几处（**包括看起来能推断的，也要手写**）

`Domain.Goods.Category`（`Parent` + `List<Category> Children`）、`Domain.Goods.DisplayCategory`（`Parent` + `List<DisplayCategory> Children`）、`Domain.Authentication.Permission`（`Parent` + `IReadOnlyList<Permission> Children`）也都是自关联。

- `Category` / `DisplayCategory` 的两条引用**本身都是可推断类型**（`Category` 或 `List<Category>`），但 `Category` 同时被 `CategoryAttribute` 以 `HasMapping("CategoryId", …)` 引用，推断出来的端对应关系会对不上；**照样按上面同一段写法手写**，实测通过。
- `Permission` 与 `District` 同型：一条单值 + 一条 `IReadOnlyList<T>`，**同一段写法、同样通过**，`Parent`（`Code` → `Code`）与 `Children`（`Code` → `ParentCode`）两个引用都建了出来，模型视图里是 `ImplicitAssociation_Permission_Permission<>1`，`ParentCode` 列照旧保留。**结论：只要两条引用能配成"一条本表主键列 + 一条本表外键列"，自关联就一定写得出来，不要先假设它不行。**

### 什么时候才可以退到 `Ignore`

自关联的判定标准只有一条：**两条引用能不能配成"一条本表主键列端 + 一条本表外键列端"**。能，就手写自关联（`District`、`Permission`、`Category`、`DisplayCategory` 四个实测全部能）。

只有当两条引用**指向的端对不上**（不是同一个实体型的父/子，或者其中一条指向的是接口/结构体，根本没有可绑定的关联型）时，才退到：

```csharp
//示例：Order.Buyer 是 IBuyer 接口、OrderItems 是别的实体型的集合——都不属于自关联，也不可绑定
orderEntityConfiguration.Ignore(p => p.Buyer);
orderEntityConfiguration.Ignore(p => p.OrderItems);
```

并在交付报告里写明"忽略了哪几条、原因是 X、影响是对象导航不可用"。**不能只说"忽略了一些属性"**——清单的列与纪律见 `delivery-report.md`「交付时要报告什么」③-ter，填好的样例见 `post-generation-checklist.md` D4。

### 顺序很重要

**自关联是必写项，不是候选方案。** 本轮实测的四个自关联（`District`、`Category`、`DisplayCategory`、`Permission`）**全部手写配置并通过**，导航一条没丢；其中 `Permission` 我一度误判为"绑不明白、只能忽略"，实际与 `District` 完全同型、同一段写法就通了——**别急着下"配不出来"的结论**。真正需要 `Ignore` 的是指向接口/结构体属性的那几条（`Order.Buyer`、`OrderItem.Sku` 等）。

---

## 范例十：同一个简单类型名在多个包里各有一份（配置多包时必踩）

### 现象

目标项目要同时为 `Authentication` / `Buying` / `Common` / `Goods` / `MTO` 五个包配模型时，配置文件一开头就是一堆 `using`，于是同一批简单名反复冲突：

| 简单名 | 各包里的类型 | 冲突表现 |
|---|---|---|
| `Attribute` | `Domain.Goods.Attribute`、`System.Attribute` | `CS0104: "Attribute"是"Domain.Goods.Attribute"和"System.Attribute"之间的不明确的引用` |
| `Sku` | `Domain.Goods.Sku`（实体）、`Domain.Buying.Sku`（结构体） | `CS0104` |
| `OrderItem` | `Domain.Buying.OrderItem`（实体）、`Domain.MTO.OrderItem`（实体） | `CS0104` |
| `IGoods` | `Domain.Buying.IGoods`、`Domain.MTO.IGoods` | 同上（配接口时） |

用 `modelBuilder.Entity<Attribute>()` 这种**泛型入口**时，编译器必须先把简单名解析成具体类型，所以冲突直接落在 `Entity<T>` 的这一行上，报错看起来像"Obase 不认这个类型"，实际是 C# 的命名解析问题。

### 解法：**一个包一个静态类，集中在 `OdmConfigurations/` 文件夹**，由入口按引用链调用

最省事也最不容易再撞的做法不是"给 `using` 打补丁"，而是**把配置按包拆成独立文件**：一个包 = 一个 `.cs` 文件 = 一个静态类；入口 `OdmConfiguration` 只负责按顺序调用它们。同名类型被**物理隔离**在不同文件里，别名只在各自文件里各写一份。

```
<领域项目>.Infrastructure/
├─ OdmConfigurations/
│   ├─ OdmConfiguration.cs                          //入口：只做编排
│   ├─ DomainCommonOdmConfiguration.cs          //1
│   ├─ DomainAuthenticationOdmConfiguration.cs  //2（依赖 Common）
│   ├─ DomainBuyingOdmConfiguration.cs          //3（依赖 Common）
│   ├─ DomainGoodsOdmConfiguration.cs           //4
│   └─ DomainMtoOdmConfiguration.cs             //5
```

入口文件一个类型都不配，只排顺序：

```csharp
public static class OdmConfiguration
{
    public static void Configure(ModelBuilder modelBuilder)
    {
        //顺序 = 包引用链：被依赖的包在前。下层包的类型先注册好，上层包推断关联时才能解析到端类型
        DomainCommonOdmConfiguration.Configure(modelBuilder);          //Common 谁都不依赖
        DomainAuthenticationOdmConfiguration.Configure(modelBuilder);  //依赖 Common
        DomainBuyingOdmConfiguration.Configure(modelBuilder);          //依赖 Common
        DomainGoodsOdmConfiguration.Configure(modelBuilder);
        DomainMtoOdmConfiguration.Configure(modelBuilder);
    }
}
```

各包文件里各写各的别名，互不干扰：

```csharp
//DomainGoodsOdmConfiguration.cs
using GoodsAttributeType = Domain.Goods.Attribute;   //与 System.Attribute 冲突

public static class DomainGoodsOdmConfiguration
{
    public static void Configure(ModelBuilder modelBuilder)
    {
        var attributeEntityConfiguration = modelBuilder.Entity<GoodsAttributeType>();        attributeEntityConfiguration.HasKeyAttribute(p => p.AttributeId);
        attributeEntityConfiguration.ToTable("Attribute");   //表名是业务名，不是别名
    }
}
```

几个要点：

1. **拆分带来的不只是消歧，还有顺序控制**：`Domain.X` 依赖 `Domain.Y` 时 **Y 必须排在 X 前面**，否则上层包的关联引用找不到已注册的端类型。实测这组包的依赖方向是 `Common` 在底（谁都不依赖），`Authentication` / `Buying` 依赖 `Common`，`Goods` / `MTO` 不依赖其他领域包；
2. **类名带包名**（`Domain<包名>OdmConfiguration`），交付报告里"哪个包配了什么"一眼对得上；
3. **别名只在各自文件内有效**——这正是分文件的好处，`Goods.Attribute` 的别名不会污染 Buying 文件；
4. **`ToTable` 写业务名**（`"Attribute"`）：`nameof(GoodsAttributeType)` 虽然展开也是 `Attribute`，但实测踩过 `nameof(GoodsSku)` 把 `GoodsSku` 写进了表名；
5. **拆分不只服务多包**：只有一个包、但类型多到 `Configure` 超过约 120 行（或 10 个类型）时，同样要拆——按业务主题（`GoodsOdmConfiguration` / `OrderOdmConfiguration` / `MemberOdmConfiguration`…）拆静态类，入口 `OdmConfiguration` 按"谁先被谁引用"编排，见 `output-conventions.md`「输出约定 · 拆分方式二」。只有类型确实不多时才用一个 `Configure` 直接写。

> 这类冲突是**多包配置的常态**，不是个别现象：实测五个包里 `Attribute`、`Sku`、`OrderItem`、`IGoods` 四个名字各撞一次。**按包拆成独立静态类文件 + 冲突类型用别名**，一上来就这么组织，比改到一半再来打补丁省事得多。

---

## 范例十一：一次配五个包（外部包全量配一遍的实况）

### 场景

`MyDomain.Infrastructure` 要为 `Authentication` / `Buying` / `Common` / `Goods` / `MTO` 五个包的全部领域类型做配置。这类任务的目标不是"一次写对"，而是**知道会撞上哪几类问题、按什么顺序收掉**。输出结构照范例十来：**一个包一个静态类、集中在 `OdmConfigurations/` 文件夹**，由 `OdmConfiguration` 按引用链顺序调用。

### 实际过程（按发生顺序）

| # | 现象 | 处置 |
|---|---|---|
| 1 | `CS0104`：`Attribute` / `Sku` / `OrderItem` 三个简单名在多包间冲突 | 按包拆成独立静态类文件 + 冲突类型用别名（范例十） |
| 2 | `传入的Domain.Buying.InvoiceApplying构造函数为空.` | 元数据显示构造是 `(string applyingId)`，改 `Ctors.Get<InvoiceApplying>(typeof(string))` |
| 3 | `无法获取...Role的public或protect internal且无参的构造函数.` | `Role(string)` + `.Map(p => p.Code)` |
| 4 | 同上，`Category` | `Category(long)` + `.Map(p => p.CategoryId)` |
| 5 | `传入的...DisplayCategory构造函数为空.` / `无法获取...DisplayCategory的...无参构造函数.` | `DisplayCategory` 的构造是 `protected ()` / `(string)` / `(string, DisplayCategory)`——**纯 `protected` 无参构造，推断不认、显式配置认**：`cfg.HasConstructor(Ctors.Get<DisplayCategory>()).End()` 一行即可（0 参不用 `Map`），也可用 `(string)` + `.Map(p => p.Name)`。**⚠ 旧版本这条曾建议"把主键 `Id` 从 `long` 改 `string`"，那是错的**：主键类型是数据库侧的事实，改类型等于悄悄换掉表结构。复测确认保留 `Id` 为 `long`、自增，`IsValid = true` |
| 6 | 同上，`CategoryAttribute` / `Attribute` / `AttributeValue` | 分别配 `(long,long)` / `(long)` / `(long)` 构造 |
| 7 | 同上，`SelectableValue` / `GoodsAttribute` / `Sku` / `StandardValue` / `GoodsDisplayCategory` | 分别配 3/3/1/4/0 参构造 |
| 8 | 同上，`Order` | `Order(string)` + `.Map(p => p.Code)`；`Ignore` 掉 `Buyer`（`IBuyer` 接口）与 `BuyerId`（`object`）。**`OrderItems` 不需要 `Ignore`**：`OrderItem` 注册成实体型、只把它的 `Goods`(`IGoods`)/`Sku`(结构体集合)/`FinalPrice`(派生只读) 忽略掉，`List<OrderItem> OrderItems` 就能正常建出关联（复测确认，导航保留） |
| 9 | `无法为District的属性Subordinates配置关联引用` | 手写自关联 + 两端 `AssociationReference`（范例九） |
| 10 | `无法为Category的属性Parent配置关联引用` | `Category` / `DisplayCategory` 同样手写自关联（范例九同款写法） |
| 11 | `Permission的关联引用Parent的左端未能自动推断` 等 4 条完整性错误 | 起初误判成"绑不明白"改用 `Ignore`；**复核后与 `District` 完全同型，同一段手写自关联即通过**，`Parent` / `Children` 两条引用都在 |
| 12 | `OrderItem的属性FinalPrice没有设值器,且没有在构造函数中使用.` | `FinalPrice` 是 `double FinalPrice => …` 派生属性，`Ignore` |
| 13 | `ContentCategory` 报 4 条 `关联引用Parent的左端未能自动推断 / 左端…右端…` + `ImplicitAssociation_ContentCategory_ContentCategory<>16未配置映射表` | 这是**单向自引用**（只有 `Parent`、没有 `Children`）：推断建出的两端同名、且没有映射表。手写成两端、**只绑一个 `AssociationReference`**（第二个端映射 `ParentCode`、不绑引用）即通过（见范例九末段）。**注意别去"配左端"——左右端是内部字段，没有入口** |
| 14 | `ShoppingCart` 报 `主键BuyerId没有对应属性.` | 它的 `BuyerId` 是 `object`：`object` 属性**静默不进模型**，当主键就直接报这条。该类型在包里**没有可用的具体类型主键** → 不建模，并在报告里点名 |
| 15 | `BuyingItem` 映射视图里只剩 `ItemId`/`Amount` 两个简单属性 | `GoodsId`/`SkuId`/`ShoppingCartId` 都是 `object`，**不报错、直接丢弃**。这不是配错，但必须在报告里说明：这几个"多态外键"在模型里不存在 |
| 16 | 映射视图里 `CategoryOfContent`/`CategoryAttribute`/`SelectableValue` 等表出现**同名列两次**（联合主键列 + 关联端映射列） | 关联类改按实体型配的正常现象，`OdmValidator` **不报错**；建表前要让调用方核对 DDL，别把绿色校验当成 DDL 正确 |

### 收工状态

`OdmValidator` 返回 `IsValid = true`。交付物：`OdmConfigurations/` 下的 6 个文件（1 个入口 + 5 个包），以及 `MyDomain.Infrastructure.csproj` 里补的包引用（`Obase.Core` + 五个领域包）。**五个自关联（`District` / `Category` / `DisplayCategory` / `Permission` / `ContentCategory` 单向）全部手写配置，没有一处靠推断。**

> **规模数字以复测为准（包版本 `1.2.1-MyDomain` / `1.2.2-MyDomain` / `1.2.0-MyDomain` / `1.2.11.1-MyDomain` / `1.2.0.1-MyDomain`）**：把五个包里**判得出实体型的类型全部配完**是 **44 个实体型 / 46 个关联型 / 62 条关联引用**，另有 **26 个类**未建模（6 个抽象基类 `Version`/`SynchronizationEvent`/`SynchronizerFactory`/`ThreadSynchronizationProviderBase`/`AuthenticationNoticeParserFactory`/`PermissionRepository`，6 个 `Token` 内嵌实现类，其余为瞬态/服务/事件类与 3 个没有可用主键的类型），接口/枚举/结构体按规则本就不进模型。**旧版这里写的"24 个实体型 / 34 条关联引用"是当时那份配置的局部数字，不能当作"配完五个包"的规模参照**——按它去核对会误以为漏配了二十个类型。
>
> 其中 **13 条关联是"不配继承"复制出来的**：`Content` 的 5 个子类各复制一条 `Categories`+`Tags`（10 条，全部落在 `CategoryOfContent` / `TagOfContent` 两张表上，表里因此多出 `AdvertisementCode`/`ArticleCode`/`ImageGroupCode`/`ThirdpartyCode`/`VoiceCode` 等外键列），`Order` 的 3 个子类各复制一条 `OrderItems`（3 条，落在 `OrderItem` 表）。
>
> **这 13 条在后续复测里被继承收回去了**：给 `Order` 族与 `Content` 族配上继承后，规模变成 **44 个实体型 / 33 个关联型 / 62 条关联引用 / 36 张表**，`CategoryOfContent` 只剩 `ContentCode`+`CategoryCode`。完整的配置写法、对齐通道与前后对比见**范例十二**。所以：**能对齐就配继承**，配不了才退回 TPC（此时用 `Ignore` 去掉子类型上继承来的导航）。

### 值得记住的五件事

1. **问题基本集中在三类**：构造器（第 3~8 行占了六条）、引用属性（第 9~11 行、第 13 行的单向自引用）、以及**元数据里"看不见的成员"**（第 14~16 行的 `object` 属性/主键、重名列）。先把这三类一次性扫全再动手，比逐条试错省一半时间；
2. **`Ignore` 只有两种正当场合**：属性指向接口/结构体、根本绑不出关联型（`Order.Buyer` 的 `IBuyer`、`OrderItem.Sku` 等），和派生只读属性（`FinalPrice`）。`Permission` 曾被错误地归进第一类，实际它和 `District` 同型、手写自关联就通了——**遇到"配不出来"先怀疑自己的写法，再怀疑类型**；
3. **五个包里只有三个有 XML**（`Common` / `Authentication` / `Goods`；`Buying` / `MTO` 没有）。没有 XML 不等于不能判定——主键、构造、属性形态都能从 DLL 元数据读出来，XML 缺的只是"这个类在业务上是什么"的自然语言描述，如实写进报告即可；
4. **"构造器报错"不等于"要用带参构造"**：一半的类型（`DisplayCategory` / `ImageGroup` / `Thirdparty` / `Voice` / `LogisticsCompany` / `MTO.OrderItem`）只要 `HasConstructor(Ctors.Get<T>()).End()` 把那个纯 `protected` 无参构造显式指出来就够了——**先看有没有无参构造，再考虑带参构造**，能少写一半 `Map`，也不会误改主键类型；
5. **`OdmValidator` 绿了只代表"模型内部自洽"**，不代表表结构没问题：`object` 属性会静默消失、联合主键列会与关联端列重名、不配继承会复制关联。这三样它一条都不报，必须自己按第 14~16 行那几条核对，并写进交付报告。

---

---

## 范例十二：能对齐就配继承——`Order` 与 `Content` 两族的实测对照

### 为什么单列一个范例

范例一到十一都是"每个具体类一张表"（TPC）。但外部包里的继承链往往是**真的继承**：`Domain.Buying.Order` 是抽象基类、`Domain.Common.Content` 是内容族的基类，别的包直接按基类引用它们。这类链不配继承，问题不是"多几列"，而是**基类表里永远没有行**——`CategoryOfContent.Content` 指向 `Content` 的 `Code`，而 `Content` 表一行都没有（数据全在 `Advertisement`/`Article`/`Voice` 各自的表里），这条引用等于悬空。

### 两族怎么对齐的（两条通道各中一条）

| 链 | 各级带参构造 | 各级无参构造 | 走的通道 |
|---|---|---|---|
| `Order` / `CargoOrder` / `OfflineServiceOrder` / `OnlineServiceOrder` | 1/1/1/1 参，都是 `(string code)` | 有（`protected internal()` / `protected()`） | **带参构造逐位对齐** |
| `Content` / `Advertisement` / `Article` / `ImageGroup` / `Thirdparty` / `Voice` | **对不齐**（`Content(code,title,ownerId)` 第 3 参是 `long`，`ImageGroup(code,title,imagePaths)` 第 3 参是 `string[]`） | 0/0/0/0/0/0，每级都有 | **无参构造对齐（0 == 0）** |

> 第二条是关键经验：**带参构造对不齐不等于不能配继承**。只要每一级都有无参构造（纯 `protected` 也算，用 `HasConstructor(Ctors.Get<T>()).End()` 显式指定即可），参数个数 0 == 0，对齐检查直接通过。

### 成品配置（节选）

```csharp
// ---- 继承链的根：主键 + 同表 + 判别器 ----
var contentEntityConfiguration = modelBuilder.Entity<Content>();
contentEntityConfiguration.HasKeyAttribute(p => p.Code).HasKeyIsSelfIncreased(false);
contentEntityConfiguration.HasConcreteTypeDiscriminator("ContentType"); //类里没有该属性，Obase 补 obase_gen_ct
contentEntityConfiguration.HasConcreteTypeSign(-1);                     //基类可实例化时也给它一个不冲突的值
contentEntityConfiguration.ToTable("Content");                          //整族同一张表

// ---- 子类：DeriveFrom + 判别值 + 同一张表 + 与父类对齐的构造器 ----
var imageGroupEntityConfiguration = modelBuilder.Entity<ImageGroup>();
imageGroupEntityConfiguration.DeriveFrom<Content>();
imageGroupEntityConfiguration.HasKeyAttribute(p => p.Code).HasKeyIsSelfIncreased(false);
imageGroupEntityConfiguration.HasConcreteTypeSign(3);
imageGroupEntityConfiguration.HasConstructor(Ctors.Get<ImageGroup>()).End(); //0 参，与父类 0 参对齐
imageGroupEntityConfiguration.Attribute(p => p.ImagePaths)
    .UseSerializer<string[]>(new JsonTextSerializer()).HasMaxcharNumber(1000);
imageGroupEntityConfiguration.ToTable("Content");
```

`Order` 族同理，只是构造器换成 1 参：`Ctors.Get<CargoOrder>(typeof(string))` + `.Map(p => p.Code).End()`，`ToTable("Order")`，判别字段 `"OrderType"`、判别值 `-1/1/2/3`。

**子类当关联端必须显式映射**（`CargoOrder` 的 `Packages` / `ReceiverDistrict`）：

```csharp
//不写这两条会报"关联端End1没有映射"+"标识属性Code应有且仅有1个映射,实际有0个"
var cargoOrderPackageAssociation = modelBuilder.Association();
cargoOrderPackageAssociation.AssociationEnd<CargoOrder>().HasMapping("Code", "CargoOrderCode");
cargoOrderPackageAssociation.AssociationEnd<Package>().HasMapping("PackageId", "PackageId");
cargoOrderPackageAssociation.ToTable("Package");

var cargoOrderDistrictAssociation = modelBuilder.Association();
cargoOrderDistrictAssociation.AssociationEnd<CargoOrder>().HasMapping("Code", "Code");
cargoOrderDistrictAssociation.AssociationEnd<District>().HasMapping("Code", "DistrictCode");
cargoOrderDistrictAssociation.ToTable("Order");
```

### 前后对比（同一份配置，只改"配不配继承"）

| 阶段 | 实体型 | 关联型 | 关联引用 | 表 | 说明 |
|---|---|---|---|---|---|
| 全不配继承（TPC） | 44 | 46 | 62 | 44 | `CategoryOfContent` 表被灌进 `AdvertisementCode`/`ArticleCode`/`ImageGroupCode`/`ThirdpartyCode`/`VoiceCode` 五串外键列；`OrderItem` 表被灌进 `OrderCode`/`CargoOrderCode`/`OfflineServiceOrderCode`/`OnlineServiceOrderCode` |
| 只给 `Order` 族配 | 44 | 43 | 62 | 41 | 3 条复制的 `OrderItems` 关联收回 1 条 |
| `Order` + `Content` 都配 | 44 | **33** | 62 | **36** | `CategoryOfContent` 只剩 `ContentCode`+`CategoryCode`；`Content` 表多一列 `obase_gen_ct`（映射字段 `ContentType`） |

两族的映射视图都变成 `实体型X继承自Y,映射表为<同一张表>`，子类仍然保留继承来的关联引用（`Advertisement.Categories` 等），但**它们指向的是同一个关联型**，不再各建一条。

### 配继承的四条代价（必须写进交付报告）

1. **子类独有列进入父表且必须可空**：`Content` 表里 `AttachedFiles`/`ImagePaths`/`Url`/`VoicePath`/`Picture` 全部可为空；插 `Voice` 时 `ImagePaths` 就是 null；
2. **多出一列判别字段**：`ContentType` / `OrderType`，映射类型 `Int32`；
3. **判别值要人工分配且上线后不可复用**：`-1/1/2/3/4/5` 这样的号段一旦写进数据就不能改，改了查不出老数据；
4. **子类当关联端时映射不会自动生成**（见上），每多一个这样的关系就多一段显式配置。

### 什么时候仍然不配

链上只有**一个**具体子类、且基类不是任何引用类型（`Version` → `FileVersion`：2 个类型、1 个子类、`Version` 不被任何属性引用）——配了只是把表名从 `FileVersion` 换成 `Version`，没有混查收益、也没有冗余可收，保持 TPC。

---

---

## 范例十三：两个领域模型一次过——关联型到底要不要改判

### 场景

同一个解决方案里另外两个**A 类**项目（项目自带领域类）：

| 项目 | 自身领域类型 | 直接引用的包（解析版本） | 结果 |
|---|---|---|---|
| 项目甲（团购域） | 9 个（6 实体型 + 3 关联型） | 无 | `IsValid = true`：6 实体型 + 3 关联型、8 条关联、9 条关联引用、6 张表 |
| `MyDomain` | 8 个实体型 | `Domain.Common 1.1.0`、`Domain.Authentication 1.0.6` | `IsValid = true`：14 实体型（8 自有 + 6 外部）、20 条关联、27 条关联引用、14 张表 |

### 一、项目甲：范例八那张"9 个类型全缺构造器"的表，实测一条不差

第一次跑就是 `无法获取TeamBuy.Client的public或protect internal且无参的构造函数`。照范例八"先捞整批、一次配全"的节奏，9 个类型一次配完（`Client` / `Goods` / `TeamBuy` / `TeamBuyGrade` / `Order` / `TeamBuySignup` / `TeamBuyGoods` / `SubscribingItem` / `OrderingGoods`），没有再逐条试错。几个**必须显式**的点都对上了文档：

- `Order` 的主键叫 `Number`（不命中 `id`/`code`）→ 必须 `HasKeyAttribute(p => p.Number)`；
- `TeamBuySignup` 的 `TeamBuyId` / `ClientId` 是只读表达式体属性 → 联合主键 + `HasKeyIsSelfIncreased(false)` + 用 `(int, long)` 构造 `Map` 进去；
- `SubscribingItem` 的 `TeamBuySignup` 端是**联合主键**（`TeamBuyId` + `ClientId`）→ 两个主键都要 `HasMapping`，漏一个立刻报 `标识属性ClientId应有且仅有1个映射,实际有0个`（**第一次跑就踩到**，见下文"实际发生顺序"）；
- `Goods.Photo` 是 `string[]` → `UseSerializer<string[]>` 整段存一列。

### 二、关键纠正：被自家端导航的关联型**不需要**改判实体型

这一轮最值钱的结论。三个关联型**保持原样**，导航照样成立：

| 导航 | 指向的关联型 | 结果 |
|---|---|---|
| `TeamBuyGrade.TeamBuyGoods`（`List<TeamBuyGoods>`） | `TeamBuy.TeamBuyGoods` | 关联引用成立 |
| `TeamBuySignup.SubscribingItems`（`List<SubscribingItem>`） | `TeamBuy.SubscribingItem` | 关联引用成立 |
| `Order.Items`（`List<OrderingGoods>`） | `TeamBuy.OrderingGoods` | 关联引用成立 |

映射视图里就写着"**关联引用Items，对应关联型为TeamBuy.OrderingGoods**"——导航方是关联型自己的一个端时，Obase 允许关联引用直接指向关联型。**"关联型不能被当实体型导航"是错的**；改判实体型（联合主键）只是可选写法，只在"它还要再引用第三个实体型"或"被第三方引用"时才必需。

```csharp
//三个关联型照旧用 Association<T>()，导航自动指向它们，不需要为"能不能导航"改判
var orderingGoodsAssociation = modelBuilder.Association<OrderingGoods>();
var orderEndConfiguration = orderingGoodsAssociation.AssociationEnd(p => p.Order);
orderEndConfiguration.HasMapping("Number", "OrderNo");            //端主键 Number → 列 OrderNo
orderingGoodsAssociation.AssociationEnd(p => p.Goods).HasMapping("GoodsId", "GoodsId");
orderingGoodsAssociation.HasConstructor(Ctors.Get<OrderingGoods>(typeof(long), typeof(long)))
    .Map(p => p.OrderNo)        //只读属性 OrderNo 靠构造参数赋值
    .Map(p => p.GoodsId)
    .End();
orderingGoodsAssociation.ToTable("OrderingGoods");
```

### 三、MyDomain：跨包 + 跨版本，一次配通

项目只用到 6 个外部类型，按引用面逐个展开（不必配完整个包）：

```
ContactPerson、District          ← Domain.Common 1.1.0
Ticket → TicketRole → Role → Permission   ← Domain.Authentication 1.0.6
```

`Ticket` 的 `UserName` / `Password` / `CreatedTime` 都是只读属性 → 用 `(long, string, string, DateTime)` 构造 `Map` 四个；`TicketRole` 的 `TicketId` / `RoleCode` / `RegisteredTime` 全只读 → 三个都 `Map`；`District` / `Permission` 各一条自关联。**第一次校验就是 `IsValid = true`（14 个实体型）**，没有返工。

**注意版本**：这个项目解析到 `Common 1.1.0` / `Authentication 1.0.6`，和 `MyDomain.Infrastructure` 用的 `1.2.x` 不是一套——**不要合并成一个校验工程**，否则 NuGet 会把版本统一成高的那套，等于换了输入。两个项目各自建校验工程后都通过。

### 四、两个项目都踩到的坑：`obase_gen_fk_1`（既有外键属性名不匹配推断规则）

三个地方各多出一列（映射视图里能看见，字段名是推断值而不是领域类的属性名）：

| 关系 | 领域类里的外键属性 | 推断出的列名 | 多出的列 |
|---|---|---|---|
| `EnterpriseContactor` → `ContactPerson` | `ContactorId` | `PersonId` | `obase_gen_fk_1 -> PersonId` |
| `LockingContactor` → `ContactPerson` | `ContactorId` | `PersonId` | `obase_gen_fk_1 -> PersonId` |
| `TeamBuy.Initiator` → `Client` | `InitiatorId` | `ClientId`（类名+主键名） | `obase_gen_fk_1 -> ClientId` |

改成显式关联、把端主键映射到**既有的外键属性名**后，三处的 `obase_gen_fk` 全部归零。**联合主键的端还要把每个主键都映射**（`EnterpriseContactor` 端要 `EnterpriseId` + `ContactorId` 两条），而且其中一个主键列与外键列**同列**（`ContactorId`），这是正常的，不要改名避开。

### 五、实际发生顺序（可按这个节奏复用）

| # | 现象 | 处置 |
|---|---|---|
| 1 | TeamBuy：`无法获取TeamBuy.Client的...无参构造函数` | 一次配全 9 个类型的构造器（范例八的表照抄） |
| 2 | TeamBuy：`关联型SubscribingItem的关联端TeamBuySignup的标识属性ClientId应有且仅有1个映射,实际有0个` | 联合主键的端补第二个 `HasMapping`（复用端对象） |
| 3 | MyDomain：第一次就 `IsValid = true`（14 实体型） | — |
| 4 | 两边映射视图都能过，但模型探针发现 `obase_gen_fk_1` | 三处改显式关联 + 映射到既有外键属性名 |
| 5 | TeamBuy：`关联端End1(端类型EnterpriseContactor)的标识属性ContactorId应有且仅有1个映射` | 联合主键端补第二条 `HasMapping("ContactorId","ContactorId")` |

### 六、可复用的三条

1. **关联型能不能被导航，取决于"谁在导航"**：它自己的端 → 可以（指向关联型本身）；第三方 → 不行（要改判实体型）；
2. **"既有外键属性名 vs 推断列名"必须逐个对**：不一致就显式 `HasMapping`，否则每个关系多一列 `obase_gen_fk_N`，映射视图里看得见、完整性检查不报；
3. **映射视图对关联型有盲区**：6.5.5 之前关联型的简单属性一个都不打印（`OrderingGoods` 的 8 个属性在视图里全隐身）；**6.5.5 起已补上**，但前提是该关联型被某个实体的关联引用导航到——没被导航的关联型整条都不会出现。要精确核对就用模型探针（`new ModelBuilder(null)` + `Build(null)`）。

---

## 范例十四：判反"关联型 ↔ 实体型"也能过校验——靠 `Ignore` 掩盖的丢关系

> **这是本 Skill 里最危险的一类错误**：判反后 `ObaseValidator` 依然返回 `IsValid = True`，但领域关系已经被静默删掉。本范例给出完整对照与**机械化审计手段**。

### 场景（四类结构：关系里套关系）

| 类型 | 引用什么 | 自身携带 | 被谁导航 |
|---|---|---|---|
| 报名类 `Signup` | 主单 `Order` + `Client` **及其主键**；**另外还持有 `List<Item>`（第三个类型）** | 收货人姓名/电话/地址、报名时间等冗余列 | `Order.SignupSet`（它的端）；**`Notice.Signup`（引用方不是它的端）** |
| 明细类 `Item` | `Signup` + `Goods` **及其主键**；**没有**引用第三个类型 | `Amount`、`GoodsName` 等冗余列 | 只被自己的端 `Signup.Items` 导航 |

关键事实：`Signup` **同时**命中两条例外（① 还引用第三个类型 `Item`；② 被 `Notice.Signup` 引用而 `Notice` 不是它的端），所以它必须是**实体型**；`Item` 两条都不命中，所以它是**显式关联型**。

### 一、错误配置（判反）——能建出来，但丢关系

```csharp
//❌ 判反：Signup 当成显式关联型，Item 当成实体型
var su = modelBuilder.Association<Signup>();
su.AssociationEnd(p => p.Order).HasMapping("OrderId", "OrderId");
su.AssociationEnd(p => p.Client).HasMapping("ClientId", "ClientId");
su.ToTable(nameof(Signup));
su.Ignore(p => p.Items);              // ← 为了能建模型，丢掉一条关系

var it = modelBuilder.Entity<Item>();  // ← 判反
it.HasKeyAttribute(p => p.OrderId);
it.HasKeyAttribute(p => p.ClientId);
it.HasKeyAttribute(p => p.GoodsId);
it.HasKeyIsSelfIncreased(false);
it.ToTable(nameof(Item));
it.Ignore(p => p.Signup);             // ← 再丢一条

var n = modelBuilder.Entity<Notice>();
n.Ignore(p => p.Signup);              // ← 再丢一条
```

**不 `Ignore` 时它会怎么报**（这正是例外二的信号）：

```
[ODM]Item的关联引用Signup的左端未能自动推断,请手动配置此关联引用的左端.
[ODM]Item的关联引用Signup的左端无法与关联端的名字相匹配,请检查关联端的名称和左端名称是否一致.
[ODM]Item的关联引用Signup的左端和右端不能相同.
```

**报错文案里的"请手动配置此关联引用的左端"不要照做。** 左端是框架内部字段，配置面没有入口、也不需要设置（`api-reference.md` §8.19 有实测：强转接口硬设只会把模型改坏）——所以"补左端"这条路根本不存在，**正确反应是回到例外判定，不是 `Ignore`**。

### 二、正确配置

```csharp
//✅ Signup = 实体型（联合主键：主单 + 客户）
var su = modelBuilder.Entity<Signup>();
su.HasKeyAttribute(p => p.OrderId);
su.HasKeyAttribute(p => p.ClientId);
su.HasKeyIsSelfIncreased(false);
su.ToTable(nameof(Signup));
su.HasConstructor(Ctors.Get<Signup>(typeof(int), typeof(long)))
    .Map(p => p.OrderId).Map(p => p.ClientId).End();

//主单 ↔ 报名：隐式关联
var a1 = modelBuilder.Association();
var orderEnd = a1.AssociationEnd<Order>();
orderEnd.HasMapping("OrderId", "OrderId");
orderEnd.AssociationReference(p => p.SignupSet);          //Order.SignupSet
var signupEnd = a1.AssociationEnd<Signup>();
signupEnd.HasMapping("OrderId", "OrderId");                //联合主键两端都要映射
signupEnd.HasMapping("ClientId", "ClientId");
signupEnd.AssociationReference(p => p.Order);              //Signup.Order
a1.ToTable(nameof(Signup));

//Item = 显式关联型（报名 × 商品），被 Signup.Items 导航
var a2 = modelBuilder.Association<Item>();
var itemSignupEnd = a2.AssociationEnd(p => p.Signup);
itemSignupEnd.HasMapping("OrderId", "OrderId");
itemSignupEnd.HasMapping("ClientId", "ClientId");
itemSignupEnd.AssociationReference("Items", true);         //Signup.Items
a2.AssociationEnd(p => p.Goods).HasMapping("GoodsId", "GoodsId");
a2.ToTable(nameof(Item));
a2.HasConstructor(Ctors.Get<Item>(typeof(long), typeof(int), typeof(long)))
    .Map(p => p.ClientId).Map(p => p.OrderId).Map(p => p.GoodsId).End();
//Notice.Signup 不再 Ignore，正常推断（FK 复用 OrderId + ClientId）
```

### 三、量化对照（6.5.5 实测）

| 指标 | ✅ 判对 | ❌ 判反 |
|---|---|---|
| `Build()` | 通过 | **同样通过** |
| `IsValid` | True | **True（这就是危险处）** |
| 实体型 | 5 | 5 |
| 关联型 | 4 | **2** |
| **关联引用** | **5** | **2** |
| 静默丢失的关系 | — | `Signup.Items`、`Notice.Signup`、`Signup.Order`/`Signup.Client`（被"关联型化"吞掉） |

全量项目上同样成立：**判反 55 条关联引用 / 判对 59 条**。

### 四、机械化审计：`IgnoreList` 是 public 的

`Ignore` 一条导航 = 删一条关系，而完整性检查不报。**所以必须自己查**。好在 `StructuralTypeConfiguration.IgnoreList` 是 **public 只读属性**（`List<string>`，`Build()` 之后仍可读；6.5.x 就有），配合配置项快照（`builder.CreateConfigurationSnapshot().TypeConfigurations`，**6.6.0 起的公开 API**）可以自动列出"被 `Ignore` 且其类型是已注册结构化类型"的成员——**命中即是导航属性被忽略**：

```csharp
//需 using System.Linq; using Obase.Core.Odm; using Obase.Core.Odm.Builder;
var model = builder.Build(null);
var snapshot = builder.CreateConfigurationSnapshot();   // 公开 API，无需反射（6.6.0 起）
foreach (var cfg in snapshot.TypeConfigurations.Values)
{
    if (cfg.IgnoreList == null) continue;
    foreach (var member in cfg.IgnoreList)
    {
        var pi = cfg.ClrType.GetProperty(member);
        if (pi == null) continue;
        var t = pi.PropertyType;
        if (t.IsGenericType && t.GetGenericArguments().Length == 1) t = t.GetGenericArguments()[0];
        if (model.Types.Any(x => x.ClrType == t))
            Console.WriteLine($"⚠ 导航被 Ignore: {cfg.ClrType.Name}.{member} -> {t.Name}");
    }
}
```

在上面的**判反配置**上跑，精确命中 3 条，全部是真被丢掉的关系：

```
⚠ 导航被 Ignore: Signup.Items     -> Item
⚠ 导航被 Ignore: Item.Signup      -> Signup
⚠ 导航被 Ignore: Notice.Signup    -> Signup
```

在**正确配置**上跑，输出为空。

### 五、结论

1. **`IsValid = True` 是必要条件，不是充分条件**——它只保证"已声明的元素自洽"，不保证"关系没被丢"；
2. **导航属性的 `Ignore` 必须当红旗看**：出现即说明上一层判定（谁该是实体型）判错了；
3. **判反方向永远是"把关系当实体"**，而正确方向是"看到联合主键先怀疑它是关联型"（见 `inference-and-validation.md` §1.2 ⓪）；
4. 交付报告里必须给出**判定依据**（③-bis）与**忽略项清单**（③-ter，逐条写清对象、原因类别、具体理由与影响）。

## 推演检查表

每次推导完，用这十六问自查（**第 1 问就是交付前自检清单里的 A1**，两处必须给出一致结论）：

1. **主键定了吗**——有没有 `Id`/`Code`/`XxxId`？是不是联合主键？要不要自增？（`HasKeyAttribute`、`HasKeyIsSelfIncreased`）
2. **表名定了吗**——实体型的映射表叫什么？默认 `nameof(类型)` 是否可接受？
3. **构造器过了吗**——有可用的无参构造吗？没有的话，带参构造的**参数类型与顺序**是否逐个核对过？每个只读属性都被 `Map` 进去了吗？
4. **每个属性都有归宿吗**——简单属性、复杂类型属性、引用属性各归哪一类？有没有既没有 setter、又没进构造的属性？
5. **引用属性是 `T` / `List<T>` / `T[]` 吗**——不是的话（接口、`IReadOnlyList<T>` 等抽象集合），推断会失败或丢掉关联引用；**数组是受支持的形态，与 `List<T>` 同等对待**，不要因为看到数组就判成"不支持"；
6. **关联表落在哪里**——按「默认表归属」九种组合推断过吗？本表还是对面表？
7. **关联端映射的列名对吗**——主键名是 `Id`/`Code` 时要加类名前缀；外键列优先用领域类里已有的外键属性名；
8. **端类型都注册了吗**——`Entity<T>()` 少一个就是 `XX未在模型中注册.`；
9. **该显式化的隐式关联显式化了吗**——一对多两端都要导航、或要在关系上挂属性时；
10. **继承处理了吗**——能对齐就配（两条通道：带参逐位 / 无参 0==0）：子类 `DeriveFrom<TBase>()` + **与父类同一个 `ToTable`** + 每个有派生类型的类都配判别器与判别值；对不齐才退回 TPC，并在报告里说明复制出来的关联；
11. **自关联都手写了吗**——只要类型引用了它自己（`Parent`/`Children`、`Superior`/`Subordinates`），就必须按范例九的四步手写自关联（一个建造器、两个端各存变量、各 `HasMapping` 一次、各 `AssociationReference` 一次、最后 `ToTable`），**不能依赖推断，哪怕是 `List<T>` / `T[]` 这种看起来能推断的形态**。**只有一个方向的（只有 `Parent`、没有子集合）同样手写，第二个端不绑 `AssociationReference`**。只有指向接口/结构体的引用属性才 `Ignore`，且每一条都要写进交付报告。
12. **有没有 `object` 类型的属性和主键**——`object` 属性**静默丢弃**（不报错、不建列），`object` 主键报 `主键X没有对应属性`。逐个列出来：能换成具体类型的换掉，不能的就在报告里点名"该类型建不出来"。
13. **有没有纯 `protected` 的无参构造**——有就 `HasConstructor(Ctors.Get<T>()).End()` 显式指定，不要改主键类型、也不要被迫改用带参构造。
14. **不配继承时，基类导航被复制了几份**——数一遍"基类导航 × 子类数"，写进报告；表里多出来的外键列要能解释。
15. **外键列名对上了吗**——领域类上已有的外键属性（`ContactorId`、`InitiatorId`）和推断列名（`PersonId`、`ClientId`）一致吗？不一致就用显式 `Association()` + `HasMapping` 指到既有属性，否则会多一列 `obase_gen_fk_N`。
16. **关联类要不要改判实体型**——只有"被第三方引用"和"自身又引用别的实体型"两条理由；**被它自己的端导航不算**（实测可以直接导航关联型）。
