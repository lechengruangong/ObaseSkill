# 构造器与构造参数（完整版）

> 本文件包含 SKILL.md 第 2 步的构造器与构造参数规则：推断能做什么、不能做什么；从注释与参数名推断该绑谁；`HasConstructor` 的三种写法怎么选。写配置前先读 `configuring.md` 与 `hard-constraints.md`。

#### 构造器与构造参数：推断能做什么、不能做什么

**一句话：Obase 只推断"选哪个构造函数"，完全不推断"参数该绑谁"。**

源码 `DefaultTypeAnalyzer.Configurate`（`DefaultTypeAnalyzer.cs:57-104`）的全部推断逻辑就是：从类型里取出所有构造 → **只保留无参的**（`if (constructorInfo.GetParameters().Length > 0) continue;`）→ 按下面的优先级挑一个 → `HasConstructor(constructor, false).End()`。

| 无参构造的可见性 | 结果（实测） |
|---|---|
| `public` / `internal` / `protected internal`（`IsFamilyOrAssembly`）/ `private protected`（`IsFamilyAndAssembly`） | **选它**，`Build()` 通过 |
| **只有纯 `protected`**（`IsFamily`） | 同样是唯一候选，**实测也被选中、通过**（与"推断不认纯 protected"的旧说法不符，见下方说明） |
| **一个无参构造都没有** | `constructor` 保持 `null`，`Build()` 抛 `无法获取XXX的public或protect internal且无参的构造函数,请为其配置构造函数.` |
| **有多个无参构造**（如 `public T()` + `internal T()`） | 循环里**最后一个**命中的胜出；`public` 只是"不继续覆盖"而已，实际取谁**不要依赖**——这种情况本就该显式配 |

> **`Map` / 参数绑定层面没有任何推断**。`DefaultTypeAnalyzer` 从头到尾没看过构造参数的名字、类型或注释，`HasConstructor(constructor, false).End()` 里的 `End()` 只是确认"参数队列已空"（无参构造天然为空）。**带参构造的参数绑定，必须由你一条条 `Map` 出来**，写错了没有推断兜底。

**由此推出写配置时的四条判断口径：**

| 情形 | 推断帮不帮你 | 你要做的 |
|---|---|---|
| 有无参构造、所有属性都有可接受的 setter | **帮**，什么都不用写 | 不写构造器配置 |
| 有无参构造，但有**只读属性**（只有 getter） | **不帮**——推断选中的无参构造没法给只读属性赋值 | 必须改用**带参构造**逐个 `Map`（见下方 §"从注释与参数名推断该绑谁"） |
| 一个无参构造都没有 | **不帮**，直接抛 | 显式 `HasConstructor(Ctors.Get<T>(...)).Map(...).End()` |
| 只有纯 `protected` 无参构造 | 实测能选中 | 一般不用写；一旦报 `无法获取…无参的构造函数`，补 `HasConstructor(Ctors.Get<T>()).End()` |

**显式配置与推断的先后：显式永远赢。** 推断在 `Build()` 里才跑（`ModelBuilder.cs:311`，`ReflectionModeling(_typeAnalyzer)`），而你写的 `HasConstructor(ConstructorInfo)` 早就把 `Constructor` 赋过值了；推断那一步用的是 `HasConstructor(constructor, false)`——`overrided = false` 时"仅当 `Constructor == null` 才赋值"（`StructuralTypeConfiguration.cs:669-684`），所以**不会覆盖你写的构造器**。实测：类里同时有 `Both()` 和 `Both(long id)`，写了 `HasConstructor(Ctors.Get<Both>(typeof(long))).Map(x => x.Id)` → `Build()` 后构造器是**你配的那个**（1 个参数，`id → Id`）。

> 反过来说：**你写了 `HasConstructor`，就等于把推断那一步关掉了**。原来靠无参构造"自动通"的类型，改成带参构造后，**每一个只读属性都得自己 `Map`**，漏一个就报 `{类型}的属性{名}没有设值器,且没有在构造函数中使用.`

#### 从注释与参数名推断该绑谁

推断不给答案，但你**并不需要凭空猜**——构造参数与属性成员的对应关系，绝大多数情况下从代码里就能读出来，按下面的顺序取证据：

