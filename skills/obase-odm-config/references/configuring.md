# 第 2 步：只配需要配的（基础配置完整版）

> 本文件包含 `SKILL.md` 第 2 步的基础配方、分段配置与验证、关联引用概念、三个必查项（构造器 / 关联端注册 / 自关联）。**写配置前先读本文件与 `hard-constraints.md`**；构造器细节见 `constructors.md`，配置顺序与前置决策见 `ordering-and-decisions.md`，方法签名见 `api-reference.md`。

### 第 2 步：只配需要配的

> **写配置前先定两件事：顺序、分段。**
> ① **顺序**——有两类配置**必须在它的依赖项之后**写，写反了 `Build()` 直接抛异常（其中一条是**裸 `NullReferenceException`**，完全不点名）。规则见 `ordering-and-decisions.md`「配置顺序：两类必须先行的依赖」——**尤其是拆分到多个静态类时，调用顺序就是在决定注册顺序**。
> ② **分段**——类型超过约 10 个、或引用了多个包时，**不要一次配完再验证**：Obase 的建造期错误是"抛第一个就停"，全量验证等于串行往返。按依赖方向分层、逐层验证，错误范围会小得多。见本节「分段配置与验证：先底层、后上层」。

对每个类型自上而下检查：符合推断就不写，不符合才写。基础配方（三类各自的必备配置）：

```csharp
// 实体型 —— 必备：注册、主键、自增、映射表
var userEntityConfiguration = modelBuilder.Entity<User>();
userEntityConfiguration.HasKeyAttribute(p => p.Id).HasKeyIsSelfIncreased(true);
userEntityConfiguration.ToTable("User");

// 显式关联型 —— 必备：注册、每个关联端及其主键映射、映射表
var userRoleConfiguration = modelBuilder.Association<UserRole>();
userRoleConfiguration.AssociationEnd(p => p.User).HasMapping("Id", "UserId");
userRoleConfiguration.AssociationEnd(p => p.Role).HasMapping("Code", "RoleCode");
userRoleConfiguration.ToTable("UserRole");
// 要把 User.Roles / Role.Users 绑成关联引用时，必须回到【端】上配，且端要先存变量
// var roleEnd = userRoleConfiguration.AssociationEnd(p => p.Role);
// roleEnd.HasMapping("Code", "RoleCode");
// roleEnd.AssociationReference(r => r.Users);          // HasMapping 返回值是基类，不能链式接

// 隐式关联 —— 必备：新建建造器、两个关联端及其主键映射、映射表
var userRoleAssociation = modelBuilder.Association();
userRoleAssociation.AssociationEnd<User>().HasMapping("Id", "UserId");
userRoleAssociation.AssociationEnd<Role>().HasMapping("Code", "RoleCode");
userRoleAssociation.ToTable("UserRole");
```

普通属性（Obase 基元类型）和普通关联引用**默认不用写**——除非要配精度、最大长度、可空、延迟加载、序列化等。

#### 分段配置与验证：先底层、后上层（类型多 / 包多时必用）

**什么时候用**：要配的类型**超过约 10 个**、或**引用了不止一个领域包**、或类型之间有**明显的依赖层次**（基础类型 → 业务主体 → 关系型）。类型只有三五个、彼此独立时，一次配完再验证更省事。

**为什么分段更高效——因为 Obase 的报错大多是"抛第一个就停"：**

| 报错类型 | 一次能看到几个错误 |
|---|---|
| 建造期 `ArgumentException`（构造器缺失、注册缺失、顺序错误、关联引用推断失败…） | **只有 1 个**。`Build()` 直接 `throw`，后面的错误根本没机会暴露 |
| 完整性检查 `IntegrityCheckFailException` | 多个（按类型汇总在 `ErrorMessageDictionary`），**但前提是能走到这一步**——建造期异常会把它挡在前面 |

所以**全量配完再验证，等于串行往返**：跑一次 → 看到 1 个错误 → 改 → 再跑 → 又看到 1 个。类型越多、往返次数越多，而且每次都要在**整个模型**范围内找是哪个类型的问题。**分段之后，每段的类型少、依赖闭合，错误范围被压到很小一块。**

**分层原则（就一条）：每一段的类型，它引用的所有类型必须已经在更早的段里。**

这就是"先配较底层、较独立的类型"的精确含义——按**依赖方向**拓扑分层，而不是按业务重要性或字母序：

