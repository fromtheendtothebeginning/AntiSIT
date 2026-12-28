/// 教务课程/教学班模型与纯解析。仅保留 MCP 所需的可验证字段。
library;

enum EnrollmentState { accepted, pending, rejected, unknown }

class SelectionControl {
  const SelectionControl({this.id = '', this.xh = ''});
  final String id;
  final String xh;
  bool get isEmpty => id.isEmpty && xh.isEmpty;
  bool conflictsWith(SelectionControl o) =>
      (id.isNotEmpty && o.id.isNotEmpty && id != o.id) ||
      (xh.isNotEmpty && o.xh.isNotEmpty && xh != o.xh);

  SelectionControl withReturned(SelectionControl returned) {
    if (returned.isEmpty) return this;
    if (isEmpty || !conflictsWith(returned)) {
      return SelectionControl(
        id: returned.id.isNotEmpty ? returned.id : id,
        xh: returned.xh.isNotEmpty ? returned.xh : xh,
      );
    }
    return returned;
  }
}

class CourseCategory {
  const CourseCategory({
    required this.category,
    required this.control,
    required this.grade,
    required this.major,
    required this.name,
  });
  final String category;
  final SelectionControl control;
  final String grade;
  final String major;
  final String name;

  Map<String, String> merge(
    Map<String, String> index, [
    Map<String, String> display = const {},
  ]) {
    final out = Map<String, String>.from(index)
      ..remove('firstXkkzId')
      ..remove('firstXkkzXh')
      ..remove('xkkz_id')
      ..remove('xkkz_xh')
      ..addAll(display);
    final control = this.control.withReturned(_controlOf(display));
    if (control.id.isNotEmpty) out['xkkz_id'] = control.id;
    if (control.xh.isNotEmpty) out['xkkz_xh'] = control.xh;
    out['kklxdm'] = category;
    out['njdm_id'] = grade;
    out['zyh_id'] = major;
    if (name.isNotEmpty) out['kklxmc'] = name;
    return out;
  }
}

SelectionControl _controlOf(Map<String, String> m) => SelectionControl(
  id: (m['xkkz_id'] ?? '').trim(),
  xh: (m['xkkz_xh'] ?? '').trim(),
);

class CourseScope {
  const CourseScope({
    required this.id,
    required this.name,
    required this.term,
    required this.params,
  });
  final String id;
  final String name;
  final String term;
  final Map<String, String> params;
}

class CourseOffer {
  const CourseOffer({
    required this.id,
    required this.name,
    required this.teacher,
    required this.time,
    required this.location,
    required this.credit,
    required this.capacity,
    required this.selected,
    required this.scopeId,
    required this.raw,
  });
  final String id;
  final String name;
  final String teacher;
  final String time;
  final String location;
  final String credit;
  final int? capacity;
  final int? selected;
  final String scopeId;
  final Map<String, String> raw;
}

class CourseSection {
  const CourseSection({
    required this.id,
    required this.courseId,
    required this.name,
    required this.teacher,
    required this.time,
    required this.location,
    required this.capacity,
    required this.selected,
    required this.raw,
    required this.control,
  });
  final String id; // 稳定教学班 jxb_id；绝不作为工具引用或展示编号输出
  final String courseId;
  final String name;
  final String teacher;
  final String time;
  final String location;
  final int? capacity;
  final int? selected;
  final Map<String, String> raw;
  final SelectionControl control;

  String get selectionToken {
    final v = (raw['do_jxb_id'] ?? '').trim();
    return v.isEmpty ? id : v;
  }

  int get kindCount => int.tryParse((raw['jxbzls'] ?? '').trim()) ?? 1;
  bool get hasSubClasses => kindCount > 1;
  bool get isFull =>
      capacity != null &&
      selected != null &&
      capacity! > 0 &&
      selected! >= capacity!;
  int? get remaining {
    if (capacity == null || selected == null) return null;
    final left = capacity! - selected!;
    return left < 0 ? 0 : left;
  }
}

class SubClassOption {
  const SubClassOption({
    required this.kind,
    required this.kindName,
    required this.stableId,
    required this.token,
    required this.name,
    required this.teacher,
    required this.time,
    required this.location,
  });
  final String kind;
  final String kindName;
  final String stableId;
  final String token;
  final String name;
  final String teacher;
  final String time;
  final String location;
}

class SubClassGroup {
  const SubClassGroup({
    required this.kind,
    required this.kindName,
    required this.options,
  });
  final String kind;
  final String kindName;
  final List<SubClassOption> options;
}

class SelectedSubClass {
  const SelectedSubClass({
    required this.parentJxbId,
    required this.token,
    required this.kind,
    required this.time,
  });
  final String parentJxbId;
  final String token;
  final String kind;
  final String time;
}

class SelectedCourse {
  const SelectedCourse({
    required this.token,
    required this.name,
    required this.teacher,
    required this.courseId,
    required this.sectionId,
    required this.time,
    required this.location,
    required this.credit,
    required this.raw,
    required this.state,
  });
  final String token; // do_jxb_id：写令牌，只在进程内使用
  final String name;
  final String teacher;
  final String courseId;
  final String sectionId; // 稳定 jxb_id
  final String time;
  final String location;
  final String credit;
  final Map<String, String> raw;
  final EnrollmentState state;

  String get stableSectionId {
    // 只认官方稳定的 jxb_id；提交/退课令牌（do_jxb_id）绝不充当教学班身份。
    return sectionId.trim();
  }

  bool get hasSubClasses =>
      (int.tryParse((raw['jxbzls'] ?? '').trim()) ?? 1) > 1;

  bool get canDrop =>
      state != EnrollmentState.rejected &&
      token.isNotEmpty &&
      (courseId.isNotEmpty || stableSectionId.isNotEmpty);
}

enum WriteStatus {
  success,
  alreadySelected,
  noCapacity,
  rejected,
  conflict,
  creditLimit,
  roundClosed,
  sessionExpired,
  needCaptcha,
  networkRetryable,
  unknown,
}

class WriteResult {
  const WriteResult(this.status, [this.message = '']);
  final WriteStatus status;
  final String message;
  bool get ok =>
      status == WriteStatus.success || status == WriteStatus.alreadySelected;
}

class BackendReply {
  const BackendReply({required this.body, required this.status});
  final String body;
  final int status;
}

/// 有稳定错误码的业务/传输错误。message 可以给模型看，绝不带凭据或上游原文。
class CampusException implements Exception {
  const CampusException(this.code, this.message, {this.uncertain = false});
  final String code;
  final String message;
  final bool uncertain;
  @override
  String toString() => '$code: $message';
}
