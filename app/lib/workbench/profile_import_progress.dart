enum ProfileImportPhase {
  confirmation('确认导入'),
  prepare('准备资源'),
  write('写入资源'),
  catalog('提交档案登记'),
  committed('档案登记已提交'),
  recovery('恢复导入');

  const ProfileImportPhase(this.label);

  final String label;
}

typedef ProfileImportProgress = ({ProfileImportPhase phase, String? resource});

class ProfileImportException implements Exception {
  const ProfileImportException(this.progress, this.cause);

  final ProfileImportProgress progress;
  final Object cause;

  @override
  String toString() {
    final resource = progress.resource;
    final stage = resource == null
        ? progress.phase.label
        : '${progress.phase.label} $resource';
    final detail = switch (cause) {
      FormatException(:final message) => message,
      _ => cause.toString(),
    };
    return '$stage：$detail';
  }
}
