using Obase.Core.Odm;
using Obase.Core.Odm.Builder;
using ObaseSkill.ValidationSample;

// =====================================================================================
// ODM 配置校验样例
//
// 用途：不连接任何数据库，仅建造一次对象数据模型，用 Obase 自带的完整性检查验证配置是否成立，
//       并在通过时打印完整的映射关系供人工核对。
//
// 用法：dotnet run --project examples/validation-sample
//       退出码 0 = 校验通过；1 = 校验未通过。
//
// 注意：OdmValidator.CreateModel 里的配置必须与真实 ContextConfigProvider.CreateModel 里的配置
//       保持一致。本样例把配置独立到 OdmConfiguration，供两处共用同一份代码。
// =====================================================================================

var result = new SampleOdmValidator().Validate();

try
{
    Console.OutputEncoding = System.Text.Encoding.UTF8;
}
catch
{
    // 部分终端不支持切换输出编码，忽略即可
}

Console.WriteLine(result.Message);
Console.WriteLine(result.IsValid ? "==> 校验通过。" : "==> 校验未通过。");

return result.IsValid ? 0 : 1;

/// <summary>
///     样例的 ODM 校验器
/// </summary>
public sealed class SampleOdmValidator : OdmValidator
{
    /// <summary>使用指定的建模器创建对象数据模型。</summary>
    /// <param name="modelBuilder">对象数据模型建造器</param>
    protected override void CreateModel(ModelBuilder modelBuilder)
    {
        OdmConfiguration.Configure(modelBuilder);
    }
}

/// <summary>
///     样例的 ODM 配置
///     真实项目中这段代码应当写在 ContextConfigProvider 的 CreateModel 重写方法里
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

        //配置班级和学生的关系（隐式关联：落在持有对端外键的 Student 表）
        var classStudentConfiguration = modelBuilder.Association();
        classStudentConfiguration.AssociationEnd<Class>().HasMapping("Id", "ClassId");
        classStudentConfiguration.AssociationEnd<Student>().HasMapping("Id", "Id");
        classStudentConfiguration.ToTable(nameof(Student));

        //配置任课关系（显式关联型）
        var teachingConfiguration = modelBuilder.Association<Teaching>();
        teachingConfiguration.AssociationEnd(p => p.Class).HasMapping("Id", "ClassId");
        teachingConfiguration.AssociationEnd(p => p.Teacher).HasMapping("Id", "TeacherId");
        teachingConfiguration.ToTable(nameof(Teaching));
    }
}
