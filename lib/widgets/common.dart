import 'package:flutter/material.dart';

import '../theme/washi_theme.dart';

/// 頁首：返回鍵 + 右側動作，對應設計畫布的 52px 上緣。
class PageHeader extends StatelessWidget implements PreferredSizeWidget {
  const PageHeader({super.key, this.actions = const [], this.leading});

  final List<Widget> actions;
  final Widget? leading;

  @override
  Size get preferredSize => const Size.fromHeight(56);

  @override
  Widget build(BuildContext context) => AppBar(
        leading: leading,
        actions: [...actions, const SizedBox(width: 4)],
      );
}

/// 小標（日曆本名稱前面的色點）
class CalendarTag extends StatelessWidget {
  const CalendarTag(this.name, {super.key, this.color = Washi.aizome});

  final String name;
  final Color color;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(width: 8, height: 8, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
          const SizedBox(width: 6),
          Text(name, style: const TextStyle(fontSize: 12, color: Washi.inkMuted)),
        ],
      );
}

/// 「標籤｜內容」一列，下方細線
class InfoRow extends StatelessWidget {
  const InfoRow({super.key, required this.label, required this.child, this.onTap, this.alignTop = false});

  final String label;
  final Widget child;
  final VoidCallback? onTap;
  final bool alignTop;

  @override
  Widget build(BuildContext context) {
    final row = Container(
      constraints: const BoxConstraints(minHeight: 52),
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Washi.rule))),
      child: Row(
        crossAxisAlignment: alignTop ? CrossAxisAlignment.start : CrossAxisAlignment.center,
        children: [
          SizedBox(
            width: 64,
            child: Text(label, style: const TextStyle(fontSize: 13, color: Washi.inkMuted)),
          ),
          const SizedBox(width: 12),
          Expanded(child: DefaultTextStyle.merge(style: const TextStyle(fontSize: 14, color: Washi.ink), child: child)),
          if (onTap != null) const Icon(Icons.chevron_right, size: 18, color: Washi.inkMuted),
        ],
      ),
    );
    return onTap == null ? row : InkWell(onTap: onTap, child: row);
  }
}

class MemberAvatar extends StatelessWidget {
  const MemberAvatar({super.key, required this.initial, required this.color, this.size = 36});

  final String initial;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        child: Text(initial, style: TextStyle(color: Colors.white, fontSize: size * 0.4, fontWeight: FontWeight.w500)),
      );
}

/// 外框按鈕（次要動作）
class OutlineAction extends StatelessWidget {
  const OutlineAction({super.key, required this.label, required this.onPressed, this.danger = false, this.icon});

  final String label;
  final VoidCallback? onPressed;
  final bool danger;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
        onPressed: onPressed,
        icon: icon == null ? const SizedBox.shrink() : Icon(icon, size: 18),
        label: Text(label),
        style: OutlinedButton.styleFrom(
          foregroundColor: danger ? Washi.shu : Washi.ink,
          minimumSize: const Size.fromHeight(48),
          side: const BorderSide(color: Washi.border),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          textStyle: const TextStyle(fontSize: 15),
        ),
      );
}

void showToast(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(message),
      behavior: SnackBarBehavior.floating,
      backgroundColor: Washi.ink,
    ));
}

Future<bool> confirm(
  BuildContext context, {
  required String title,
  String? message,
  required String ok,
  required String cancel,
  bool danger = false,
}) async {
  final res = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title, style: const TextStyle(fontSize: 18)),
      content: message == null ? null : Text(message, style: const TextStyle(color: Washi.inkMuted, height: 1.5)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: Text(cancel)),
        FilledButton(
          style: FilledButton.styleFrom(
            minimumSize: const Size(88, 40),
            backgroundColor: danger ? Washi.shu : Washi.aizome,
          ),
          onPressed: () => Navigator.pop(c, true),
          child: Text(ok),
        ),
      ],
    ),
  );
  return res ?? false;
}

/// 從底部彈出的選單（重複方式、刪除範圍等）
Future<T?> pickFromSheet<T>(
  BuildContext context, {
  required String title,
  required List<(T, String)> options,
  T? selected,
}) =>
    showModalBottomSheet<T>(
      context: context,
      backgroundColor: Colors.white,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: Text(title, style: Theme.of(c).textTheme.titleMedium),
            ),
            for (final (value, label) in options)
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 24),
                title: Text(label),
                trailing: value == selected ? const Icon(Icons.check, color: Washi.aizome) : null,
                onTap: () => Navigator.pop(c, value),
              ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );

/// 單行文字輸入對話框（新增日曆本、改名、輸入邀請碼）
Future<String?> promptText(
  BuildContext context, {
  required String title,
  required String ok,
  required String cancel,
  String? initial,
  String? hint,
}) {
  final controller = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title, style: const TextStyle(fontSize: 18)),
      content: TextField(
        controller: controller,
        autofocus: true,
        decoration: InputDecoration(hintText: hint),
        onSubmitted: (v) => Navigator.pop(c, v),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: Text(cancel)),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size(88, 40)),
          onPressed: () => Navigator.pop(c, controller.text),
          child: Text(ok),
        ),
      ],
    ),
  ); // controller 不在這裡 dispose：對話框關閉動畫期間仍會用到
}
