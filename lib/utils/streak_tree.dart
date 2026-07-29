/// رمز الشجرة المتنامية بحسب عدد الأيام المتتالية — بدل رقم أو أيقونة ثابتة
String treeStageEmoji(int streak) {
  if (streak <= 0) return '🌰';
  if (streak <= 2) return '🌱';
  if (streak <= 6) return '🌿';
  if (streak <= 20) return '🪴';
  if (streak <= 49) return '🌳';
  return '🌳✨';
}