| 层 | 装什么 | 为什么先配 |
|---|---|---|
| **第 1 层：零依赖类型** | 不被任何类型引用、自己也不引用别的实体型（纯基础数据，如 `Country` / `Currency` / `Category`） | 谁都不等它们，**可以立刻验证**，且它们的错误与后面的段完全无关 |
| **第 2 层：只引用第 1 层的类型** | 依赖基础数据的主体（如 `Client` / `Goods`） | 引用对象已就位，隐式关联能正常推断 |
| **第 3 层：引用前两层的类型** | 业务单据（如 `Order` / 各类业务主单） | 同上 |
| **第 4 层：关系型与继承链** | 显式关联型、隐式关联、继承链（**父类必须在其子类之前**） | 依赖最重，放最后；继承链本身还要内部排序 |

> **判据（机械可查）**：画出"谁引用谁"的箭头，**入度为 0 的先配**（没人指向它 = 它不被引用），然后把已配的节点删掉、重复。这就是拓扑排序，不需要凭感觉。
>
> **包的顺序天然就是层次**：被依赖的包在下层。`Common` 这类零依赖包永远第一个配，这与 `output-conventions.md`「输出约定 · 拆分方式一」里"按包引用链的方向排"是同一件事。

**分段验证怎么做（实操）**：配合「拆分方式」把每层写成独立静态类，然后**入口里逐步放开**：

```csharp
public static void Configure(ModelBuilder modelBuilder)
{
    // 第 1 阶段：先只放开第 1 层，跑一次验证
    CommonOdmConfiguration.Configure(modelBuilder);       // 零依赖类型

    // 验证通过后，取消下一行注释，再跑一次
    // MemberOdmConfiguration.Configure(modelBuilder);    // 依赖 Common
    // GoodsOdmConfiguration.Configure(modelBuilder);
    // OrderOdmConfiguration.Configure(modelBuilder);     // 依赖以上全部
}
```

每放开一层就跑一次 `Build()` / `OdmValidator`，**错误立刻收敛到刚放开的那一层**。

> ⚠ **三条纪律，否则分段会骗你：**
>
> 1. **注释掉的段必须记得恢复**。交付前**必须**在全部放开的状态下再跑一次完整验证——**分段验证通过 ≠ 全量通过**。把"已全量验证"写进交付报告。
> 2. **不能为了"让这一段先过"而删配置或 `Ignore` 类型**。分段只调整**调用顺序**，不改配置内容；靠 `Ignore` 让某段通过，等于把问题藏到后面。
> 3. **段内仍要遵守 `ordering-and-decisions.md`「配置顺序」两条硬依赖**（隐式关联的端先注册、继承父类先配）。分段是"层与层之间"的切分，**不解除层内的顺序约束**。

**分段验证抓不到的错误，要另外处理**：有些错误是**系统性的**，散在各段里逐个撞见会非常低效——典型是"整批类型都缺合格构造器"（实测一个项目里 9 个类型全中，补一个才报下一个）。这类**先一次性列全、一次配全**（见 `constructors.md`「构造器与构造参数」），**不要靠分段验证去逐个发现**。两者的分工：

| 错误性质 | 怎么处理 |
|---|---|
| **系统性**（某条规则整批不满足：构造器缺失、`object` 属性、只读属性…） | 配之前**扫一遍全模型**，一次列全、一次补齐 |
| **结构性**（依赖缺失、注册顺序、关联端映射、继承对齐…） | **分段验证**，按层推进，错误逐层收敛 |

#### 关联引用：概念一句话（**配置一律从关联端发起**）

