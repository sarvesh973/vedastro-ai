import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

/// The 5-tab bottom navigation used across Home, Kundli, Today,
/// Palm and Match screens in the Moksha v2 artifact. Flat maroon
/// bar, 1px gold hairline divider on top, active tab painted in
/// goldLight with 600 weight, inactive in muted mauve.
///
/// Icons use the closest Material Icons counterpart to the artifact
/// SVGs. Kundli's North Indian diamond-in-square is drawn with
/// CustomPaint because no stock icon captures it.
enum MokshaTab { home, kundli, today, palm, match }

class MokshaBottomNav extends StatelessWidget {
  const MokshaBottomNav({
    super.key,
    required this.current,
    required this.onSelect,
  });

  final MokshaTab current;
  final ValueChanged<MokshaTab> onSelect;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 76,
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      decoration: const BoxDecoration(
        color: AppColors.maroon,
        border: Border(
          top: BorderSide(color: AppColors.divider, width: 1),
        ),
      ),
      child: Row(
        children: [
          _tab(MokshaTab.home, 'Home', _materialIcon(Icons.cottage_outlined)),
          _tab(MokshaTab.kundli, 'Kundli', _kundliIcon()),
          _tab(MokshaTab.today, 'Today', _materialIcon(Icons.nightlight_outlined)),
          _tab(MokshaTab.palm, 'Palm', _materialIcon(Icons.back_hand_outlined)),
          _tab(MokshaTab.match, 'Match', _materialIcon(Icons.favorite_border)),
        ],
      ),
    );
  }

  Widget _tab(MokshaTab tab, String label, Widget iconBuilder) {
    final active = tab == current;
    final color = active ? AppColors.goldLight : AppColors.textSecondary;
    return Expanded(
      child: InkWell(
        onTap: () => onSelect(tab),
        borderRadius: BorderRadius.circular(12),
        child: IconTheme(
          data: IconThemeData(size: 22, color: color),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              iconBuilder,
              const SizedBox(height: 4),
              Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                  color: color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _materialIcon(IconData data) => Icon(data);

  Widget _kundliIcon() => Builder(builder: (context) {
        final color = IconTheme.of(context).color ?? AppColors.textSecondary;
        return CustomPaint(
          size: const Size(22, 22),
          painter: _KundliIconPainter(color: color),
        );
      });
}

/// North Indian chart silhouette: a square framing a rotated diamond,
/// drawn once because no stock icon captures it. This is the same
/// diamond-in-square idiom used as the Kundli hero on the Kundli tab.
class _KundliIconPainter extends CustomPainter {
  _KundliIconPainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.7
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final w = size.width, h = size.height;
    // Outer square.
    canvas.drawRect(
      Rect.fromLTRB(w * 0.17, h * 0.17, w * 0.83, h * 0.83),
      paint,
    );
    // The two diagonals.
    canvas.drawLine(Offset(w * 0.17, h * 0.17), Offset(w * 0.83, h * 0.83), paint);
    canvas.drawLine(Offset(w * 0.83, h * 0.17), Offset(w * 0.17, h * 0.83), paint);
    // Inner diamond.
    final path = Path()
      ..moveTo(w * 0.5, h * 0.17)
      ..lineTo(w * 0.83, h * 0.5)
      ..lineTo(w * 0.5, h * 0.83)
      ..lineTo(w * 0.17, h * 0.5)
      ..close();
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _KundliIconPainter old) => old.color != color;
}
