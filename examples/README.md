# 端到端验证样例

`validation-sample/` 是一个**可运行**的最小项目，用来证明「技能生成的配置确实能被 Obase 接受」。

它的价值不在于代码本身，而在于演示**不连数据库就能校验 ODM 配置**这件事——这是
`references/post-generation-checklist.md` 里 C 段的核心手段。

## 跑起来

```bash
cd examples/validation-sample
dotnet run
```

退出码 `0` = 校验通过；`1` = 完整性检查未通过。输出的前半部分是完整的映射关系视图，
可以用来逐条核对表名、字段名、关联端映射是否与预期一致。

## 它做了什么

1. `Domain.cs` 定义了官方示例里的领域模型：班级 / 学生 / 教师 / 任课关系（显式关联型）/ 家庭住址（复杂类型）。
2. `Program.cs` 里的 `OdmConfiguration.Configure(modelBuilder)` 是**技能的产物**——也就是本该写在
   `ContextConfigProvider.CreateModel` 里的那段配置。
3. `SampleOdmValidator` 继承 `Obase.Core.Odm.OdmValidator`，重写 `CreateModel` 并复用同一份配置。
   `OdmValidator.Validate()` 会**强制开启完整性检查**、建造模型，然后：
   - 通过时返回 `ObjectDataModelViewer` 渲染的完整映射视图；
   - 失败时把 `IntegrityCheckFailException.ErrorMessageDictionary` 拼成可读文本。

   整个过程不需要连接字符串，也不需要任何数据库驱动——项目只引用了 `Obase.Core`。

## 为什么把配置抽到 `OdmConfiguration`

样例里的配置写在静态方法 `OdmConfiguration.Configure(ModelBuilder)` 里（见 `Program.cs`），
**不是**直接写进 `OdmValidator` 的 `CreateModel`。真实项目里两侧共用同一个方法：

```csharp
protected override void CreateModel(ModelBuilder modelBuilder)
{
    //真实项目应直接调用同一份配置，避免校验用副本与线上配置漂移
    OdmConfiguration.Configure(modelBuilder);
}
```

本样例因为不带上下文类型，只演示了校验侧；真实项目里两侧共用一个方法即可。

## 输出节选

```
本模型共包含3个实体型.

实体型ObaseSkill.ValidationSample.Class的映射表为Class.
实体型ObaseSkill.ValidationSample.Class共有1个主键.
1. 自增主键Id,映射类型System.Int32,映射字段Id.
...
实体型ObaseSkill.ValidationSample.Class共有2个关联引用.
1. 关联引用Students,对应关联型为ImplicitAssociation_Class_Student<>1,映射表为Student.
在映射表Student中,共有关联端2个.
关联端ObaseSkill.ValidationSample.Class的映射为:
主键Id映射为ClassId
关联端ObaseSkill.ValidationSample.Student的映射为:
主键Id映射为Id
2. 关联引用Teachings,对应关联型为ObaseSkill.ValidationSample.Teaching,映射表为Teaching.
...
==> 校验通过。
```

注意隐式关联型在输出里的名字是内部形式 `ImplicitAssociation_Class_Student<>1`——
这正是 `references/inference-and-validation.md` §8 里说的那种键名格式（`ImplicitAssociation`
+ `_` 连接的端类型名 + `<>` 序号）。排查隐式关联的问题时要在错误信息里找这个名字。

## 拿它当模板

把 `Domain.cs` 换成你的领域模型、把 `OdmConfiguration.Configure` 换成技能生成的配置，
再 `dotnet run` 一次，就是一次完整的配置校验。`TargetFramework` 按本机已安装的运行时改
（样例用 `net9.0`；`Obase.Core` 是 `netstandard2.0`，`net8.0` / `net9.0` / `net10.0` 都能引用）。

> 若本机没有 .NET 运行时，可以先只做 `references/post-generation-checklist.md` 的 A、B 两段
> 人工核对，并明确说明 C 段未执行。