> **实体型对关联型的引用（无论显式还是隐式）就是「关联引用」。** 模型上它挂在**实体型**上（`AssociationReference` 内部记着关联型 + 左端名 + 右端名，**左右端由框架自动填，配置时不用管**），但**配置入口不在实体型配置项上，而在关联端配置项上**——`EntityTypeConfiguration<T>` 上根本没有公开的 `AssociationReference` 方法（反射实测）。
>
> | 关联型 | 怎么建 | 从哪个端配 | `AssociationEnd` 的泛型实参 |
> |---|---|---|---|
> | 显式 | `modelBuilder.Association<TAssociation>()` | `end.AssociationReference(表达式)`，表达式指向**实体型自己**的导航属性；也可 `end.AssociationReference("属性名", isMultiple)` | **端实体类型**（`AssociationEnd(p => p.Product)`，`Product` 是实体型） |
> | 隐式 | `modelBuilder.Association()` | `end.AssociationReference<关联型>("属性名", isMultiple)` | **端实体类型**（`AssociationEnd<Category>()`） |
>
> 两条铁律：**① `AssociationEnd` 的泛型永远是"端实体型"，不是关联型**；② **`HasMapping(...)` 的返回值是基类，不能链式接 `AssociationReference`**（报 `CS1061`），必须 `var end = ...AssociationEnd(...)` 后单独一行绑。
>
> **左右端不用你管。** 关联引用内部有「左端名 / 右端名」两个字段，作用是把它和关联型上的端对上号——**这是框架内部机制，配置时不暴露、也不需要设置**：`AssociationReference(...)` 会自动把左端设为本端名、右端按端数与多重性推断。`HasLeftEnd` / `HasRightEnd` 在公共类上是 `internal` + 显式接口实现（那些 `I*Configurator` 接口是**建模管道**用的），链式调用编译不过；**强转接口硬设只会把模型改坏**（6.5.5 实测：左端设错名直接报错，右端设错名连报错都没有）。所以看到报错里出现"左端/右端"，**不要去找设置入口**，修复方向是关联端、关联型、实体化判定。详见 `references/api-reference.md` §8.19。
>
> 由此推出三条**不要再犯的误判**：
> - "实体引用显式关联型是配不了的 / 隐式关联承载不了关联型元素" → **错**。单条引用由推断直接成立，元素就是那个关联型；隐式关联承载实体型元素、显式关联承载关联型元素，各归其位。
> - "第 2 条指向同一关联型报错，所以这两条整体 `Ignore`" → **错**。只有第 2 条起推断不出来，从端上补绑即可，导航能保住。
> - "关联引用可以在实体型配置上写 `EntityTypeConfiguration.AssociationReference(...)`" → **编译不过**，没有这个 API。
>
> 完整概念、源码行号与实测见 `references/inference-and-validation.md` §6.1。

#### 三个必查项：构造器 / 关联端有没有被注册 / 自关联

这三项**不在"符合推断就不用写"的范围里**，动手写配置时就要逐个过一遍，否则会在 `Build()` 阶段直接抛异常（不是完整性检查，没有可读的汇总，只有一条 `ArgumentException`）。

**① 构造器：要看的不是"有没有无参构造"这一件事，而是下面两条。**

> **配置构造器一律优先用 `HasConstructor(ConstructorInfo)`。** 本 Skill 里所有构造器配置都写成
> `cfg.HasConstructor(Ctors.Get<T>(...)).Map(...).End()`（用反射取类内**已经存在**的那个构造函数）。
> **`HasConstructor(Func<TStructural>)`、`HasConstructor(IInstanceConstructor)` 以及 `HasConstructor<T>`
> 系列委托重载都属于"不推荐使用"，不要写进交付配置**，理由见 `constructors.md`「为什么优先用 `ConstructorInfo` 重载」。

| 条件 | 不满足时会怎样 |
|---|---|
| **a. 有一个可用的构造函数**：任何**无参**构造即可（`public`/`internal`/`protected internal`/`private protected`，纯 `protected` 实测也能被推断选中）；一个无参构造都没有就必须显式配 | `Build()` 阶段直接抛 `无法获取XXX的public或protect internal且无参的构造函数,请为其配置构造函数.` |
| **b. 每个属性都能被赋上值**：属性要么有**被接受的 setter**，要么被 `Map` 成构造参数 | 完整性检查报 `{类型}的属性{名}没有设值器,且没有在构造函数中使用.` |

> 这两条的**推断机制与证据口径**（为什么只认无参构造、手写配置如何压过推断、怎么从构造参数名和构造函数体推断该绑谁）见 `constructors.md`「构造器与构造参数：推断能做什么、不能做什么」。

**b 这一条最容易被漏掉**：某个类型明明有 `public Xxx()`，看起来 a 已经满足，但它的若干属性是**只读属性**（只有 getter，没有 setter）——这时 b 不满足，必须改用**带参构造**把这些属性 `Map` 进去。所以"有无参构造"**不等于**"构造器这一项过了"。

**被接受的 setter**（源码 `DefaultTypeMemberAnalyzer.Configurate` 的判据；它看的是**元数据可见性**，不是"调用方能不能访问"）：

| setter 可见性 | 算不算"有设值器" |
|---|---|
| `public` / `internal`（`IsAssembly`）/ `protected internal`（`IsFamilyOrAssembly`）/ `private protected`（`IsFamilyAndAssembly`） | **算** |
| 纯 `protected`（`IsFamily`）/ `private` | **不算** |
| 没有 setter（只读自动属性、表达式体属性） | **不算** |