| 优先级 | 证据 | 可靠性 | 用法 |
|---|---|---|---|
| **① 构造函数体里的赋值语句** | **最可靠**，直接给出参数→成员的对应 | `public Person(long personId, string name) { PersonId = personId; Name = name; }` → `personId → PersonId`、`name → Name` |
| **② 参数名与属性名同名/同义** | 高 | `long id` → `Id`；`string name` → `Name`。命名不一致时按 ① 对 |
| **③ 参数类型 + 只读属性集合** | 中，用于**校验**而非决定 | 只有 `Id`、`Name` 是只读的，参数又恰好是 `long` + `string` → 位次上应当对齐 |
| **④ XML 注释** `<param>` / `<summary>` | **低——只能作旁证** | 注释常写"标识""名称"，能帮你理解语义，但**不能当作绑定依据**：注释不参与编译，Obase 也从不读它 |

**关键判断：只有"只读属性"才需要 `Map`。** 读写属性有 setter，Obase 会自己赋值（`ObjectType.cs:267-271`：`ValueSetter == null` **且** `GetParameterByElement(属性名) == null` 才报错），把读写属性也 `Map` 进去通常无害但没必要；真正的强制项是**只读属性**——它们没有 setter，只能靠构造参数进来。

**所以推断动作是这三步（按顺序做，不要跳）：**

1. **列出该类型所有只有 getter 的属性**（含表达式体属性、`internal set` 之外的无 setter 属性）；
2. **读构造函数体的赋值**，把每个参数对应到属性；参数个数必须与"要绑的成员数"对得上，对不上就说明这个构造器不适用；
3. **按构造函数参数的顺序**写 `Map`（顺序错了不会报错，只会把值绑错——见下方坑）。

```csharp
// 领域类（注意构造参数名与属性名并不相同）
public class Ticket
{
    public Ticket(long ticketNo, string owner, DateTime issued)
    {
        TicketId = ticketNo;      // ← 证据①：ticketNo → TicketId（不是 TicketNo！）
        UserName = owner;         // ← owner → UserName
        CreatedTime = issued;
    }
    public long TicketId { get; }        // 只读，必须 Map
    public string UserName { get; }      // 只读，必须 Map
    public DateTime CreatedTime { get; } // 只读，必须 Map
    public string Memo { get; set; }     // 读写，有 setter，不用 Map
}

// 配置：按构造参数顺序写，绑到证据①给出的成员
cfg.HasConstructor(Ctors.Get<Ticket>(typeof(long), typeof(string), typeof(DateTime)))
    .Map(p => p.TicketId)      // 第 1 个参数 ticketNo
    .Map(p => p.UserName)      // 第 2 个参数 owner
    .Map(p => p.CreatedTime)   // 第 3 个参数 issued
    .End();
```

**三个必须避开的坑（都实测过）：**

> **坑 1：`MapDefault()` 按"参数名"找元素，参数名与属性名不一致时直接失效。**
> `MapDefault` 内部就是 `SetParameter(para.Name, para.Name, ...)`（`ParameterConfiguration.cs:130`），拿**参数名**当元素名。领域类里参数名改成 `key` / `label`（属性叫 `Id` / `Name`）这种写法非常常见，此时 `MapDefault()` 记下的是 `key → key`，而模型里没有叫 `key` 的元素，于是**一条都没绑上**。实测报三条完整性错误：
> ```
> [ODM]VInfer.Renamed的属性Id没有设值器,且没有在构造函数中使用.
> [ODM]VInfer.Renamed的属性Name没有设值器,且没有在构造函数中使用.
> [ODM]实体Renamed的键属性Id没有设值器,且没有在构造函数中使用.
> ```
> **结论：不要用 `MapDefault()`**，一律写 `Map(p => p.属性名)`——它同时消除了"参数名撞上导航属性名 → 静默绑到关联引用 → 裸 NRE"的风险（见上一条）。

> **坑 2：`Map` 的顺序错了不报错。** `Map` 是按队列出队（`ParameterConfiguration.cs:41-46`），只认**调用顺序**，不认你写的成员对不对。`Map(p => p.UserName).Map(p => p.TicketId)` 不会报错，但会把 `ticketNo` 塞进 `UserName`、把 `owner` 塞进 `TicketId`——类型不同时可能在运行期才炸，类型相同时**完全静默**。

