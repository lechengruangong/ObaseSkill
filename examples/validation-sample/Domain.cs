namespace ObaseSkill.ValidationSample;

/// <summary>
///     班级
/// </summary>
public class Class
{
    /// <summary>
    ///     班级ID
    /// </summary>
    public int Id { get; protected internal set; }

    /// <summary>
    ///     班级名称
    /// </summary>
    public string Name { get; set; }

    /// <summary>
    ///     学生列表
    /// </summary>
    public List<Student> Students { get; protected internal set; } = new();

    /// <summary>
    ///     任课教师列表
    /// </summary>
    public List<Teaching> Teachings { get; protected internal set; } = new();
}

/// <summary>
///     学生
/// </summary>
public class Student
{
    /// <summary>
    ///     学生ID
    /// </summary>
    public int Id { get; protected internal set; }

    /// <summary>
    ///     学生姓名
    /// </summary>
    public string Name { get; set; }

    /// <summary>
    ///     年龄
    /// </summary>
    public int Age { get; set; }

    /// <summary>
    ///     家庭住址
    /// </summary>
    public Address Address { get; set; }
}

/// <summary>
///     教师
/// </summary>
public class Teacher
{
    /// <summary>
    ///     教师ID
    /// </summary>
    public int Id { get; protected internal set; }

    /// <summary>
    ///     教师姓名
    /// </summary>
    public string Name { get; set; }

    /// <summary>
    ///     年龄
    /// </summary>
    public int Age { get; set; }
}

/// <summary>
///     任课关系（显式关联型：关系上有独属于关系的属性 Course）
/// </summary>
public class Teaching
{
    /// <summary>
    ///     授课科目
    /// </summary>
    public string Course { get; set; }

    /// <summary>
    ///     班级ID
    /// </summary>
    public int ClassId { get; protected internal set; }

    /// <summary>
    ///     教师ID
    /// </summary>
    public int TeacherId { get; protected internal set; }

    /// <summary>
    ///     班级
    /// </summary>
    public Class Class { get; protected internal set; }

    /// <summary>
    ///     教师
    /// </summary>
    public Teacher Teacher { get; protected internal set; }
}

/// <summary>
///     家庭住址（复杂类型）
/// </summary>
public struct Address
{
    /// <summary>
    ///     省份
    /// </summary>
    public string Province { get; set; }

    /// <summary>
    ///     城市
    /// </summary>
    public string City { get; set; }

    /// <summary>
    ///     区县
    /// </summary>
    public string District { get; set; }

    /// <summary>
    ///     详细地址
    /// </summary>
    public string Detail { get; set; }
}