> 外部包类型上大量属性是 `internal set` / `protected internal set`——这些都**算**有设值器，不要因为它们从外部程序集访问不到就误判成只读。

> **纯 `protected` 的无参构造：显式钉住它最稳。** 上表说明纯 `protected`（`IsFamily`）在可见性判断里不算"合格构造器"；但推断的实际实现会**先暂存首个无参构造再筛选**，纯 `protected` 恰好不会被后续候选替换，所以实测**不写配置也能通过**。这属于实现细节，**不要依赖**——稳妥做法仍是**一行显式指定**：`cfg.HasConstructor(Ctors.Get<T>()).End()`（0 个参数，不需要任何 `Map`），实测 `DisplayCategory`、`ImageGroup`、`Thirdparty`、`Voice` 都是这么配的。**不要**因此去改用带参构造、更**不要把主键类型改掉**（worked-examples 旧版范例十一第 5 条建议"把主键 Id 从 long 改 string"，这是错的，会静默改掉数据库主键类型）。

**`Map` 的用法要点**（源码 `ParameterConfiguration.Map`，配合 `HasConstructor(ConstructorInfo)` 使用）：

- `Map` 每次**从构造参数队列里取出下一个参数**再绑定到指定成员，所以**调用顺序必须与构造函数参数的顺序一致**；
- 绑定的成员**不限于主键**——凡是只读的、或需要在构造时赋值的**本类型成员**都要 `Map`；
- 参数**没配完就 `End()`** 会抛 `还有参数没有配置，不能返回.`；反过来多写几个 `Map` 会被**静默忽略**，不会给你任何提示。

