import 'models.dart';

/// Built-in categories. Keys are stable identifiers stored on entries so the
/// display label can change without breaking history.
class Category {
  const Category(this.key, this.label, this.icon, this.tint);

  final String key;
  final String label;

  /// Icon family name mapped in the UI layer.
  final String icon;

  /// Tint family name mapped in the UI layer.
  final String tint;
}

const List<Category> kExpenseCategories = [
  Category('food', '餐饮', 'fork', 'blue'),
  Category('shopping', '购物', 'bag', 'purple'),
  Category('daily', '日用', 'cup', 'blue'),
  Category('housing', '住房', 'bolt', 'green'),
  Category('transport', '交通', 'car', 'violet'),
  Category('medical', '医疗', 'heart', 'pink'),
  Category('education', '教育', 'bag', 'blue'),
  Category('entertain', '娱乐', 'cup', 'purple'),
  Category('pet', '宠物', 'pet', 'orange'),
  Category('social', '人情', 'heart', 'pink'),
  Category('other', '其他', 'ellipsis', 'grey'),
];

const List<Category> kIncomeCategories = [
  Category('salary', '工资', 'wallet', 'green'),
  Category('bonus', '奖金', 'wallet', 'green'),
  Category('refund', '退款', 'refund', 'blue'),
  Category('other_income', '其他收入', 'ellipsis', 'grey'),
];

List<Category> categoriesFor(EntryType type) =>
    type == EntryType.expense ? kExpenseCategories : kIncomeCategories;

String categoryLabel(String key) {
  for (final c in [...kExpenseCategories, ...kIncomeCategories]) {
    if (c.key == key) return c.label;
  }
  return '其他';
}

Category categoryByKey(String key) {
  for (final c in [...kExpenseCategories, ...kIncomeCategories]) {
    if (c.key == key) return c;
  }
  return kExpenseCategories.last;
}
