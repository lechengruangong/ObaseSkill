# Obase 配置建造器 API 速查（.NET）

**适用版本：Obase 6.5+**。签名与默认值以源码 `Src/Obase/Obase.Core/Odm/Builder/` 为准；与官方文档的核对结果集中在 §9。

> 溯源约定：正文里的 `Xxx.cs:12-34` 指 Obase 源码仓库
> [Obase4DotNet](https://github.com/lechengruangong/Obase4DotNet) 中该文件的行号，按标签
> `https://github.com/lechengruangong/Obase4DotNet/tags` 取；`Src/Obase/` 下按项目名分目录
> （如 `Src/Obase/Obase.Core/Odm/Builder/`）。

## 0. 从哪开始

唯一入口是上下文配置提供器的重写方法：

```csharp
protected abstract void CreateModel(ModelBuilder modelBuilder);   // ContextConfigProvider.cs:133
```

上下文被首次使用时，`ContextConfigProvider.CreateModel()`（internal）会 `new ModelBuilder(ObjectContext)` → 加载注解/逻辑删除/多租户等扩展构件 → 调用你的 `CreateModel(modelBuilder)` → 执行 `modelBuilder.Build(new StorageStructMappingExecutor(...))`。所以 `ModelBuilder` 是**整个配置的发起点**，一切配置方法都从它或它返回的配置对象引出（ContextConfigProvider.cs:96-127）。

> **`Build()` 的重复调用（6.5.5 起）**：首次调用执行建模并**缓存结果**，之后再次调用**直接返回同一个模型实例**（实测两次 `Build(null)` 得到 `ReferenceEquals == true`）。旧版本的注释是"此方法仅会被调用一次"、语义上不可重复调用。**这不改变配置写法**——仍然只 `Build` 一次；只是如果你在 6.5.5 上误调两次，不会像旧版本那样出问题。

### 0.1 注册与忽略

**类型一律逐个注册**：判定出哪些类型要进模型，就逐个写 `Entity<T>()` / `Association<T>()` / `Complex<T>()`（见 §1）。逐个注册时每个类型的归属、主键、映射都在配置里明确写出，本身就是一道自检。

| 方法 | 返回值 | 作用 | 语义要点 | 何时需要显式配置 |
|---|---|---|---|---|
| `Ignore<T>()` | `ModelBuilder` | 把 `T` 加入忽略列表 | **同时**把该类型从配置项字典里移除（`TypeConfigs.Remove`）：已注册的类型会被移除（ModelBuilder.cs:910-918） | 领域里确实不该进模型的类型 |

```csharp
modelBuilder.Ignore<SomeViewObject>();   // 该类型不参与建模
```

> **`Ignore` 会把已注册的同名类型一并移除**，因此"先 `Entity<T>()` 再 `Ignore<T>()`"同样会报 `XX未在模型中注册.`——顺序救不了，要改的是"到底该不该忽略"。

> 非泛型的 `Entity(Type)` / `Association(Type)` / `Complex(Type)` 主要供建模管道与工具使用（ModelBuilder.cs:737-838），手写配置用泛型入口即可。类型注册时的程序集分析判据见 `inference-and-validation.md` §3——它仍是理解"推断会怎么认类型"的基础。

## 1. 结构化类型配置入口

| 方法 | 签名 | 返回类型 | 重复调用返回 |
|---|---|---|---|
| `Entity<TEntity>()` | `public EntityTypeConfiguration<TEntity> Entity<TEntity>() where TEntity : class` | 实体型配置 | **同一个对象**（按 `typeof(TEntity)` 查字典） |
| `Association<TAssociation>()` | `public AssociationTypeConfiguration<TAssociation> Association<TAssociation>() where TAssociation : class` | 显式关联型配置 | **同一个对象** |
| `Association()` | `public AssociationConfiguratorBuilder Association()` | 隐式关联建造器 | **每次都新建**（`new AssociationConfiguratorBuilder(this)` 并加入建造器列表；ModelBuilder.cs:217-228） |
| `Complex<TComplex>()` | `public ComplexTypeConfiguration<TComplex> Complex<TComplex>()` | 复杂类型配置 | **同一个对象** |
| `SerializationEntity<TEntity>()` | `public SerializationEntityConfiguration<TEntity> SerializationEntity<TEntity>() where TEntity : class` | 序列化实体配置 | **同一个对象**（独立的序列化配置字典） |

依据：ModelBuilder.cs:156-243。

**核心坑**：只有 `Association()` 每次返回新对象。不要把两条不同的隐式关联配置写到同一个变量上：

```csharp
// 正确：每条隐式关联单独持有一个建造器
var userRole = modelBuilder.Association();
userRole.AssociationEnd<User>().HasMapping("Id", "UserId");
userRole.AssociationEnd<Role>().HasMapping("Code", "RoleCode");

var userDept = modelBuilder.Association();
userDept.AssociationEnd<User>().HasMapping("Id", "UserId");
userDept.AssociationEnd<Dept>().HasMapping("Code", "DeptCode");
```

模型建造期间隐式关联建造器会被逐个 `Build()`，关联型名由端类型名拼接（`ImplicitAssociation_User_Role`），2 个端时 `IsVisible(false)` 即视为隐式关联（AssociationConfiguratorBuilder.cs:185-242）。

> 另外注意两点：①**同一个建造器实例的 `Build()` 只生效一次**——源码注释写明"在建造器的整个生命周期中只能执行一次生成操作，如果此前已执行过，不执行任何操作"，所以重复 `Build()` 会被静默忽略。②想复用同一个变量把端配置累加到**同一个关联型**里，看似"省事"，实际会让端数、端标签、映射表全部跑偏；不同关系永远用不同建造器。

## 2. 结构化配置共通方法

以下方法同时在 `EntityTypeConfiguration<T>`、`AssociationTypeConfiguration<T>`、`ComplexTypeConfiguration<T>` 上可用（定义在 `StructuralTypeConfiguration<TStructural,TConfiguration>` 与 `ObjectTypeConfiguration<TObject,TConfiguration>`）。

### 2.1 属性配置方法（4 个重载）

```csharp
public AttributeConfiguration<TStructural, TConfiguration> Attribute(string name, Type dataType);
public AttributeConfiguration<TStructural, TConfiguration> Attribute(string name);
public AttributeConfiguration<TStructural, TConfiguration> Attribute<TResult>(Expression<Func<TStructural, TResult>> expression);
public AttributeConfiguration<TStructural, TConfiguration> Attribute<TResult>(Expression<Func<TStructural, TResult>> expression, Type dataType);
```

| 重载 | 作用 | 自动配置 | 何时用 |
|---|---|---|---|
| `Attribute(name, dataType)` | 手动配置：只建配置项 | 不查反射、不配取值器/设值器/字段 | 需要完全手工控制取值器设值器时 |
| `Attribute(name)` | 按名称反射配置 | 查属性、按属性类型推断基元/复杂类型、配取值器设值器、字段默认同名 | 只需在此属性上追加精度/长度等设置 |
| `Attribute<TResult>(expression)` | 按表达式取成员名反射配置 | 同上传值器设值器 | 推荐：编译期检查属性名 |
| `Attribute<TResult>(expression, dataType)` | 表达式 + 指定映射类型 | 同上，映射类型由调用方给定 | 属性类型不是 Obase 基元类型、要指定映射类型时 |

每次调用返回**同一个**属性配置对象（`ElementConfigurations` 按名称查）。名称首字符会被强制大写（StructuralTypeConfiguration.cs:756-782）。`Attribute(name)`/表达式重载在属性不存在时抛 `ArgumentNullException`；表达式非成员访问时抛 `ArgumentException`（StructuralTypeConfiguration.cs:811, 848）。

### 2.2 构造函数配置方法

> **推荐顺序：一律优先 `HasConstructor(ConstructorInfo)`。** 用反射取类内**已经存在**的构造函数，
> 再 `Map(...)` 绑定参数、`End()` 收尾。`Func<TStructural>` / `IInstanceConstructor` 两个委托重载
> **不推荐使用**（见下方「不推荐的重载」），泛型 `<T...>` 重载只作了解。

#### 构造器的推断规则（源码 `DefaultTypeAnalyzer.Configurate`，`DefaultTypeAnalyzer.cs:57-104`）

Obase **只推断"选哪个构造函数"，不推断"参数绑谁"**。全部逻辑：

```csharp
var constructors = type.GetConstructors(BindingFlags.Public | BindingFlags.NonPublic | BindingFlags.Instance);
ConstructorInfo constructor = null;
foreach (var constructorInfo in constructors)
{
    if (constructorInfo.GetParameters().Length > 0) continue;   // ① 只考虑无参构造
    if (isFirst) { constructor = constructorInfo; isFirst = false; }   // ② 暂存首个
    if (IsPublic || IsAssembly || IsFamilyAndAssembly || IsFamilyOrAssembly)
        constructor = constructorInfo;                          // ③ 这些可见性可替换首个
}
if (constructor != null) configurator.HasConstructor(constructor, false).End();   // ④ overrided = false
```

| 现象 | 结论 |
|---|---|
| **只认无参构造** | 有任何带参构造都不影响；**一个无参构造都没有 → `constructor` 为 `null`** → `Build()` 抛 `无法获取XXX的public或protect internal且无参的构造函数,请为其配置构造函数.` |
| **纯 `protected`（`IsFamily`）** | 不在 ③ 的列表里，但 ② 已把它暂存下来、后续没有候选替换 → **实测仍被选中**。属实现细节，建议显式 `HasConstructor(Ctors.Get<T>()).End()` 钉住，不要依赖 |
| **多个无参构造** | 循环里**最后一个命中的胜出**；不要依赖，应当显式配 |
| **参数绑定** | **完全没有推断**。`DefaultTypeAnalyzer` 不看参数名、类型或注释；`End()` 只校验"参数队列已空"。带参构造的每个参数**必须手工 `Map`** |
| **与显式配置的先后** | 推断在 `Build()` 内运行（`ModelBuilder.cs:311`）。④ 传 `overrided = false`，而 `IStructuralTypeConfigurator.HasConstructor(ConstructorInfo, bool)` 在 `overrided == false` 时"仅当 `Constructor == null` 才赋值"（`StructuralTypeConfiguration.cs:669-684`）→ **你写的构造器不会被推断覆盖**。实测：`Both()` + `Both(long id)` 并存，写了 `HasConstructor(Ctors.Get<Both>(typeof(long))).Map(x => x.Id)` → 最终构造器是配置的那个（1 参数 `id → Id`） |

> **改名参数的实测教训**：`MapDefault()` 用参数名当元素名（`ParameterConfiguration.cs:130`）。构造参数叫 `key`/`label` 而属性叫 `Id`/`Name` 时，`MapDefault()` 记的是 `key → key`，模型里没有 `key` → 一条都绑不上，报三条 `的属性{名}没有设值器,且没有在构造函数中使用.`（含主键版本）。**`MapDefault()` 不要用**，一律 `Map(p => p.属性名)`。

```csharp
public TConfiguration HasConstructor(Func<TStructural> construct);                        // 不推荐
public StructuralTypeConfiguration HasConstructor(IInstanceConstructor constructor);       // 不推荐
public ParameterConfiguration<TStructural, TConfiguration> HasConstructor(ConstructorInfo constructorInfo);  // ✅ 推荐
public StructuralTypeConfiguration HasNewInstanceConstructor(ConstructorInfo constructorInfo);               // ✅ 推荐
public StructuralTypeConfiguration HasNewInstanceConstructor<T>(Func<T, TStructural> construct);             // 不推荐
```

| 方法 | 返回值 | 作用 | 默认值 / 覆盖语义 | 何时需要显式配置 |
|---|---|---|---|---|
| **`HasConstructor(ConstructorInfo)`（推荐）** | `ParameterConfiguration<TStructural,TConfiguration>` | **用类内已定义的构造函数** | 同上，覆盖；需链式 `Map(...)` 后 `End()` | 无无参构造器，或指定特定构造函数，或要 `Map` 只读属性 |
| `HasConstructor(Func<TStructural>)`（**不推荐**） | 结构化配置自身 | 无参委托构造器 | 无参构造器会被反射自动识别；**每次调用覆盖**前一次配置 | 不推荐：绕开类内构造函数，易漏类内初始化与校验 |
| `HasConstructor(IInstanceConstructor)`（**不推荐**） | `StructuralTypeConfiguration` | 由配置方实现构造逻辑 | 同上，覆盖 | 不推荐：绕过参数管道与继承参数对齐检查 |
| `HasNewInstanceConstructor(ConstructorInfo)`（**推荐**） | `StructuralTypeConfiguration` | 配置“新实例对象”构造器 | 无默认，不配则无新实例对象 | 需要上下文的 `Create<>` 生成已附加、可延迟加载的对象 |
| `HasNewInstanceConstructor<T>(Func<T,TStructural>)`（**不推荐**） | `StructuralTypeConfiguration` | 委托版新实例构造器 | 同上 | 同上，但优先用 `ConstructorInfo` 版 |

**不推荐的重载（`Func<TStructural>` / `IInstanceConstructor` / 泛型 `<T...>` 委托重载）为什么不要用：**

1. **绕开类内构造函数**：委托版等于在配置里另造一条构造路径，`new` 出来的实例不经过类内构造函数里的不变量校验与初始化；
2. **绕过 Obase 的构造参数管道**：`Map` 队列、`End()` 的"参数没配完不能返回"校验、继承链的"参数个数/第 i 位元素类型一致"检查，委托版全都不参与；
3. **错了不报错**：不报 `传入的XXX构造函数为空.`，而是静默改变行为（对象是空的、字段没赋值），问题要拖到运行期才暴露；
4. **泛型 `<T...>` 重载虽然方便，但看不到真正选中哪个构造函数**，类型上有同参数个数的多个重载时容易选错，出错时给的仍是 `传入的XXX构造函数为空.`，反而不如 `Ctors.Get<T>(...)` 透明。

结论：**能取到 `ConstructorInfo` 就用 `ConstructorInfo`**；取不到说明构造器本来就配不出来，应回头查类型本身（成员类型写错、参数表不对），而不是换委托版绕过去。

`ParameterConfiguration` 链：`Map<TResult>(expr, valueConverter = null)` / `Map(string elementName, ...)` / `MapDefault(...)` 逐个消费构造函数参数，最后 `End()` 返回类型配置；参数没配完就 `End()` 抛 `ArgumentException`（ParameterConfiguration.cs:82-144）。

**`Map` 是"按队列出队"的**（`ParameterConfiguration.cs:41-46` 把构造函数参数依次入队，`Map` 每次 `Dequeue` 一个）：所以**调用顺序必须与构造函数参数的顺序一致**，绑定的成员**不限于主键**（只读的、需要在构造时赋值的**本类型标量成员**都要 `Map`）。`Map` 在队列已空时**静默返回**（`if (_constructorParameters.Count > 0)`）——多写不报错，少写才在 `End()` 时报错。

> **`Map` 的成员限定（重要）：只绑当前类型自己的成员，绝不绑关联引用 / 关联端。**
> **这是框架的确定性限制，不是待修缺陷**——绑到关联引用上永远不成立。
> `Map` 只把"参数名 → **成员名字符串**"写进 `InstanceConstructor.SetParameter`（`ParameterConfiguration.cs:93`）。
>
> | 误绑到 | 6.5.5 之前 | 6.5.5 |
> |---|---|---|
> | **关联引用**（如 `p => p.HomeCountry`） | 配置期静默，`Build()` 抛裸 `NullReferenceException` | **`Map` 当场抛 `ArgumentException`**：`类型{X}的构造函数参数{参数}不能绑定到{成员}：该属性的类型{Y}是已注册的结构化类型（实体型或关联型），属于导航或关联，不是可落库的简单属性。关系请改用AssociationEnd + HasMapping + AssociationReference配置。`（`Parameter` 名：lambda→`elementExp`、字符串→`elementName`、`MapDefault`→`parameterName`） |
> | **关联端**（显式关联型上 `p => p.Product`） | `IntegrityCheckFailException`：`[ODM]{类型}的关联端{端名}没有设值器.` | 同左，且消息**追加**提示`（注意：该元素被配置为构造函数参数{参数名}，请检查HasConstructor(...).Map(...)是否误绑了关联端…）` |
> | **不存在的属性名** | `Parameter.GetType()` 处 NRE | `构造函数参数{参数名}绑定的元素"{元素名}"不存在于类型{类型名}中，请检查Map配置的成员名是否正确。` |
>
> 正确范围：**本类型上作为属性（简单/复杂类型）落库的成员**——主键、普通标量、只读标量属性。导航（实体型/关联型类型的属性）不进 `Map`，关系用 `AssociationEnd + HasMapping + AssociationReference` 配。
> `MapDefault()` 尤其危险：它直接拿构造参数名当元素名（`:130`），参数名撞上导航属性名时 6.5.5 之前静默绑到关联引用、**6.5.5 当场抛错**。
> ⚠ 6.5.5 的 `EnsureBindableElement` **"尽力而为"**：元素配置项尚未建好时放行，所以不能靠它兜底，写法上必须自觉只绑标量成员。
> 源码另有一处关联引用走构造参数的通道（`ReferringType.cs:112`、`RefArgGetter`），属框架内部重建逻辑，**不作为手工配置的推荐写法**。详见 `constructors.md`「`Map` 的用法要点」。
>
> 📌 **两版本配置写法相同**：6.5.5 之前的正确写法在 6.5.5 上同样正确；只是 6.5.5 会把原本侥幸能过的误绑当场拦下。

```csharp
modelBuilder.Entity<User>()
    .HasConstructor(Ctors.Get<User>(typeof(string), typeof(int)))
    .Map(p => p.Name)   // 对应第 1 个参数
    .Map(p => p.Age)    // 对应第 2 个参数
    .End();
```

> **用 `HasConstructor(ConstructorInfo)` 也能"治"只读属性**：类型即使有无参构造，只要它有只读属性，完整性检查就会报 `{类型}的属性{名}没有设值器,且没有在构造函数中使用.`；这时改用带参构造把该属性 `Map` 进去即可（`HasConstructor` 每次调用**覆盖**前一次配置）。注意只读属性不限于主键。

源码另有泛型委托重载 `HasConstructor<T>`、`HasConstructor<T1,T2>`、`<T1,T2,T3>`、`<T1,T2,T3,T4>`（及参数形式相同的 `HasNewInstanceConstructor`，最多 4 参），返回 `ParameterConfiguration` 供逐个绑定构造参数。**这些重载同样不推荐**——只知参数类型、看不到选中的构造函数，统一改用 `HasConstructor(Ctors.Get<T>(typeof(...), ...))`。

### 2.3 其余共通方法

| 方法 | 签名 | 作用 | 默认值 / 语义 | 何时需要显式配置 |
|---|---|---|---|---|
| `HasExtension<TExtensionConfiguration>()` | `where TExtensionConfiguration : TypeExtensionConfiguration, new()`，返回该扩展配置器 | 把 `MakeExtension()` 产出的 `TypeExtension` 挂到结构化类型上，供映射模块/配置管道读取 | 无默认；同类型重复调用返回已有实例 | 需要随类型携带自定义元数据 |
| `DeriveFrom<TDerived>()` | `public void DeriveFrom<TDerived>()` | 指定基类型 | 无默认；源码校验 `type.IsAssignableFrom(_clrType)`，否则抛 `ArgumentException`（StructuralTypeConfiguration.cs:1443-1450） | 有继承且基类不满足自动识别时 |
| `Ignore<TResult>(Expression<Func<TStructural,TResult>>)` | `void` | 指示反射建模忽略该属性 | 无默认；表达式 Body 非成员访问时抛 `InvalidCastException`（强制转换，StructuralTypeConfiguration.cs:1431-1437） | 属性不该进模型时 |
| `HasNoticeAttributes(List<string> noticeAttributes)` | `TConfiguration` | 指定变更通知包含哪些属性 | 直接覆盖属性列表，**不做校验**（ObjectTypeConfiguration.cs:216-222） | 需要通知携带属性值 |
| `HasNoticeAttributes()` | `TConfiguration` | 包含**全部**属性 | **覆盖**有参方法的设置 | 全量通知 |

> 校验在**显式接口实现**上：`IObjectTypeConfigurator.HasNoticeAttributes(string[], bool)` 会对 `_clrType` 上不存在的属性名抛 `ArgumentException($"属性{prop.Name}不存在")`（ObjectTypeConfiguration.cs:86-92）。走公共的 `List<string>` 重载时不会触发这条校验，别指望它替你把关属性名。
| `HasNotifyCreation(bool)` / `HasNotifyDeletion(bool)` / `HasNotifyUpdate(bool)` | `TConfiguration` | 创建/删除/修改时是否经 `IChangeNoticeSender` 发消息 | 三者源码默认均为 `false`（`ObjectTypeConfiguration.cs:41-51`） | 需要变更通知时 |
| `HasConcurrentConflictHandlingStrategy(EConcurrentConflictHandlingStrategy)` | `TConfiguration` | 并发冲突处理策略 | 默认 `ThrowException`（ObjectTypeConfiguration.cs:30-31） | 默认抛出异常之外的策略 |
| `HasVersionAttribute<TAttribute>(Expression<Func<TObject,TAttribute>>)`（另有 `HasVersionAttribute(string)`） | `TConfiguration` | 配置版本键，用于检测修改并发 | 无默认，可配多个，每次调用追加；属性不存在抛 `ArgumentException`（ObjectTypeConfiguration.cs:334-353） | 需要处理版本冲突 |

`EConcurrentConflictHandlingStrategy`（5 个取值，`EConcurrentConflictHandlingStrategy.cs:15-41`）：

| 取值 | 值 | 行为 |
|---|---|---|
| `Ignore` | 0 | 忽略：发生并发不做任何处理 |
| `ThrowException` | 1 | 抛异常：**默认策略**，故无需显式配置 |
| `Overwrite` | 2 | 强制覆盖：用当前对象覆盖原有对象 |
| `Combine` | 3 | 版本合并：当前对象与旧对象属性合并，逐属性行为由 `HasCombinationHandler` 决定 |
| `Reconstruct` | 4 | 重建对象 |

| 杂项 / 继承方法 | 签名 | 作用 | 默认值 | 何时需要显式配置 |
|---|---|---|---|---|
| `ToTable(string table)` | `TConfiguration ToTable(string table)` | 指定结构化类型的映射表 | 无默认（关联型可由伴随端推断，见 §4） | 表名与类型名不同时 |
| `HasConcreteTypeDiscriminator(string typeAttributeName, IConcreteTypeDiscriminator concreteTypeDiscriminator = null)` | 返回 `StructuralTypeConfiguration` | 设置具体类型判别字段与判别器 | 第二参不传或传 `null` 时使用**默认判别器实例** `ConcreteTypeDiscriminator`（6.5.0 起，StructuralTypeConfiguration.cs:1224-1238；`Odm\ConcreteTypeDiscriminator.cs`）；字段名为空抛 `ArgumentException`；与基类判别字段名冲突时抛异常 | 子类混合查出时，**根类型与每个中间基类都要配** |
| `HasConcreteTypeSign(object value)` | 返回 `StructuralTypeConfiguration` | 设置本类型的判别值 | 值不能为 `null`；只接受 `string`/`short`/`int`/`long`，否则抛 `ArgumentException`；要求基类已配判别字段（StructuralTypeConfiguration.cs:1246-1265） | 每个参与判别的具体类型都要配；抽象类型可配一个不会被用到的值 |

## 3. 实体型配置

```csharp
public EntityTypeConfiguration<TEntity> HasKeyAttribute(string attrName);
public EntityTypeConfiguration<TEntity> HasKeyAttribute<TAttribute>(Expression<Func<TEntity, TAttribute>> expression);
public EntityTypeConfiguration<TEntity> HasKeyIsSelfIncreased(bool keyIsSelfIncreased);
```

| 方法 | 返回值 | 作用 | 默认值 / 语义 | 何时需要显式配置 |
|---|---|---|---|---|
| `HasKeyAttribute<TAttribute>(expression)` | 实体型配置 | 配置主键 | 无默认；**每调用一次追加一个**，可配多个（联合主键）；属性不存在抛 `ArgumentException` | 主键名不符合推断约定时 |
| `HasKeyAttribute(string attrName)` | 实体型配置 | 按名称配置主键 | 同上一行的追加语义 | 无表达式可用时（如主键属性非 public） |
| `HasKeyIsSelfIncreased(bool)` | 实体型配置 | 主键是否由数据库生成 | **未指定时**：仅当唯一主键属性类型为 `int` 或 `long` 时自动置 `true`（EntityTypeConfiguration.cs:267-271） | 主键由数据库生成、或需关闭自动推断 |

自增相关硬约束（源码 `EntityType.IntegrityCheck`，EntityType.cs:227-262）：

- **联合主键不能自增**：`KeyIsSelfIncreased == true` 且主键属性多于一个 → 完整性检查报 “主键是联合主键,不能配置为自增”。
- **自增主键类型受限**：必须是 `short`/`int`/`long`/`ushort`/`uint`/`ulong` 之一，否则报错；`string` 主键因而不会自增。
- 主键必须配置取值器与设值器（或在构造函数中使用），否则完整性检查报错。

```csharp
modelBuilder.Entity<User>().HasKeyAttribute(p => p.Id).HasKeyIsSelfIncreased(true);
modelBuilder.Entity<User>().ToTable("User");
```

## 4. 关联型配置

### 4.1 显式关联型（`Association<TAssociation>()`）

| 方法 | 签名 | 作用 | 默认值 | 何时需要显式配置 |
|---|---|---|---|---|
| `HasVisible(bool visible)` | `public AssociationTypeConfiguration<TAssociation> HasVisible(bool visible)` | 指示该关联型为显式还是隐式 | **默认 `true`**（显式）（AssociationTypeConfiguration.cs:35） | 几乎不需要改；显式关联型对应的关联引用元素类型通常是关联型本身，隐式关联型对应的是关联的另外一端 |

> **概念先对齐：实体型对关联型（显式或隐式）的引用就是「关联引用」。** 模型上 `AssociationReference` = 关联型 + 内部字段「左端名 / 右端名」（`Odm\AssociationReference.cs`）——**左右端是框架内部用来把导航属性与关联端对上号的，配置时不暴露、也不需要设置**（详见 §8.19）。**配置入口一律在关联端上**，`EntityTypeConfiguration<T>` 没有任何公开的 `AssociationReference`（反射实测）。详见 `inference-and-validation.md` §6.1。

> **"关联引用元素类型是关联型本身"是正常形态，不是配不了。** 实体型上 `List<ProductCategory>` / `ProductCategory` 这类属性、且 `ProductCategory` 已 `Association<T>()` 注册时，Obase 自动推断为**显式关联引用**（`EntityTypeConfiguration.cs:319-338`）。**单条**引用直接成立（实测）；**同一实体上第 2 条起**指向同一关联型时才抛异常——判据是 `:328` 的 `if (FindProperty(type) == null)`（`_explicitAssoRefProperties` 以关联型为键，故每种关联型只登记一条）。补救是在隐式关联的端上 `AssociationReference<关联型>("属性名", isMultiple)`。详见 `inference-and-validation.md` §6.1。

关联端 3 个重载（每次调用返回**同一个**关联端配置对象）：

```csharp
public AssociationEndConfiguration<TAssociation> AssociationEnd(string name, Type entityType);
public AssociationEndConfiguration<TAssociation, TResult> AssociationEnd<TResult>(Expression<Func<TAssociation, TResult>> expression) where TResult : class;
public AssociationEndConfiguration<TAssociation> AssociationEnd<TEnd>(string name) where TEnd : class;
```

| 重载 | 取值器/设值器 | 备注 |
|---|---|---|
| `AssociationEnd(name, entityType)` | **不配** | 手动配置；名称首字符强制大写 |
| `AssociationEnd<TResult>(expression)` | 自动配（`HasValueGetter(property)`/`HasValueSetter(property)`） | 属性不存在抛 `ArgumentNullException` |
| `AssociationEnd<TEnd>(string name)` | 自动配 | 用原始 `name` 做 `GetProperty` 查找（**区分大小写**），再做首字母大写转换 |

> **返回类型要看清**：`AssociationEnd<TResult>(expression)` 返回 `AssociationEndConfiguration<TAssociation, TResult>`（`TResult` = **端实体类型**），`AssociationReference` 就定义在这个类型上；两个按名称的重载只返回基类 `AssociationEndConfiguration<TAssociation>`，**基类上没有 `AssociationReference`**。而 `HasMapping(...)` 的返回值同样是基类——所以 `end.HasMapping(...).AssociationReference(...)` 链式写报 `CS1061`，**必须先 `var end = ...AssociationEnd(...)`，再单独一行 `end.AssociationReference(...)`**（实测）。

映射表推断：若未显式 `ToTable`，取第一个 `IsCompanionEnd` 的关联端的实体型映射表（AssociationTypeConfiguration.cs:269-281）。

### 4.2 隐式关联型（`Association()`）

```csharp
public AssociationEndConfiguration<TEntity> AssociationEnd<TEntity>() where TEntity : class;
public AssociationEndConfiguration AssociationEnd(Type endType);
public AssociationConfiguratorBuilder ToTable(string table);
```

| 方法 | 返回值 | 作用 | 默认值 / 语义 |
|---|---|---|---|
| `AssociationEnd<TEntity>()` | 隐式关联端配置 | **每次调用返回新对象**，并递增端计数 | 端类型必须已注册且为实体型，否则抛 `ArgumentException` |
| `AssociationEnd(Type endType)` | 隐式关联端配置 | 同上（非泛型版） | 同上 |
| `ToTable(string table)` | 建造器自身 | 指定隐式关联的映射表 | 若有伴随端且两端表名冲突则抛 `ArgumentException`；无伴随端时沿用设置值（AssociationConfiguratorBuilder.cs:209-221） |

隐式关联端名固定为 `End1`、`End2`…（按注册顺序），多重性恒为 `false`；关联端标签由端类型完全限定名排序后以 `/` 串联，**顺序无关**，因此同一组类型的隐式关联只能建一条（AssociationConfiguratorBuilder.cs:151-167, 265-276；隐式 AssociationEndConfiguration.cs:1341-1348）。

```csharp
var userRole = modelBuilder.Association();
userRole.AssociationEnd<User>().HasMapping("Id", "UserId");
userRole.AssociationEnd<Role>().HasMapping("Code", "RoleCode");
userRole.ToTable("UserRole");
```

> 至少两个关联端才能建成：`GenerateEndsTag()`/`Build()` 在端数 < 2 时抛 `ArgumentException`（AssociationConfiguratorBuilder.cs:157, 192）。

### 4.3 复杂类型（`Complex<TComplex>()`）

无专有配置方法，只有 §2 的共通方法。构造器缺省时自动使用 `Activator.CreateInstance` 的委托构造器；关联引用一律返回 `null`（复杂类型不含引用元素）（ComplexTypeConfiguration.cs:57-95）。

> **调用前提：它得有一个宿主属性，而且那个属性的类型正是它。** 复杂类型本身没有映射表，只随"把它当属性的那个类型"一起存储。所以 `Complex<T>()` 只该写在**有属性直接是它**的结构体上；只作方法参数、返回值、局部变量用的 `struct`，以及只作 `List<它>` / `它[]` 元素出现的 `struct`，都不该在这里注册（判断顺序见 `inference-and-validation.md` §1.2 ⑥）。

## 5. 类型元素配置

### 5.1 共通：扩展、取值器、设值器

```csharp
public TExtensionConfiguration HasExtension<TExtensionConfiguration>() where TExtensionConfiguration : ElementExtensionConfiguration, new();
```

取值器 5 个重载（`TypeElementConfiguration<TStructural,TConfiguration>`，返回 `TConfiguration`）：

| 重载 | 取值来源 | 何时用 | 约束 |
|---|---|---|---|
| `HasValueGetter(IValueGetter valueGetter)` | 接口实现 | 自定义取值逻辑 | 无 |
| `HasValueGetter<TProperty>(Func<TStructural, TProperty> getValue)` | 委托 | 无反射可用时 | 6.6.1 起单值/多重性共用；多重性元素时委托必须返回集合类型（`List<T>`、`T[]`、`IReadOnlyList<T>`、`IEnumerable<T>` 等，字符串除外），否则抛 `ArgumentException`；6.5–6.6.0 时元素具多重性即抛异常 |
| `HasValueGetter(MethodInfo method)` | 方法 | 手动指定方法 | 按 `IsMultiple` 自动包装/解包 |
| `HasValueGetter(PropertyInfo property)` | 属性访问器 | 手动指定属性 | 值类型用表达式编译，引用类型走 `GetMethod` |
| `HasValueGetter(FieldInfo field)` | 字段 | 手动指定字段 | 字段可枚举性必须与元素多重性一致，否则抛 `ArgumentException` |


> **版本差异：`HasValueGetter` 的委托重载**
> - **Obase 6.6.1 起**：移除了 `HasValueGetter<TProperty>(Func<TStructural, IEnumerable<TProperty>> getValue)` 重载，只保留 `HasValueGetter<TProperty>(Func<TStructural, TProperty> getValue)`。单值元素与多重性元素共用这一重载；多重性元素可写 `HasValueGetter(p => p.Refs)`（`Refs` 为 `List<T>`、`T[]`、`IReadOnlyList<T>`、`IEnumerable<T>` 等集合类型，不能是 `string`），返回值不是集合类型时抛 `ArgumentException`（消息含“取值器必须返回集合类型”）。
> - **Obase 6.5–6.6.0**：单值委托重载不能用于多重性元素（会抛 `ArgumentException`），集合类型属性 `List<T>`/`T[]` 等用 lambda 调用时还可能因重载选择落到单值重载。此区间请改用 `HasValueGetter(IValueGetter)`（如 `new DelegateValueGetter<...>(...)`）或反射成员重载，不要依赖 `HasValueGetter(p => p.Refs)` 这种写法。

设值器 5 个重载：

| 重载 | 设值来源 | 设值模式 | 何时用 |
|---|---|---|---|
| `HasValueSetter(IValueSetter valueSetter)` | 接口实现 | 由实现决定 | 自定义设值逻辑 |
| `HasValueSetter<TValue>(Action<TStructural, TValue> setValue, EValueSettingMode mode)` | 委托 | 显式指定 | 需要 Appending 语义时 |
| `HasValueSetter(MethodInfo method, EValueSettingMode mode)` | 方法 | 显式指定 | 方法必须只有 1 个参数，否则抛 `ArgumentException` |
| `HasValueSetter(PropertyInfo property)` | 属性 Set | 固定 `Assignment` | Set 方法不存在时抛 `ArgumentException` |
| `HasValueSetter(FieldInfo field)` | 字段 | 由 `ValueSetter.Create` 决定 | 简单字段 |

`EValueSettingMode`（EValueSettingMode.cs:15-26）：

| 取值 | 含义 | 适用 |
|---|---|---|
| `Assignment` | 赋值：整体替换元素的值 | 普通属性、单值引用 |
| `Appending` | 追加：在元素值序列尾部追加项 | 集合元素（反射建模对 `IEnumerable` 属性自动选此模式，StructuralTypeConfiguration.cs:888-892） |

> 反射建模自动选择模式：属性 `GetMethod` 公开则配取值器；`SetMethod` 公开或 `internal`/`protected internal`/`private protected` 则配设值器；字段名默认取属性名（StructuralTypeConfiguration.cs:864-900）。

### 5.2 属性配置（`AttributeConfiguration<TStructural>`）

| 方法 | 签名 | 作用 | 默认值 | 何时需要显式配置 |
|---|---|---|---|---|
| `HasCombinationHandler(EAttributeCombinationHandlingStrategy)` | 返回属性配置 | 结构化类型使用 `Combine` 并发策略时，本属性的合并方式 | 默认 `Overwrite`（`OverwriteCombinationHandler`，AttributeConfiguration.cs:41） | 某属性不该被新值覆盖或需要累加时 |
| `HasMappingConnectionChar(char value)` | 返回属性配置 | 复杂属性在映射表中的字段拼接符：字段名 = `父字段 + 连接符 + 子字段` | **`char.MinValue`（空字符）**（AttributeConfiguration.cs:56） | 需要带前缀的列名时 |
| `HasMaxcharNumber(ushort maxcharNumber)` | 返回属性配置 | 字符串属性最大字符数 | **默认 0**；内部按 `×8` 存为位长度，映射时再 `/8` | 只有映射类型为 `string` 才能调用，否则抛 `ArgumentException` |
| `HasPrecision(byte precision)` | 返回属性配置 | `decimal` 小数位数 | **默认 0**；上限 28，>28 或类型不是 `decimal` 抛 `ArgumentException` | 需要控制小数位时 |
| `HasNullable(bool value)` | 返回属性配置 | 字段是否可空 | **默认 `true`** | 需要 NOT NULL 时；**对主键无效**：映射阶段主键字段被强制不可空（SqlStorageStructMappingProvider.cs:529-537） |
| `ToField(string field)` | 返回属性配置 | 指定映射字段 | 默认与属性名相同（`CreateReally` 中 `TargetField = Name`，AttributeConfiguration.cs:747） | 列名与属性名不同时 |
| `UseSerializer(ITextSerializer serializer, Type valueType)` | 返回属性配置 | 自定义序列化器 + 原始类型 | 无默认 | 属性要以自定义文本格式整段存取时 |
| `UseSerializer<TValue>(ITextSerializer serializer)` | 返回属性配置 | 同上，原始类型由泛型参数给出 | 无默认 | 同上 |
| `UseSerializer(TextSerializer serializer, Type valueType)` | 返回属性配置 | 序列化器实例 + 原始类型 | 无默认 | 自定义属性序列化器优先继承 `TextSerializer`：它已实现 `ITextSerializer`，子类只重写 `DoSerialize` / `DoDeserialize`，流读写由基类处理 |
| `UseSerializer<TValue>(TextSerializer serializer)` | 返回属性配置 | 同上，泛型给原始类型 | 无默认 | 同上 |
| `UseSerializationModel(bool use)` | 返回属性配置 | 是否由序列化实体型配置驱动本属性的序列化（6.5.0 新增） | 默认 `false`（`_useSerializationModel`） | 需要按 §6 的序列化模型存取时 |

序列化启用后的取值器/设值器包装：设置序列化器**之前必须先设置取值器/设值器**，否则取值/设值时会抛 `ArgumentNullException`（AttributeConfiguration.cs:127-187）。

`EAttributeCombinationHandlingStrategy`（3 个取值，EAttributeCombinationHandlingStrategy.cs:15-31）：

| 取值 | 值 | 行为 |
|---|---|---|
| `Overwrite` | 0 | 覆盖：用当前版本的值（**默认**） |
| `Ignore` | 1 | 忽略：承认冲突对方（旧对象）的值 |
| `Accumulate` | 2 | 累加：把当前版本中属性值的增量累加到对方版本，**仅支持数值型属性** |

字符串长度落到数据库的实际规则（源码 `SqlStorageStructMappingProvider.cs:548-584`，与官方文档《Obase的基元类型与默认数据库类型映射》一致）：`Field.Length / 8` 为 0 时按 **40** 处理；MySql/PostgreSql 长度 > 255 → `Text`；SqlServer > 500 → `[Text]`；Sqlite 忽略长度。

### 5.3 关联端配置（`AssociationEndConfiguration<TAssociation>`）

| 方法 | 签名 | 作用 | 默认值 | 何时需要显式配置 |
|---|---|---|---|---|
| `AsCompanion(bool value)` | 返回关联端配置 | 本端是否为伴随端 | **默认 `false`**；置 `true` 会把其他端全部改回 `false`（**互斥**）；未设 `ToTable` 时用伴随端的实体型映射表作为关联映射表 | 关联独立建表且表名沿用某一端实体表时 |
| `HasEnableLazyLoading(bool enableLazyLoading)` | 返回关联端配置 | 是否启用延迟加载 | **默认 `false`**（ReferenceElementConfiguration.cs:38） | 需要访问该端时按需加载；**属性必须是 `virtual`**，否则完整性检查报错（ObjectType.cs:284-286） |
| `HasDefaultAsNew(bool defaultAsNew)` | 返回关联端配置 | 该端对象未显式附加时是否默认视为新对象附加到上下文 | **默认 `false`** | 关联对象只能在构造函数内一起创建、外部拿不到时 |
| `IsAggregated(bool isAggregated)` | 返回关联端配置 | 该端是否为聚合端；为 `true` 时关系解除或对端删除会连带删除本端对象 | **默认 `false`** | 级联删除语义 |
| `HasMapping(string keyAttribute, string targetField)` | 返回关联端配置 | 关联端主键在关联表内的字段映射；多主键时多次调用追加 | 无默认 | 关联独立建表时几乎必配 |
| `HasMapping<TProperty>(Expression<Func<TEntity, TProperty>> expression, string targetField)` | 返回关联端配置 | 同上，用表达式指定键属性 | 无默认；Body 非成员访问时抛 `ArgumentException` | 同上 |
| `AssociationReference<TReferred>(string name, bool isMultiple)` | `AssociationReferenceConfiguration<TEntity>` | 配置此端实体型上的关联引用，并自动配取值器设值器。**仅隐式关联端有**；`TReferred` 是**被引对象组成的元组类型**，不是关联型 | 无默认 | 需要显式指定多重性/名称；不写泛型实参按类型推断 |
| `AssociationReference<TAssociation>(Expression<Func<TEntity, TAssociation>> expression) where TAssociation : class` | `AssociationReferenceConfiguration<TEntity>` | 用表达式配置关联引用（表达式体必须是属性访问，否则抛 `ArgumentException`） | 无默认 | 推荐写法 |

`AssociationReference` 两个重载**每次调用返回同一个对象**（首次创建后寄存于 `_associationReferenceConfiguration`，AssociationEndConfiguration.cs:426-478）。关联引用会**自动**配置左端名 = 关联端名（内部调用 `HasLeftEnd(_name)`，该方法在公共类上是 `internal`，使用者写不到、也不需要写——见 §8.19）。

### 5.4 关联引用配置（`AssociationReferenceConfiguration<TEntity>`）

| 方法 | 签名 | 作用 | 默认值 | 何时需要显式配置 |
|---|---|---|---|---|
| `HasEnableLazyLoading(bool enableLazyLoading)` | `public TConfiguration HasEnableLazyLoading(bool enableLazyLoading)`（`TConfiguration` = `AssociationReferenceConfiguration<TEntity>`） | 是否启用延迟加载 | **默认 `false`** | 需要按需加载；**定义必须 `virtual`**，否则完整性检查报错 |

性能提示（文档原文语义）：对由多个对象组成的集合，每次访问集合元素上配置了延迟加载的属性都会触发一次加载，即产生**集合大小次**的延迟加载（N+1）。文档另提到「关联引用应关注左端/右端名与关联端名对应」——**那是在描述框架内部的对应机制，不是让你去配左右端**：左右端由 `AssociationReference` 自动填，对应不上时表现为完整性错误（EntityType.cs:265-269），修法是调整关联端/关联型，不是设左右端（见 §8.19）。

## 6. 序列化元素配置

```csharp
public SerializationEntityConfiguration<TEntity> SerializationEntity<TEntity>() where TEntity : class;   // 同一个对象，6.5.0 新增
```

用途是配置**某个属性的复杂序列化**：属性上调用 `UseSerializationModel(true)` 启用后，该属性按此处注册的序列化实体模型存取，而不是按简单的文本序列化器。

### 6.1 序列化实体配置

| 方法 | 签名 | 作用 | 默认值 / 语义 | 何时需要显式配置 |
|---|---|---|---|---|
| `Attribute(string name, Type valueType)` | `SerializationAttributeConfiguration<T>` | 手动配置序列化属性 | 不配取值器设值器；`valueType` 非 Obase 基元类型抛 `ArgumentException` | 需要手工控制取值器设值器 |
| `Attribute(string name)` | `SerializationAttributeConfiguration<T>` | 按名称反射配置 | 属性不存在抛 `ArgumentException`；自动配取值器设值器 | 只追加配置 |
| `Attribute<TResult>(Expression<Func<T, TResult>>)` | `SerializationAttributeConfiguration<T>` | 按表达式配置 | 非成员访问抛 `ArgumentException` | 推荐写法 |
| `Reference(string name, bool isMultiple)` | `SerializationReferenceConfiguration<T>` | 手动配置序列化引用 | 不配取值器设值器 | 需要指定多重性 |
| `Reference(string name)` | `SerializationReferenceConfiguration<T>` | 按名称反射配置 | 自动推断多重性并配取值器设值器 | 只追加配置 |
| `Reference<TResult>(Expression<Func<T, TResult>>)` | `SerializationReferenceConfiguration<T>` | 按表达式配置 | 同上 | 推荐写法 |
| `Ignore(string name)` / `Ignore<TResult>(Expression<Func<T, TResult>>)` | `SerializationEntityConfiguration<T>` | 指定不处理的属性 | 会从已配置元素中移除该名称 | 属性不该进序列化模型时 |
| `HasConstructor(ConstructorInfo constructor)` | `SerializationConstructorConfiguration<T>` | 配置序列化用构造函数 | **每次调用返回新对象**；`null` 抛 `ArgumentException`（SerializationEntityConfiguration.cs:153-159） | 需要指定反序列化构造函数 |

`Attribute`/`Reference` 每次调用返回**同一个**配置对象（按名称查 `_serializeTypeElementConfigurations`）。反射建模默认行为：基元类型属性自动成为序列化属性；类型已被注册为序列化实体（含基类/接口可赋值）的复杂属性自动成为序列化引用；存在无参构造器且用户未配置构造器时自动采用无参构造器（SerializationEntityConfiguration.cs:269-341）。

### 6.2 序列化属性 / 引用的元素配置

```csharp
public SerializationTypeElementConfiguration<TStructural> HasValueGetter(FieldInfo field);
public SerializationTypeElementConfiguration<TStructural> HasValueGetter<TProperty>(Func<TStructural, TProperty> getValue);
public SerializationTypeElementConfiguration<TStructural> HasValueGetter(IValueGetter getter);

public SerializationTypeElementConfiguration<TStructural> HasValueSetter(FieldInfo field);
public SerializationTypeElementConfiguration<TStructural> HasValueSetter<TValue>(Action<TStructural, TValue> setValue, EValueSettingMode mode);
public SerializationTypeElementConfiguration<TStructural> HasValueSetter(IValueSetter valueSetter);
```

三种来源分别是：字段、委托、接口实现；全部**直接覆写**、无默认值。序列化属性与序列化引用的这套方法签名相同（SerializationTypeElementConfiguration.cs:44-108）。

### 6.3 序列化构造函数参数配置

```csharp
public SerializationConstructorConfiguration<TStructural> HasParameter(FieldInfo field, Type valueType, bool needStorage, Func<object, object> valueConvert = null);
public SerializationConstructorConfiguration<TStructural> HasParameter<TProperty>(Func<TStructural, TProperty> getValue, Type valueType, bool needStorage, Func<object, object> valueConvert = null);
public SerializationConstructorConfiguration<TStructural> HasParameter(IValueGetter valueGetter, Type valueType, bool needStorage, Func<object, object> valueConvert = null);
```

| 参数 | 含义 |
|---|---|
| 第 1 个 | 取值来源：字段 / 委托 / 取值器接口 |
| `valueType` | 取得的值类型。`needStorage == true` 时会在序列化时校验取值器取出的值是否为此类型；且 **`needStorage == true` 时该类型必须是 Obase 基元类型**，否则抛 `ArgumentException` |
| `needStorage` | **`true`**：取值器在**序列化**时被调用，取出的值参与存储，此时传入取值器的参数为**当前要序列化的对象**；**`false`**：取值器在**反序列化**时被调用，取得的值用于构造函数，此时传入取值器的参数为 `null` |
| `valueConvert` | 可选值转换委托，把取到的值转换为构造函数所需类型 |

每次调用配置**一个**参数，必须与构造函数参数**一一对应、按顺序**调用；超过真实参数个数、或参数类型与配置的 `valueType` 不匹配且未提供 `valueConvert` 时抛 `ArgumentException`（SerializationConstructorConfiguration.cs:105-125）。

```csharp
modelBuilder.SerializationEntity<OrderJson>()
    .HasConstructor(typeof(OrderJson).GetConstructor(new[] { typeof(string), typeof(int) }))
    .HasParameter(p => p.Name, typeof(string), true)
    .HasParameter(p => p.Age, typeof(int), false);
```

## 7. 其他建模器方法

### 7.1 建模管道 `Use(...)`

```csharp
public TypeAnalyticPipelineBuilder Use(Func<ITypeAnalyzer, ITypeAnalyzer> middlewareDelegate);
public TypeMemberAnalyticPipelineBuilder Use(Func<ITypeMemberAnalyzer, ITypeMemberAnalyzer> middlewareDelegate);
public ProxyTypeGenerationPipelineBuilder Use(Func<IProxyTypeGenerator, IProxyTypeGenerator> middlewareDelegate);
public ComplementConfigurationPipelineBuilder Use(Func<IComplementConfigurator, IComplementConfigurator> middlewareDelegate);
```

| 管道 | 返回建造器 | 调用时机（`Build()` 中的顺序） | 作用 |
|---|---|---|---|
| 类型解析管道 | `TypeAnalyticPipelineBuilder` | 反射建模**最开始** | 分析已有结构化配置并配置结构化类型 |
| 类型元素解析管道 | `TypeMemberAnalyticPipelineBuilder` | 创建结构化配置**之后** | 配置结构化类型的类型元素 |
| 代理类型创建管道 | `ProxyTypeGenerationPipelineBuilder` | 反射建模配置**结束后** | 配置代理类型 |
| 补充配置管道 | `ComplementConfigurationPipelineBuilder` | 反射建模**最后** | 补充配置 |

链路结构：`默认解析器 -> 第一次 Use 加入的解析器 -> 第二次 -> ...`。每个 `Use` 追加一个子步骤（各 PipelineBuilder 的 `Build()` 倒序折叠 `_components`）。构造 `ModelBuilder` 时每个管道都自动注入一个默认实现（`DefaultTypeAnalyzer`/`DefaultTypeMemberAnalyzer`/`DefaultProxyTypeGenerator`/`DefaultComplementConfigurator`）（ModelBuilder.cs:117-133, 507-563）。

> `GeneratePipeline()` 会统计 `Obase.Odm.Annotation.AnnotatedMemberAnalyzer`、`Obase.Odm.Annotation.AnnotatedTypeAnalyzer`、`Obase.LogicDeletion.*`、`Obase.MultiTenant.*` 等官方构件出现次数，**同一构件重复注册会抛 `ArgumentException`（不能在管道中多次注册X）**（ModelBuilder.cs:515-562）。

### 7.2 完整性检查

```csharp
public void HasIntegrityCheck(bool integrityCheck);   // 默认 true，不调用即执行检查
```

设置为 `false` 会跳过序列化模型与对象数据模型两处 `IntegrityCheck`（ModelBuilder.cs:272-281, 413-422）。默认策略下检查失败抛 `IntegrityCheckFailException`，序列化模型错误带 SODM 前缀、对象数据模型错误带 ODM 前缀。

### 7.3 ODM 验证器

```csharp
public abstract class OdmValidator
{
    public ValidationResult Validate();                          // 内部 new ModelBuilder(null) → CreateModel → HasIntegrityCheck(true) → Build()
    protected abstract void CreateModel(ModelBuilder modelBuilder);
    public class ValidationResult { public bool IsValid { get; } public string Message { get; } }
}
```

不连数据库即可校验模型：验证通过时 `Message` **等价于** `ObjectDataModelViewer.GetFullObjectDataModelMappingView(model)` 的输出（完整映射关系视图）；失败时是逐类型的完整性检查错误清单（OdmValidator.cs:24-59）。官方文档见 `Obase进阶使用/Obase如何验证对象数据模型_dotNet.md`。

> **版本分界**：6.6.0 起 `ValidationResult` 另有 `Model`（建成的模型）、`Configuration`（配置项快照）两个只读属性与 `ToString()` 的 JSON 摘要，见 §7.4；6.5.x 及更早**只有** `IsValid`/`Message`，要审阅配置项或模型请走 §7.5。

### 7.4 建造器内部状态：配置项快照与 `OdmValidator` 的公开访问器（**6.6.0 起**）

`ModelBuilder` 的配置项字典本身仍是私有的，但 6.6.0 起提供了**公开只读访问器与快照**，不需要反射：

```csharp
// ModelBuilder（Obase.Core.Odm.Builder）
public IReadOnlyDictionary<Type, StructuralTypeConfiguration> TypeConfigurations { get; }
public IReadOnlyList<AssociationConfiguratorBuilder> ImplicitAssociationConfigurators { get; }
public IReadOnlyCollection<Type> IgnoredTypes { get; }
public IReadOnlyList<TypeConfigurationRegistration> ConfigurationRegistrations { get; }
public ModelConfigurationSnapshot CreateConfigurationSnapshot();   // 一次性冻结当前状态

// ModelConfigurationSnapshot（快照内容与上面四个集合一致，另含 Registrations）
public IReadOnlyList<TypeConfigurationRegistration> Registrations { get; }

// TypeConfigurationRegistration
public Type ClrType { get; }     // Association() 块为 null
public string Entry { get; }     // "Entity" / "Complex" / "Association" / "Association()"
public int Sequence { get; }     // 从 1 起的登记顺序

// OdmValidator.ValidationResult（6.6.0 起）
public ObjectDataModel Model { get; }                      // Build 成功才有，完整性检查失败时为 null
public ModelConfigurationSnapshot Configuration { get; }   // 无论成败都有（Build 之前就已快照）
public override string ToString();                         // 结构化 JSON 摘要，字段见下
```

`ValidationResult.Configuration` 的意义：`IsValid = false` 时也能审阅配置——完整性检查只报"已声明元素不自洽"，而"重复配置、后写覆盖、配了又被 Ignore"这些问题它根本不报，往往同时存在。

**`ValidationResult.ToString()` 输出的 JSON 摘要（6.6.0 起）**——`Validate()` 的返回值直接 `Console.WriteLine(result.ToString())` 就是一段带缩进的 JSON，字段固定、不会抛异常（缺失分支为 `null`）：

| 字段 | 内容 |
|---|---|
| `isValid` / `message` | 与两个属性相同；`message` 只给首行（超过 200 字符截断），多行时附 `…（共N行）` |
| `model` | `types` / `entityTypes` / `complexTypes` / `associationTypes` / `elements` / `associationReferences` 六个计数；完整性检查失败时为 `null` |
| `configuration` | `typeConfigurations` / `registrations` / `implicitAssociationBlocks` / `duplicateImplicitAssociations` / `ignoredTypes` / `ignoredAndConfigured` |
| `issues` | 按「完整性检查未通过 → 重复登记 → 入口混用 → 隐式关联重复 → 配置被忽略覆盖 → 孤儿关联型」顺序汇总的字符串数组，无问题为 `[]` |

`issues` 正好覆盖 `delivery-report.md` ③-quater 要查的五类问题：**6.6.0 起先用 `ToString()` 扫一遍，再回到 ③-quater 的脚本定位到具体类型/端标签**（摘要只给数量与标签，脚本才给出到底哪个类型、哪几个端）。

由此决定的几个"不报错"的行为（详细实测见 `inference-and-validation.md` §10.6）：

| 调用 | 实际行为 |
|---|---|
| `Entity<T>()` / `Complex<T>()` / `Association<T>()` 对同一类型调两次 | 键已存在且泛型匹配 → **返回同一个配置实例**（所有设置后写覆盖先写）；泛型不匹配 → 新建并**覆盖**字典项，先前那份整个丢弃 |
| `Association()` | **每次都新建**建造器并入内部列表；`Build()` 逐块建关联型，**没有跳过重复的分支**。同端标签多块不一定是错：两个类之间多个不同引用属性必须写多块（`advanced-configs-modeling.md` §2）；只有出现 0 引用的隐式关联型（孤儿）或把同一关系两个方向拆成两块才是冗余/写错 |
| `Ignore<T>()` 之后再 `Entity<T>()` | `Ignore` 已移除配置，`Build()` 开头还会再移除一次 → 后面那份配置静默失效 |

`FindImplicitAssociationConfigurationBuilder(endsTag)` 返回的是列表里**第一个**端标签匹配的建造器，但实测重复块中**生效的是后写的那个**——不要用它判断"谁最后生效"，要用 `ImplicitAssociationConfigurators` 按 `EndsTag` 分组查出"写了几个"。

**`Registrations` 是判断"重复配置"的唯一依据**：`TypeConfigurations` 里每个类型只有一个配置项，被覆盖的那份已经丢弃，只能从登记序列里看出来（同一 `ClrType` 多条，或 `Entry` 序列出现 `Entity -> Association` 这类跨入口变化）。

> **`issues` 与 `duplicateImplicitAssociations` 只是线索**：它们按 `EndsTag` 分组统计隐式关联块，两个类间合法的多条隐式关系也会被计入（见 `delivery-report.md` ③-quater）；孤儿检查也没有区分隐式与显式关联型，未被导航的显式关联型同样会被 `ToString().issues` 列为「孤儿关联型」。是否真冗余要回到模型：逐个看 `ImplicitAssociation_*` 被多少实体导航引用、显式关联是否业务上需要被导航。孤儿隐式关联型也可能来自「推断建出但未被使用」（如某导航属性随后被自定义 `Attribute(...)` 覆盖），不一定是显式重复块，需回查模型与配置来源。

`AssociationConfiguratorBuilder.EndsTag` 也是公开属性，**端数 < 2 时也能取到**（不抛异常），正好用于按标签分组找重复块。

检查脚本见 `delivery-report.md` ③-quater。

### 7.5 目标项目是 6.6.0 之前时，怎么审阅配置项与模型

6.5.x 及更早版本没有 §7.4 的那些成员（`ValidationResult` 只有 `IsValid`/`Message`，`ModelBuilder` 的 `TypeConfigs` 是私有属性、没有快照方法）。**判版本**：读目标工程 `.csproj` 的 `<PackageReference Include="Obase.Core" Version="..." />`，或 `dotnet list package | Select-String Obase.Core`；`6.6.0` 及以上走 §7.4，否则按下面三级做，**由重到轻**。

**① 代码层核对（最可靠，任何版本都能做，推荐先做这个）**

重复配置本来就写在 `CreateModel` 的源码里，直接在源码上数：

```powershell
# 列出配置调用：排除 obj/bin 与注释，匹配带命名空间限定的泛型实参
Get-ChildItem -Recurse -Filter *.cs |
  Where-Object { $_.FullName -notmatch '\\(obj|bin)\\' } |
  ForEach-Object {
    $inBlock = $false; $n = 0
    foreach ($raw in Get-Content $_.FullName -Encoding utf8) {
      $n++; $line = $raw
      if ($inBlock) { if ($line -match '\*/') { $line = $line -replace '^.*?\*/', ''; $inBlock = $false } else { continue } }
      $line = $line -replace '/\*.*?\*/', ''
      if ($line -match '/\*') { $line = $line -replace '/\*.*$', ''; $inBlock = $true }
      $line = $line -replace '//.*$', ''
      if ($line -match '\.(Entity|Complex|Association)<[\w\.]+>\(|\.Association\(\)|\.Ignore(?:<[\w\.]+>)?\(') {
        '{0}:{1}: {2}' -f $_.Name, $n, $Matches[0]
      }
    }
  }
```

> **不要直接用会命中注释行的简单正则**：存量配置常保留大量被 `//` 注释掉的旧方案，把注释算进来会凭空多出"重复登记"；同样，`Entity<\w+>` 匹配不到 `Entity<Obase.X.Role>` 这种带命名空间限定的实参。输出后按 `using` 别名还原为完全限定名再判重。完整类型名以运行时/快照和 `using` 声明为准。

逐条核对三件事，命中即写进报告的 ③-quater：

1. 同一个类型（`Entity<X>()`/`Complex<X>()`/`Association<X>()`）**只允许出现一次**；出现两次以上，后面那次的所有设置覆盖前面（表名、主键、映射以**最后一次**为准）。
2. 同一个类型**只能由一个入口**配置；出现 `Entity<X>()` 与 `Association<X>()` 并存，说明先写的那份**整个被丢弃**（最终类别以后写的为准）。
3. `modelBuilder.Association()` 块：同一组端类型每多一块都会生成一条独立隐式关联型。**不能只凭"同端类型出现多块"判重复**——两个类之间存在多个不同引用属性时，本来就要写多块（`advanced-configs-modeling.md` §2，全部被各自导航引用=合法多条关系）；只有出现未被任何实体导航引用的隐式关联型（孤儿），或两块实际是同一关系的两个方向（应合并为一块、两端都绑定）时，才是冗余/写错。6.5.x 用第 ③ 步的模型引用计数确认。

另外把 `.Ignore(` 清单与上面的配置调用对照：`Ignore<T>()` 之后再配 `T` 的，配置**等于白写**（`Ignore` 当场移除已注册项，`Build()` 开头还会再移除一次）；属性级 `Ignore(p => p.X)` 与显式 `AssociationReference(p => p.X)` 并存时，关系仍在模型里（由显式绑定决定），`Ignore` 抑制的是该属性的默认推断，可能是避免推断出错误目标的有意配置；不要当成丢关系，也不要未经复验就删除 `Ignore`（实测删除后可能多出推断生成的孤儿关联型）。报告里要写明「按代码层核对（6.5.x 无快照 API）」，并给出文件名与调用行号。

**② 反射读私有成员（6.5.x 与 6.6.0 的这些成员同名，可复用同一套代码）**

6.5.x 的 `ModelBuilder` 私有成员与 6.6.0 相同：`_typeConfigs`（已登记的配置项字典）、`_associationConfiguratorBuilders`（隐式关联建造器列表）、`_ignoredTypes`（忽略名单）。在 `CreateModel` 末尾（`Build()` 之前）反射读出：

```csharp
//需 using System.Collections; using System.Linq; using System.Reflection; using Obase.Core.Odm.Builder;
var typeConfigs = (IDictionary)typeof(ModelBuilder)
    .GetProperty("TypeConfigs", BindingFlags.Instance | BindingFlags.Public | BindingFlags.NonPublic)
    ?.GetValue(modelBuilder);
var builders = (IEnumerable)typeof(ModelBuilder)
    .GetField("_associationConfiguratorBuilders", BindingFlags.Instance | BindingFlags.NonPublic)
    ?.GetValue(modelBuilder);
var ignored = (IEnumerable)typeof(ModelBuilder)
    .GetField("_ignoredTypes", BindingFlags.Instance | BindingFlags.NonPublic)
    ?.GetValue(modelBuilder);

// 隐式关联块：按端标签分组（EndsTag 是 6.6.0 才有的公开属性，6.5.x 只能自己拼类型名）
// 注意 GenerateEndsTag() 在端数 < 2 时抛「隐式关联端的数量不能少于2」，先看 EndCount
```

- 6.5.x **没有** `AssociationConfiguratorBuilder.EndsTag` 公开属性，用 `EndsTag` 分组的写法不成立；只能「按端类型集合」自己分组（`GenerateEndsTag()` 内部就是端类型名串联），或直接读模型里的关联型名称（`ImplicitAssociation_A_B<>1` / `<>2` 的编号）。
- `_typeConfigs` **在 `Build()` 之前可能为 null**（懒初始化），判空后再遍历。
- 两个集合都是当前状态，**看不出被覆盖的历史**：`Entity<X>()` 调两次最终只有一条，所以「重复调同一入口」这一项**只能靠 ① 的代码层核对**。

**③ 自行 Build 后遍历模型（只在需要查孤儿关联型时用）**

6.5.x 的 `Validate()` 建完模型就丢弃，拿不到 `ObjectDataModel`。可以复用自己验证器里的 `CreateModel` 手动建一次（**不要再调 `Validate()`，否则同一个 builder 会被建两遍**）：

```csharp
public class MyOdmValidator : OdmValidator
{
    protected override void CreateModel(ModelBuilder modelBuilder) { /* 原有配置 */ }

    // 6.5.x 下自己建一遍模型用于审阅（6.6.0 起直接用 Validate().Model 即可）
    public ObjectDataModel BuildModel()
    {
        var builder = (ModelBuilder)Activator.CreateInstance(typeof(ModelBuilder),
            BindingFlags.Instance | BindingFlags.NonPublic, null, new object[] { null }, null);
        CreateModel(builder);
        builder.HasIntegrityCheck(true);   // 与 Validate() 一致；想跳过检查可传 false
        return builder.Build();
    }
}
```

拿到模型后查孤儿隐式关联型：`model.Types.OfType<AssociationType>()` 里，没有任何实体型 `Elements.OfType<AssociationReference>()` 指向、且 `ClrType.Name.StartsWith("ImplicitAssociation_")` 的那些（注意关联引用在 `Elements` 里，不在 `Attributes` 里）。未被引用的**显式**关联型单独列出供业务确认，不要混入孤儿隐式关联型；同端标签有多个隐式关联型时，逐个统计被引用次数来判断是合法多条关系还是重复。

> 三级做法都做完后，报告里统一写「按代码层核对（6.5.x 无快照 API）」，并把 ①②③ 的命中合并进 ③-quater 冗余配置清单。若目标项目**准备升级到 6.6.0**，可以在报告里建议升级后用 §7.4 的机械审计复跑一遍——两条路查出来的项应当一致，不一致说明漏了。

## 8. 易错清单

1. `Association()` 每次返回全新的隐式关联建造器；`AssociationEnd<T>()` 每次调用**新增一个端**。把两条隐式关联写到同一变量上，两边的端会累加到**同一个关联型**里（端数、端标签、映射表全都出错）；把同一个端连写两遍 `AssociationEnd<X>()` 也会得到两个端——同一个端要配多次必须复用第一次的返回值。
2. 隐式关联至少需要两个关联端才能建成；只调一次 `AssociationEnd` 会在 `Build()` 时抛 “隐式关联端的数量不能少于2”。
3. `HasKeyIsSelfIncreased(true)` 对联合主键无效：完整性检查直接报 “主键是联合主键,不能配置为自增”。
4. 自增主键类型必须是 `short/int/long/ushort/uint/ulong`；`string` 主键配自增会报错，且 `string` 主键也不会被自动推断为自增。
5. 唯一主键是 `int`/`long` 且你没显式调用 `HasKeyIsSelfIncreased` 时，框架**自动**置为自增；不想要自增必须显式传 `false`。
6. 主键必然不可空：`HasNullable(true)` 配在主键上无效，映射阶段主键字段被强制 `nullable = false`。
7. 主键属性必须有取值器和设值器（或出现在构造函数中），否则完整性检查报 “键属性…没有设值器/取值器”。
8. 延迟加载必须 `virtual`：引用元素启用 `HasEnableLazyLoading(true)` 但属性未声明 `virtual` 时，完整性检查报 “无法生成延迟加载代理”。
9. 关联引用延迟加载会放大性能问题：对集合内每个元素访问延迟加载属性都会各自触发一次加载（N+1）。
10. 隐式关联（恰好 2 个端）在建模时被判定为 `Visible = false`，其所有关联端的延迟加载会被**强制关闭**（ObjectTypeConfiguration.cs:372）。
11. `ToTable` 与伴随端推断出的表名冲突时，隐式关联 `Build()` 抛 `ArgumentException`（表名不一致）。
12. `AsCompanion(true)` 是互斥的：设置某端为伴随端会把此前设置的伴随端改回 `false`，先前那条配置静默失效。
13. 结构化类型的 `HasConstructor` 每次调用**覆盖**前一次配置；`HasNoticeAttributes()` 无参版会覆盖有参版设置的属性列表。
14. **6.6.1 起**只有一个 `HasValueGetter` 委托重载 `HasValueGetter<TProperty>(Func<TStructural, TProperty>)`：单值与多重性元素共用，多重性元素返回非集合类型（字符串也算非集合）时抛 `ArgumentException`；**6.5–6.6.0** 则有两个委托重载且不能混用：单值重载在元素具多重性时抛异常、集合重载在元素不具多重性时抛异常，因此旧版本的多重关联引用不要直接写 `HasValueGetter(p => p.Refs)`，改用 `IValueGetter`（如 `DelegateValueGetter`）或反射成员。
15. 字段型取值器的可枚举性必须与元素多重性一致，否则抛 “与目标的多重性不一致”。
16. 属性名与关联端名传入后首字符会被强制大写，`Attribute("id", ...)` 与 `Attribute("Id", ...)` 落到同一个配置项；但 `AssociationEnd<TEnd>(string name)` 先用原始大小写做 `GetProperty` 查找，传小写名会直接抛异常。
17. 序列化属性必须**先**设取值器/设值器，**再** `UseSerializer`；顺序反了在取值/设值时抛 `ArgumentNullException`。
18. 序列化 `Attribute(string name, Type valueType)` 只接受 Obase 基元类型，传其他类型直接抛 `ArgumentException`。
19. **关联引用必须配在关联端上；左端/右端是内部字段，配置时不必也不该设置**
    `EntityTypeConfiguration<T>`（及其基类 `ObjectTypeConfiguration<,>`、`StructuralTypeConfiguration<,>`）**没有 `AssociationReference` 方法**。它只存在于两个关联端配置类上：显式关联端 `Builder\AssociationEndConfiguration.cs:352,375,400`、隐式关联端 `Builder\ImplicitAssociationConfigor\AssociationEndConfiguration.cs:1367,1410`。隐式关联端**多一个**带泛型参数的重载 `AssociationReference<TReferred>(string name, bool isMultiple)`（`:1367`），「隐式关联显式化」用的就是它。正确写法：`隐式关联建造器.AssociationEnd(p => p.Product).AssociationReference("Categories", true)`。
    **`TReferred` 是"被引对象组成的元组类型"，不是关联型**：源码把它送进运行时配置类的类型实参 `typeof(AssociationReferenceConfiguration<,>).MakeGenericType(typeof(TEntity), typeof(TReferred))`（`:1381`），方法注释（`:1356-1360`）亦同；关联型由配置项的 `AssociationTypeFunc` 委托单独给出（`Builder\AssociationReferenceConfiguration.cs:202-216`）。表达式重载里这个类型参数叫 `TAssociation`，语义相同。因此该泛型实参**只影响配置项的类型实参**，不决定关联引用指向哪个关联型，写不写都不改变语义。
    **左端/右端是框架内部字段，配置关联引用时不需要、也没有合适的地方去设置它们。**

    - **它们是什么**：`AssociationReference` 模型对象上的两个内部字段，用途是把「实体上的导航属性」与「关联型上的关联端」对上号，完整性检查据此校验这条引用指向的端是否存在。属于框架内部约定，不是给使用者调的旋钮。
    - **为什么没有入口**：`HasLeftEnd` / `HasRightEnd` 只声明在 `IAssociationReferenceConfigurator`（`Builder\IAssociationReferenceConfigurator.cs:29,36`）上，而公共类 `AssociationReferenceConfiguration<TEntity>` 里是 **`internal` 方法 + 显式接口实现**（`Builder\AssociationReferenceConfiguration.cs:182,193`），`LeftEnd` / `RightEnd` 属性同样是 `internal`。`AssociationReference(...)` 返回的正是这个公共类 → **链式调用编译不过**（`CS1061`）。
    - **这些 `I*Configurator` 接口是给建模管道用的**，用于对配置项做某些特定修改；公共类用显式接口实现来满足它们，本身就是**有意的隔离**——接口走管道，类给使用者。所以"强转能调到"是管道留的通道，**不是给你的入口，常规配置一律不考虑**。
    - **正确做法：什么都不写**。`AssociationReference(...)` 创建配置项时自动把**左端名设为本端名**（`Builder\AssociationEndConfiguration.cs:470`、`ImplicitAssociationConfigurator\AssociationEndConfiguration.cs:1395`），右端名依据关联型端数与多重性推断。6.5.5 实测（`Order.Items` → 显式关联型 `OrderItem`）：只写 `AssociationEnd(p => p.Order).HasMapping(...).AssociationReference(p => p.Items)`，结果 `LeftEnd=Order`、`RightEnd=Goods`，`Build` 通过。
    - **强转接口硬设是反模式**（6.5.5 实测）：接口是 public，所以 `((IAssociationReferenceConfigurator)ar).HasLeftEnd("BadName")` 能编译能执行，但只会把模型改坏——`HasLeftEnd` 设错名报 `[ODM]X的关联引用Items的左端BadName无法与关联端的名字相匹配,请检查关联端的名称和左端名称是否一致.`；`HasRightEnd` 设错名则 **`Build` 直接通过**，`RightEnd=BadName` 静默留在模型里（右端一致性只对隐式关联检查）。**改了只会出错或埋雷，不改永远正确。**
    - **看到报错提到"左端/右端"怎么办**：不要去设置它们（没有入口、也不该设）。报错文案里出现"左端/右端"只是内部诊断，修复动作永远落在**关联端、关联型、实体化判定**三个层面，见 `inference-and-validation.md` §10 第 6~8 条。
    验证：已用实际包实测——`entity.AssociationReference("X", true)` 报 `CS1061: "EntityTypeConfiguration<T>" 未包含"AssociationReference"的定义`；改为关联端上的 `AssociationReference<ProductCategory>("Categories", true)` 后 `OdmValidator.Validate()` 返回 `IsValid = true`，映射视图确认关联引用均指向关联型 `ProductCategory`。
    依据：上列源码文件与行号；`ChangeLogs` 中各版本变更记录中未见 `AssociationReference` 相关调整记录，即该 API 在此版本区间未变。文档现已在关联端配置一节写明「这组方法只在关联端上提供,实体型配置上没有AssociationReference方法」，并在「隐式关联显式化」示例中注明该泛型参数是元组类型。
    追加实测（反射遍历 `EntityTypeConfiguration<>` 的公开实例方法）：名字含 `Reference` / `Association` 的公开方法**一个都没有**。所以"实体型上第二条指向同一显式关联型的引用"**只能**从关联侧绑：`modelBuilder.Association().AssociationEnd<实体型>()...AssociationReference<关联型>("属性名", isMultiple)`。已验证这种做法 `Build()` 通过，且与属性声明顺序无关。

20. 序列化 `HasParameter(..., needStorage: true)` 时 `valueType` 必须是 Obase 基元类型；参数必须按构造函数顺序逐个配置，个数超限或类型不匹配（且无 `valueConvert`）会抛 `ArgumentException`。
21. 具体类型判别器要配在**所有需要把子类混合查出的类型**上（根类型和每个中间基类）；判别字段名与基类不一致会抛异常，判别值只接受 `string/short/int/long`。不配判别器会使用默认的 `ConcreteTypeDiscriminator`，而不是报错，因此配错时往往表现为查出的子类类型不对。
22. **集合抽象类型（`IReadOnlyList<T>` / `IEnumerable<T>`）作引用属性时，推断能建出关联端、却建不出关联引用；补救办法是显式自关联 + `AssociationReference`**
    反射建模判"多重"看 `PropertyType.GetInterface("IEnumerable") != null`、取元素类型按 `IsArray ? GetElementType() : GenericTypeArguments[0]`（`Utils.cs:181-203`），所以 `IReadOnlyList<District>` 也能推出"一对多的 District 端"；但回到关联引用这一步找"属性类型对应的关联型"时，属性类型本身不是已注册的结构化类型，`EntityTypeConfiguration.CreateReferenceElement` 抛 `无法为{类型}的属性{名}配置关联引用,请检查是否为此属性关联引用对应的关联型(如已存在相同关联端的其他引用或此属性的类型未被配置为显式关联型).`。只有 `T` / `List<T>` / `T[]` 能自动成关联引用。
    **正解**：自关联一律手写——建一条 `modelBuilder.Association()` 的自关联，两个端各 `HasMapping` 一次，并分别 `AssociationReference(p => p.单值引用)` / `AssociationReference(p => p.集合引用)`。抽象集合只是"不手写必然失败"的一种；`List<T>` / `T[]` 这类能推断的形态同样要手写。实测：`District`（`Superior` + `IReadOnlyList<District> Subordinates`）、`Category`（`Parent` + `List<Category> Children`）、`DisplayCategory` 三个自关联都这样建成并通过 `OdmValidator`。
    **`T[]` 与 `List<T>` 完全同等待遇**：把 `Subordinates` 写成 `District[]`，同一段四步配置 `IsValid = true`、2 条关联引用、`SuperiorCode` 列一致（实测）。不写自关联时数组抛的是 `已存在相同关联端标签的关联引用`（`EntityTypeConfiguration.cs:397-401`，两条引用的端标签相同），**同样只是"没手写"的信号，不是"数组类型不受支持"**——数组在 `Utils.GetIsMultiple` 里走 `IsArray ? GetElementType() : GenericTypeArguments[0]`，与 `List<T>` 同一条分支（`Utils.cs:181-203`）。
    两个细节：(a) **漏写 `AssociationReference` 时两个端会绑定同一条引用**，集合那条落空、仍报上面的异常；(b) `AssociationReference` 的形参是 **`out PropertyInfo`**，不能接 lambda 链式调用（`CS1503`），必须先把端存进变量再分两行写。
    **只有指不到关联型的引用才 `Ignore`**：属性指向接口（`IBuyer`）或结构体时没有可绑定的端，`Ignore` 是唯一出路；而 `Permission.Parent` + `IReadOnlyList<Permission> Children` 属于自关联，**实测同一段写法即可通过**（`Parent`→`Code`、`Children`→`ParentCode`），不要误判成"绑不明白"。
    依据：`EntityTypeConfiguration.cs:390-393`（异常）、`DefaultTypeMemberAnalyzer`（端推断）；完整实测（含自关联成功版与 `Ignore` 兜底版）见 `worked-examples.md` 范例九与 `inference-and-validation.md` §6 关联引用推断表下的说明。
23. **显式关联型也能用 `HasConstructor(ConstructorInfo).Map(...).End()` 配构造参数**，与实体型完全同构（定义在同一基类 `StructuralTypeConfiguration<TStructural,TConfiguration>` 上）。
    这一点容易被误判为"只有实体型能用"，进而把本该是显式关联型的"关系型"类错误地改判成"实体型 + 联合主键"。
    实测：把只有 `protected Xxx(int, long)` 构造的关系型类建成显式关联型，`Association<T>()` → 两端 `AssociationEnd` + `HasMapping` → `ToTable` → `HasConstructor(Ctors.Get<T>(typeof(int), typeof(long))).Map(p => p.主键1).Map(p => p.主键2).End()`，`OdmValidator.Validate()` 返回 `IsValid = true`；带"多维端"（某个端有多个主键）时同样通过。
    **判据**：能否配构造参数**不构成**改判类型的理由；只有领域语义（这个类自己就是别的关联的端、或它有自己的标识与生命周期）才是。

24. **同一个类型重复配置：一律静默覆盖，不报错**
    `Entity<T>()` / `Complex<T>()` / `Association<T>()` 对同一类型调两次，第二次返回的是**同一个配置实例**（实测 `ReferenceEquals` 为 `True`），因此 `ToTable`、`HasKeyAttribute`、`Attribute(...).ToField(...)` 全是"后写覆盖先写"；若两次用的是**不同入口**（`Entity<X>()` 后又 `Association<X>()`，或反过来），则是新建一个配置项覆盖字典项，先写那份整个丢弃（`ModelBuilder.cs:158-171/177-191/198-212`、`:927-930`）。
    `modelBuilder.Association()` 块写重了则是另一种后果：每次 `Association()` 都新建建造器、`Build()` 逐块建关联型，**模型里会多出孤儿隐式关联型**（实测重复块同端标签：先写的被实体导航引用 0 次，后写的被引用 2 次）；开启结构映射时这条孤儿仍会被补外键列、建索引。**但要区分**：两个类之间多个不同引用属性必须写多个块（`advanced-configs-modeling.md` §2），全部被各自导航引用时是合法多条关系，不能仅凭端标签重复就删除；同端标签多块且每个 `ImplicitAssociation_*` 都被引用 → 合法，只有 0 引用/描述同一关系两个方向的块才是冗余。
    这两类都**不会**触发完整性检查（`IsValid` 照样 `true`），检查脚本见 `delivery-report.md` ③-quater；报告格式见 `post-generation-checklist.md` D5。**写配置时每个类型只从一个入口配一次、`Association()` 按端标签唯一，是最省事的规避办法。**

## 9. 与文档的出入

> **以下内容文档与源码有些许差别**，逐条为「文档说法 / 源码事实 / 依据」，源码优先。
> **源码核对基线：已复核至 6.5.5**（`Src/Obase/Directory.Build.props` 的 `<PackageVersion>`），
> 版本变更依据 [Obase4DotNet 仓库](https://github.com/lechengruangong/Obase4DotNet) 的 `ChangeLogs/6.5.0.md` ~ `ChangeLogs/6.5.5.md`。
> **文档核对基线：ObaseDoc 现行 `main` 分支**（2026-10 复核）。

> **说明**：本节逐条核对官方文档
> [ObaseDoc](https://github.com/lechengruangong/ObaseDoc) 现行版本，含源码文件名与行号。
> 需要复核时请直接查上面的仓库，不要依赖本机路径。

1. **关联端 `HasMapping` 的第一参数文档措辞比源码实际校验更严**
   文档：“第一个参数为与主键对应的属性名称……完整性检查会进一步要求实体型的每一个主键属性都应有且仅有一个映射”（`Obase基础知识/Obase的对象数据模型配置建造器Api_dotNet.md` 关联端配置一节）。
   源码：`HasMapping` 只校验该名称在端实体类型上**存在同名属性**，不校验它是不是主键；真正要求“每个主键属性都应有且仅有 1 个映射”的是完整性检查 `AssociationType.IntegrityCheck`，报错文案为“标识属性…应有且仅有1个映射”。
   影响：把非主键属性名传给 `HasMapping` 时调用不会报错，直到完整性检查才报“标识属性…应有且仅有1个映射”。
   依据：`Builder\AssociationEndConfiguration.cs:117-131`、`Builder\ImplicitAssociationConfigor\AssociationEndConfiguration.cs:724-736`。

2. **`ModelBuilder` 的非泛型入口与查配置方法**
   文档：`ModelBuilder` 的类型注册入口只列了"按程序集注册 / 按类型集合注册"与 `Ignore<T>()`，加上泛型的 `Entity<TEntity>()`、`Association<TAssociation>()`、`Complex<TComplex>()`。
   源码：另有非泛型的 `Entity(Type)`、`Association(Type)`、`Complex(Type)`（返回 `IEntityTypeConfigurator` / `IAssociationTypeConfigurator` / `IStructuralTypeConfigurator`，与泛型方法共享同一配置项），以及 `FindConfiguration(Type)`、`FindImplicitAssociationConfigurationBuilder(string)`、`ExistSerializationEntityConfiguration(Type)`、`HasDefaultStorageSymbol(StorageSymbol)`。
   依据：`Builder\ModelBuilder.cs:156, 196, 230, 675, 686, 697, 726, 737-838`。
   注：这条不是文档写错，而是这几项文档里没有；手写配置用泛型入口即可，非泛型入口主要供建模管道与工具使用。**本 Skill 的类型一律逐个注册**，不使用按程序集/按类型集合批量注册的入口（理由见 §0.1）。

3. **`HasConcreteTypeSign` 的取值限制只写在错误速查文档里**
   文档：配置建造器一节写“第一个参数为此类型的判别字段的值，与类型一一对应”；值类型限制与 `HasConcreteTypeDiscriminator` 的前置依赖写在《Obase的对象数据模型完整性检查与错误速查》的报错表中，配置建造器一节未交叉引用。
   源码：只有一个参数 `object value`；值为 `null` 抛 `ArgumentNullException`，类型不是 `string/short/int/long` 抛 `ArgumentException`，且要求基类已用 `HasConcreteTypeDiscriminator` 配好判别字段。
   依据：`Builder\StructuralTypeConfiguration.cs:1246-1265`。

4. **取值器/设值器的内部不覆盖重载**
   文档：公共配置面已列全（取值器 7 条、设值器 7 条），并说明“建模管道内部还使用一组不覆盖的重载……一般不直接在业务代码中调用”。
   源码：公共配置面上这两类方法确实各 7 条；建模管道内部另有覆盖式重载，业务代码不需要接触。
   依据：`Builder\StructuralTypeConfiguration.cs`、`ModelBuilder.cs` 的相关扩展方法。
   注：按文档使用即可，本条只用于回答“为什么工具里偶尔能看到别的方法”。

5. **变更通知开关与变更通知属性的默认值**
   文档：写明了 `HasNotifyCreation`/`HasNotifyDeletion`/`HasNotifyUpdate` 三个开关默认均为 `false`（即默认不发送通知），也说明了 `HasNoticeAttributes` 有参会校验属性名、无参会覆盖有参设置的属性列表；`NoticeAttributes` 未配置时为空集合这一点文档里没有。
   源码：三个开关与 `NoticeAttributes`、`VersionAttributes` 默认均为 `null`/`false`；`HasNoticeAttributes(List<string>)` 先校验每个名称在该类型上存在（不存在抛 `ArgumentException`），无参 `HasNoticeAttributes()` 把该类型全部属性加入并覆盖前一次设置。
   依据：`Builder\ObjectTypeConfiguration.cs:36-61, 86-119, 216-239`。

6. **`AssociationReference` 的 `out` 形参没有在文档里体现**
   文档：`AssociationReference(Expression<Func<T, object>>, …)` 之类，看起来可以直接接 lambda 并链式调用。
   源码：除了接受表达式的重载外，还有一个 **`AssociationReference(out PropertyInfo propertyInfo)`** 的重载；当 lambda 能同时匹配多个重载时，编译器可能解析到 `out` 那一条，于是 `end.HasMapping(...).AssociationReference(p => p.X)` 报 `CS1503: 参数 1: 无法从"lambda 表达式"转换为"out System.Reflection.PropertyInfo"`。
   依据：实测——自关联配置里 `AssociationEnd<District>()` 之后直接写 `HasMapping(...).AssociationReference(p => p.Superior)` 编译不过；**先把端存进变量、再单独一行调用**即可。
   注：这条会直接影响自关联的写法，见 `worked-examples.md` 范例九与 `configuring.md` 的「③ 自关联」。

---

### 9.1 已消除的出入（留档，不再作为差异项）

> 这些条目**曾经**是「文档与源码不一致」，官方文档更新后已对齐，故从上面的清单移出。保留记录是为了避免下次复核时误以为遗漏。

| 原条目 | 当时的出入 | 现状 |
|---|---|---|
| `OdmValidator` 的 `Message` 是完整映射视图 | 《完整性检查与错误速查》只讲报错文案，没提 `IsValid == true` 时 `Message` 是完整映射视图 | **已对齐**：官方《Obase如何验证对象数据模型》（`Obase进阶使用/Obase如何验证对象数据模型_dotNet.md`）已单列「验证结果」一节，明确写出「验证通过时 `IsValid` 为 true，`Message` 内是此对象数据模型的完整映射关系视图，内容与 `GetFullObjectDataModelMappingView` 返回的相同」，并给出节选示例 |

> 实用要点不随条目移除而失效：交付前的人工核对就读 `Message`，见 `inference-and-validation.md` §8 末尾与 `delivery-report.md`「交付时要报告什么」②。

---

> 本节只记**与文档有出入**的部分；完全一致的内容不重复列举。发现新的出入时，请按同样的格式补在末尾。