> **⚠ `Map` 的成员限定：只能绑定「当前类型自己的成员」，绝不能绑到关联引用 / 关联端上。**
>
> **这是框架的确定性限制，不是待修缺陷。** 绑到关联引用/关联端上**永远不成立**；6.5.5 起**在 `Map` 调用当场**就抛 `ArgumentException`，点明错在哪个参数、哪个成员。**限制本身不变。**
>
> `Map` 只记下"参数名 → 成员名"这对字符串（`ParameterConfiguration.cs:93` 调 `InstanceConstructor.SetParameter(para.Name, memberExpression.Member.Name, ...)`）。
>
> **6.5.5 起：`Map` 阶段就会拦下误绑**（`ParameterConfiguration.EnsureBindableElement` 新增校验），三个重载**全部**被拦，实测文案一致（只有 `Parameter` 名不同，可据此看出是从哪个重载进来的）：
>
> ```
> 类型Person的构造函数参数name不能绑定到HomeCountry：该属性的类型Country是已注册的结构化类型
> （实体型或关联型），属于导航或关联，不是可落库的简单属性。
> 关系请改用AssociationEnd + HasMapping + AssociationReference配置。
> ```
>
> | 重载 | 实测 `Parameter` 名 |
> |---|---|
> | `Map(p => p.HomeCountry)` | `(Parameter 'elementExp')` |
> | `Map("HomeCountry")` | `(Parameter 'elementName')` |
> | `MapDefault()`（参数名恰好等于导航属性名） | `(Parameter 'parameterName')` |
>
> | 误绑到 | 后果 | 为什么 |
> |---|---|---|
> | **关联引用**（如 `p => p.HomeCountry`） | **6.5.5 起 `Map` 当场抛 `ArgumentException`**（文案见上）；**6.5.5 之前则配置期静默、到 `Build()` 才抛裸 `NullReferenceException`**。**两版本下都不能这么配** | 构造参数在重建对象时是"从存储取值再赋给元素"；关联引用是导航元素，不承载构造函数需要的标量值 |
> | **关联端**（显式关联型上如 `p => p.Product`） | `IntegrityCheckFailException`：`[ODM]{类型}的关联端{端名}没有设值器.`——6.5.5 起该消息会**追加提示**：`（注意：该元素被配置为构造函数参数{参数名}，请检查HasConstructor(...).Map(...)是否误绑了关联端；关系应通过AssociationEnd + HasMapping配置）` | 构造函数参数不等同于"为关联端配设值器"；端要另走 `HasMapping` / 端配置 |
> | **同名但属于父类/其他类型的成员** | 绑定记录指向不存在的元素名，后续 `无法获取到{名}的类型元素.`；6.5.5 起 `Parameter.GetType()` 改为抛 `构造函数参数{参数名}绑定的元素"{元素名}"不存在于类型{类型名}中，请检查Map配置的成员名是否正确。` | `Map` 按**成员名**落库，不与"本类型声明"核对 |
>
> **拦截是"尽力而为"的，别指望它替你兜底**：`EnsureBindableElement` 执行时元素配置项**未必都已建好**，判不出来就放行、交给建模阶段的其它检查（源码注释原文即"本校验尽力而为"）。所以**写法上仍必须自觉只绑标量成员**，不要靠试探报错来学规则。
>
> **该绑什么**：只绑**本类型上会作为一个属性（Obase 基元类型 / 复杂类型）落库的成员**——主键、普通标量、只读的标量属性。**关联型/实体型类型的属性（导航）一律不要进 `Map`**：关系通过关联端（`AssociationEnd` + `HasMapping`）与关联引用去配，不是通过构造参数。
>
> **正确与错误一眼对照**：
>
> ```csharp
> // ✅ 只绑本类型的标量成员（只读属性靠构造参数赋值）
> cfg.HasConstructor(Ctors.Get<Person>(typeof(long), typeof(string)))
>    .Map(p => p.PersonId)     // 主键（标量）
>    .Map(p => p.Name)         // 普通标量
>    .End();                   // Country HomeCountry 这类导航不要出现在 Map 里
>
> // ❌ 把参数绑到关联引用上：6.5.5 起在 .Map(...) 这一行当场抛 ArgumentException
> cfg.HasConstructor(Ctors.Get<Person>(typeof(long), typeof(string)))
>    .Map(p => p.PersonId)
>    .Map(p => p.HomeCountry)  // ← 错：HomeCountry 是关联引用
>    .End();
> ```
>
> **写配置时的自检动作**：逐个看 `Map(...)` 里的成员，若它的类型是**已注册的实体型 / 显式关联型 / 关联型**（即它本身在模型里是 `AssociationReference` 或 `AssociationEnd` 元素），就删掉这个 `Map`、改为在关联端上配关系。判据很直接：**该成员在映射视图里应是"属性（简单属性）"而不是"关联引用/关联端"。**
>
> **显式关联型上也一样**：构造参数只绑关联型**自己的标量属性**（如 `ProductCategory.Amount`），两个端（`Product`/`Category`）通过 `AssociationEnd(...).HasMapping(...)` 配。实测：`HasConstructor(Ctors.Get<ProductCategory>(typeof(decimal))).Map(p => p.Amount).End()` + 两端 `HasMapping` → `Build()` 通过；若把 `Product`/`Category` 也塞进 `Map`，6.5.5 起在 `Map` 当场被拦（同一条结构化类型提示）。
>
> **能绑与不该绑：一个必须区分开的差别。**
>
> 源码里关联引用**确实**存在"从构造参数注入"的通道（`ReferringType.cs:112` `GetParameterByElement(referenceElement.Name)`，`RefArgGetter` 对 `ReferenceElement` 走 `refValueGetter`）。也就是说框架内部允许"关联引用名 = 构造参数名"的对象重建。**但这不等于手工配置就该往关联引用上 `Map`**：
>
> - **本 Skill 的规则：手工 `Map` 只绑标量/复杂类型成员**，关系一律走 `AssociationEnd` + `HasMapping` + 关联引用。这条规则的好处是**配置意图清晰、不依赖框架内部的重建顺序**，而且误绑时能立刻定位。
> - **不要用 `MapDefault()` 或 `Map("同名")` 去"碰巧"命中关联引用**：`MapDefault` 直接拿参数名当元素名（`ParameterConfiguration.cs:130`），一旦构造参数名恰好撞上导航属性名，6.5.5 之前会静默绑到关联引用、**6.5.5 则当场抛错**（`Parameter 'parameterName'`）。**两个版本都不该这么做**。
> - 只有当某个类型**必须**在构造时注入关联对象、且你已经实测通过时，才允许这么做，并在交付报告里写明这一处（属于非常规写法）。
>
> > 📌 **版本差异一句话**：这三类误绑里，"绑关联引用"在 **6.5.5 之前是配置期静默 → `Build()` 抛裸 `NullReferenceException`**，**6.5.5 起改为 `Map` 当场抛可读 `ArgumentException`**。**限制与结论完全不变，只是报错提前且可读**——所以**配置写法无需任何改动**：6.5.5 之前的正确写法，在 6.5.5 上同样正确；反过来，6.5.5 之前侥幸"能过"的误绑，在 6.5.5 上会被当场拦下。
