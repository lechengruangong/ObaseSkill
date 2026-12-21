# 审阅已有配置（review 模式）

> 本文件是 `SKILL.md` 中审阅任务的完整流程（R1–R6）。当任务是审阅或修复一份**已有的** `CreateModel`（含拆在多个静态类里的配置）时走本文件；从领域类生成配置的任务跳过本文件。审阅结论必须基于实际运行结果与源码证据，**不要把"静态读了一遍"写成"验证通过"**。

### 审阅已有配置（review 模式）

当任务是审阅或修复一份**已有的** `CreateModel`（含拆在多个静态类里的配置）时走本节；从领域类生成配置的任务跳过本节。审阅结论必须基于实际运行结果与源码证据，**不要把"静态读了一遍"写成"验证通过"**。

**R1. 编译并锁定包版本。** 目标项目 `dotnet build` 必须成功（第 0 步）；从 `.csproj`、`Directory.Packages.props` 或 `obj/project.assets.json` 记录 `Obase.Core` 及各 Obase 扩展包（如 `Obase.LogicDeletion`）实际解析到的版本，据此决定走下面 6.6.0 还是 6.5.x 路径（`references/api-reference.md` §7.3–§7.5）。

**R2. 先做全版本通用的代码层审计（跨文件、去注释、按完全限定名）。** 不要先跑一次 `Validate()` 就下结论：
- 扫描 `CreateModel` 直接或间接调用的**全部**配置源文件，列出所有 `Entity<T>()`、`Complex<T>()`、`Association<T>()`、`Association()`、`.Ignore(...)`、`Ignore<T>()`，记录**文件:行号**与顺序；
- **剔除注释**：`//` 行注释与 `/* ... */` 块注释里被注释掉的旧方案不是配置（真实存量配置里很常见）；
- **类型按完全限定名比较**：泛型实参可能写成 `Obase.X.Role`，也可能通过 `using` 别名或 `using static` 写成短名；同一短名在不同命名空间可能是两个完全不同的类型。只按短名比较会误判重复或漏判。借助 `using` 别名声明把短名还原为完全限定名；
- 先找出：同一 ClrType 多次登记、跨入口混用、同类型互相矛盾的设置（例如同一类型先 `HasKeyIsSelfIncreased(false)` 后又 `(true)`，最终以后写为准）、属性级 `Ignore` 与显式绑定/配置并存。`Association()` 块的判定见 R4，**不能只凭"同端类型出现多块"下结论**。

**R3. 运行时验证必须捕获异常——`Validate()` 不一定会返回 `ValidationResult`。** 在方案外建临时校验工程，只调用待审阅的配置入口（不要重抄配置），把输出落盘后再判读：
- `CreateModel` 执行期间抛异常时（`OdmValidator.Validate()` 不会捕获），进程/调用会直接失败，**没有 `IsValid`、没有快照、没有 JSON 摘要**。最常见的是 `ArgumentException`：`XXX类型还未注册,不能参与构建隐式关联.`（`AssociationEnd<T>()` 执行时发现 `T` 未注册）；也可能是 `NullReferenceException`、构造函数 `GetConstructor(...)` 返回 null 引发的 `ArgumentNullException` 等。堆栈会指出**配置源文件:行号**。
- 这类异常是 **P0 阻塞项**：记录异常类型、消息、堆栈顶部配置源码 file:line。先查 `using` 别名是否把 `T` 指向了同名但不同命名空间的类型（例如两个包都含 `Role`，注册的是 `Authentication.Role`，`AssociationEnd<Role>()` 的别名却指向 `FineGoods.Role`——报错说后者未注册，根因是选错类型，不是注册顺序）；再查是否确实漏注册或顺序有误。修正后重跑，直到 `Validate()` 正常返回。
- `Validate()` 正常返回后：`IsValid == false` 读 `Message` 的完整性错误清单；`IsValid == true` 也只说明**已声明的元素自洽**，继续 R4（6.6.0）或 §7.5（6.5.x）做冗余/忽略/关系审计。任何情况下都要以落盘的 `IsValid=` 与消息为准，不要凭进程退出码 0 判通过。

