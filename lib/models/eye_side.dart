enum EyeSide { left, right }

extension EyeSideExtension on EyeSide {
  String get label {
    switch (this) {
      case EyeSide.left:
        return 'Left';
      case EyeSide.right:
        return 'Right';
    }
  }
}