> **坑 3：参数个数与 `Map` 次数必须严格相等。** 少一个 → `End()` 抛 `还有参数没有配置，不能返回.`（这条可读）；多写一个 → **静默忽略**（`if (_constructorParameters.Count > 0)` 为假时什么都不做），等于你以为绑了、其实没绑。

**最后一道保险**：`Map` 里的成员必须是**本类型上作为属性落库的成员**（主键、标量、只读标量）。**关联引用、关联端绝不能进 `Map`**——详见 `configuring.md`「三个必查项 → `Map` 的成员限定」。

#### 补充：`HasConstructor` 的三种写法怎么选

| 写法 | 什么时候用 |
|---|---|
| **`HasConstructor(Ctors.Get<T>(typeof(...)))`** | **默认，一律优先**。用类内已有的那个真构造函数，签名由类本身保证 |
| `HasConstructor(Ctors.Get<T>())` + `.End()` | 只有纯 `protected` 无参构造、且推断没选中时。0 个参数，不用 `Map` |
| 委托重载（`Func<T>`、`IInstanceConstructor`、泛型 `<T1,T2>`…） | **不推荐**，见下方「为什么优先用 `ConstructorInfo` 重载」 |

推断**只认无参构造**。领域类若采用"私有字段 + 仅用于重建的带参构造"这种写法，就会一个无参构造都没有，此时**每个这样的类型都要显式指定构造器**。这个写法在真实项目里往往是**整批**出现的：实测有一份领域模型里，9 个结构化类型**无一例外**全部命中（实体型、关联型都有），第一次校验就是 `无法获取Xxx.Client的public或protect internal且无参的构造函数,请为其配置构造函数.`，补完一个还会接着报下一个。所以**不要一个一个试**：写配置之前先把这批类型列出来，一次性全部补上（见下一条；完整案例见 `worked-examples.md` 范例八）。

```csharp
// 类里只有 protected internal Student(long studentNo)，推断找不到无参构造 → 直接抛
// "无法获取XXX的public或protect internal且无参的构造函数,请为其配置构造函数."
// 写法：用 ConstructorInfo 取出类内已有的那个构造，再逐个 Map
var studentEntityConfiguration = modelBuilder.Entity<Student>();
studentEntityConfiguration.HasKeyAttribute(p => p.StudentNo);
studentEntityConfiguration.ToTable("Student");
studentEntityConfiguration
    .HasConstructor(Ctors.Get<Student>(typeof(long)))          // 非 public 构造靠 Ctors 里的 NonPublic 标志取到
    .Map(p => p.StudentNo)                                     // 逐个参数绑定到成员
    .End();                                                    // 参数没配完就 End() 会抛

// 只有纯 protected 无参构造的类型：显式指定那个无参构造即可，不用 Map
var displayCategoryEntityConfiguration = modelBuilder.Entity<DisplayCategory>();
displayCategoryEntityConfiguration.HasKeyAttribute(p => p.Id).HasKeyIsSelfIncreased(true);
displayCategoryEntityConfiguration.HasConstructor(Ctors.Get<DisplayCategory>()).End();
displayCategoryEntityConfiguration.ToTable(nameof(DisplayCategory));
```

注意 `GetConstructor` **不带 `BindingFlags.NonPublic` 会取回 `null`**，而传 `null` 进去报的是另一条 `传入的XXX构造函数为空.`——两条报错常常前后脚出现。`Ctors.Get<T>()` 已经把两个标志都带齐了，所以配置里**不要手写 `GetConstructor(BindingFlags...)`**。带完整推演过程的例子见 `references/worked-examples.md` 范例五。

**类型多的时候，把"取构造函数"收成一个私有小工具**，不要让每个类型各写一遍 `GetConstructor(BindingFlags...)`：几十行重复的标志和 `typeof` 数组是白送的错字来源，而错了的后果是 `传入的XXX构造函数为空.` 这种不指向真正原因的报错。下面这个写法在同一份配置里给 9 个类型取构造器、实测通过：