**R4. 6.6.0：`ToString().issues` 当线索，快照与模型当证据。** 见 `delivery-report.md` ③-quater 与 `references/api-reference.md` §7.4。JSON 摘要（`isValid`/`message`/`model`/`configuration`/`issues`）只在 `Validate()` 正常返回时可用；`issues` 里的每一条都要回到快照/模型/源码确认——特别是：
- **「隐式关联重复」是按端标签（EndsTag）分组得出的提示**，两个类之间的多条不同隐式关系本来就要写多个 `Association()` 块（见 `references/advanced-configs-modeling.md` §2），可能两块都合法；只有当出现**未被任何实体导航引用的隐式关联型（孤儿）**，或两块其实在描述同一关系的两个方向时，才是冗余/写错。
- **「孤儿关联型」不限于隐式关联**：`issues` 的孤儿检查遍历所有 `AssociationType`，未被任何实体导航引用的**显式关联型**也会被列出；显式关联不一定要被实体导航，需结合领域模型确认是否业务需要，不要一律当作重复配置删除。

**R5. 6.5.x：代码层 + 反射 + 自行 Build（`references/api-reference.md` §7.5）。** 6.5.5 实测可反射读出私有属性 `TypeConfigs`（已登记配置字典）、字段 `_associationConfiguratorBuilders`、`_ignoredTypes`，配合 `StructuralTypeConfiguration.IgnoreList` 可得到与 6.6.0 快照相同的登记数/隐式关联块数/忽略项；但 `AssociationConfiguratorBuilder.EndsTag` 是 6.6.0 才公开的，6.5.x 只能按端类型集合自行分组（可读私有 `_endConfigurations` 的 `EntityType.ClrType`）或看模型里 `ImplicitAssociation_*` 类型的引用计数。若目标项目计划升级到 6.6.0，升级后用 §7.4 复跑对照；两条路都应得到相同的重复登记/孤儿集合（动态类型编号可能不同）。

**R6. 审阅报告格式**（审阅任务用本节，替代 `delivery-report.md`「交付时要报告什么」里的生成产物清单）：
1. **结论**：`阻塞（无法建模）/ 不通过（完整性问题）/ 通过但存在风险 / 通过`；写明实际运行的 Obase 包版本与校验入口，以及是否全量跑完。
2. **阻塞项**：异常类型、消息、堆栈顶部配置源 file:line、根因、修复前后的代码（或只给修复建议）；未定位清楚前不要给出"审阅通过"。
3. **完整性问题清单**（若有）：按 `Message` 归类并摘录关键错误。
4. **冗余/覆盖清单（`delivery-report.md` ③-quater 格式）**：重复登记、入口混用、Ignore 与配置并存、隐式关联块重复（必须写明判定为"合法多条隐式关系"还是"同一关系写了两块/孤儿"及其模型证据，附 6.6.0 JSON 摘要或 6.5.x 依据）。
5. **忽略项清单（`delivery-report.md` ③-ter 格式）**与导航 Ignore 审计：区分"该成员在模型里确实没有对应关联引用 → 关系可能被丢"与"该成员仍在模型 `Elements` 中以同名 `AssociationReference` 存在 → Ignore 与显式绑定并存（关系还在；Ignore 抑制了该属性的默认推断，**可能是有意为之**，先核对显式绑定目标是否符合预期；不要直接判丢，也不要未经复验就删 Ignore——实测删除后可能多出推断生成的孤儿关联型）"。
6. **模型摘要**：实体型/关联型/关联引用数量；与规范或调用方预期不一致的地方（含未注册/未配置类型、显式关联未被导航、同名类型别名风险、public 只读属性与构造参数不匹配、取值/设值委托的逻辑问题等）。
7. **未能核实/需要调用方确认的事项**：库表列名、业务上是否需要某些关系、双包同名类型应选哪个、逻辑删除/序列化取值器的意图等。审阅任务除非调用方要求修复，**不要直接改动被测配置**；修复后要重新运行校验并保留前后结果。