```csharp
//文件末尾，与配置静态类同级
/// <summary>取构造函数的小工具：类型多时把 BindingFlags 收在一处</summary>
internal static class Ctors
{
    /// <summary>按参数类型取实例构造函数（含非 public）</summary>
    public static ConstructorInfo Get<TStructural>(params Type[] parameterTypes)
    {
        return typeof(TStructural).GetConstructor(
            BindingFlags.Instance | BindingFlags.Public | BindingFlags.NonPublic,
            null, parameterTypes, null);
    }
}

//用法：参数类型表照构造函数原样写，Map 的顺序与参数顺序一致
clientEntityConfiguration.HasConstructor(Ctors.Get<Client>(typeof(long)))
    .Map(p => p.ClientId)
    .End();
gradeEntityConfiguration.HasConstructor(
        Ctors.Get<Grade>(typeof(int), typeof(int), typeof(DateTime)))
    .Map(p => p.GradeId)        //第 1 个参数 gradeId
    .Map(p => p.Threshold)      //第 2 个参数 threshold
    .Map(p => p.CreatedTime)    //第 3 个参数 createdTime
    .End();
```

> 工具里**两个标志都要带**：静态类里的域类型常有 `public` 带参构造（如 `public Client(string name, string phoneNumber)`），只带 `NonPublic` 虽然本例够用，但换个类型就会取回 `null`。取回 `null` 时先怀疑"标志/参数类型表写错了"，不要先去怀疑类型本身。

**为什么优先用 `ConstructorInfo` 重载（其余重载不推荐）**：

| 重载 | 性质 | 为什么不用 |
|---|---|---|
| **`HasConstructor(ConstructorInfo)`** | **推荐，默认写法** | 用的是类内**已经存在、已经测过**的那个构造函数，签名（参数个数/类型/顺序）由类本身保证；写错时立刻报 `传入的XXX构造函数为空.`，可定位 |
| `HasConstructor(Func<TStructural>)` | 不推荐 | 等于在配置里**另造一条构造路径**：绕开类内构造函数，`new` 出来的实例可能漏掉类内构造里的不变量校验与初始化；同样会"覆盖"而不是叠加，配错了不报错、只是行为悄悄变了（`MemberwiseClone` 式的空对象尤其容易掩盖问题） |
| `HasConstructor(IInstanceConstructor)` | 不推荐 | 要把参数解析、赋值逻辑**整段自己实现**，等于把 Obase 的构造参数管道（`Map` 队列、`End()` 校验、继承链参数对齐检查）全部绕过；一旦类型后续加属性，这里不会有任何提示 |
| `HasConstructor<T>` / `<T1,T2>` / `<T1,T2,T3>` / `<T1,T2,T3,T4>` | 不推荐 | 只是 `ConstructorInfo` 版的便利封装，但**只能指定参数类型、看不到真正选中的构造函数**；类型上有多个同参数个数的重载时容易选错，出错时报的还是同一条 `传入的XXX构造函数为空.`，反而难查。直接用 `Ctors.Get<T>(...)` 更透明 |

一句话：**能取到 `ConstructorInfo` 就用 `ConstructorInfo`；取不到才说明这个构造器根本配不出来，去查类型本身，而不是换成委托版糊过去。**

**② 关联端类型必须已注册。** 关联型上每一个 `AssociationEnd` 的端实体型、每条隐式关联的端，都必须在模型里注册过（`Entity<T>()` / `Association<T>()` / `Complex<T>()`）。少一个就是 `XX未在模型中注册.`。

**注册方式：逐个注册需要的类型，不要批量注册。** 判定出哪些类型要进模型，就逐个写 `Entity<T>()` / `Association<T>()` / `Complex<T>()`——每个类型的归属、主键、映射都在眼皮底下确定下来，不会因为"某个类型被整批捞进来"而多出意外的类型或关系。要进模型的类型是判定得出的结论，**结论有几个就写几个**，这本身就是一次自检。

这条在**领域类引用了外部包类型**时最容易踩：那些类型往往被顺手 `Ignore` 掉，但只要它出现在某个关联端上，就必须注册成实体型。判断口径很简单——**先问"它是不是某个关联端"，是就注册；只有"既不独立成表、也不当端"的类型才 `Ignore`**。
