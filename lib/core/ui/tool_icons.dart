import 'package:flutter/material.dart';

/// 工具箱宫格里的工具图形。
///
/// 全部按 24×24 设计坐标用线性描边绘制，保证同一套视觉语言；颜色取
/// [ToolGlyphIcon.color]，未指定时取最近的 [IconTheme]（由宫格图标统一着色）。
enum AppToolGlyph {
  /// 信息公告：喇叭。
  bulletin,

  /// 一卡通：校园卡。
  campusCard,

  /// 吃什么：热气腾腾的饭碗与筷子。
  canteen,

  /// 学习通作业：带勾的作业清单。
  chaoxingWork,

  /// 宿舍电费：闪电。
  electricity,

  /// 空教室：教室门。
  freeClassroom,

  /// 考试安排：学位帽。
  exam,

  /// 双创学分：灯泡。
  innovation,

  /// 劳动积分：嫩芽。
  labor,

  /// 图书馆：翻开的书。
  library,

  /// 体测成绩：秒表。
  physicalTest,

  /// 成绩查询：柱状图。
  score,

  /// 阳光跑：奔跑的人。
  sunshineRun,

  /// 场馆预约：球拍与羽毛球。
  venue,

  /// 奥蓝系统：带印章的学生档案文档。
  aolan,
}

/// 按 [glyph] 绘制一个 [AppToolGlyph]。
class ToolGlyphIcon extends StatelessWidget {
  const ToolGlyphIcon(this.glyph, {super.key, this.color});

  final AppToolGlyph glyph;

  /// 不传时取 [IconTheme] 的颜色。
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final resolved = color ?? IconTheme.of(context).color ?? Colors.white;
    return CustomPaint(
      size: const Size.square(24),
      painter: _ToolGlyphPainter(glyph: glyph, color: resolved),
    );
  }
}

class _ToolGlyphPainter extends CustomPainter {
  const _ToolGlyphPainter({required this.glyph, required this.color});

  final AppToolGlyph glyph;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.shortestSide / 24;
    canvas.save();
    canvas.scale(scale, scale);
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.7
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final fill = Paint()
      ..color = color
      ..style = PaintingStyle.fill;
    switch (glyph) {
      case AppToolGlyph.bulletin:
        _bulletin(canvas, stroke);
      case AppToolGlyph.campusCard:
        _campusCard(canvas, stroke, fill);
      case AppToolGlyph.canteen:
        _canteen(canvas, stroke);
      case AppToolGlyph.chaoxingWork:
        _chaoxingWork(canvas, stroke);
      case AppToolGlyph.electricity:
        _electricity(canvas, stroke);
      case AppToolGlyph.freeClassroom:
        _freeClassroom(canvas, stroke, fill);
      case AppToolGlyph.exam:
        _exam(canvas, stroke);
      case AppToolGlyph.innovation:
        _innovation(canvas, stroke);
      case AppToolGlyph.labor:
        _labor(canvas, stroke);
      case AppToolGlyph.library:
        _library(canvas, stroke);
      case AppToolGlyph.physicalTest:
        _physicalTest(canvas, stroke);
      case AppToolGlyph.score:
        _score(canvas, stroke, fill);
      case AppToolGlyph.sunshineRun:
        _sunshineRun(canvas, stroke);
      case AppToolGlyph.venue:
        _venue(canvas, stroke);
      case AppToolGlyph.aolan:
        _aolan(canvas, stroke, fill);
    }
    canvas.restore();
  }

  void _bulletin(Canvas canvas, Paint stroke) {
    final horn = Path()
      ..moveTo(4.2, 9.8)
      ..lineTo(6.9, 9.8)
      ..lineTo(14.6, 5.2)
      ..lineTo(14.6, 18.8)
      ..lineTo(6.9, 14.2)
      ..lineTo(4.2, 14.2)
      ..close();
    canvas.drawPath(horn, stroke);
    canvas.drawLine(const Offset(8.0, 15.0), const Offset(9.0, 19.2), stroke);
    final wave = Path()
      ..moveTo(17.4, 8.8)
      ..quadraticBezierTo(19.4, 12, 17.4, 15.2);
    canvas.drawPath(wave, stroke);
  }

  void _campusCard(Canvas canvas, Paint stroke, Paint fill) {
    // 校园卡：圆角卡面 + 磁条 + 芯片与卡号线条。
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(3.4, 5.4, 17.2, 13.2),
        const Radius.circular(2.4),
      ),
      stroke,
    );
    canvas.drawLine(const Offset(3.4, 9.2), const Offset(20.6, 9.2), stroke);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(6.4, 11.6, 4.2, 3.2),
        const Radius.circular(0.9),
      ),
      fill,
    );
    canvas.drawLine(const Offset(13.0, 12.4), const Offset(17.6, 12.4), stroke);
    canvas.drawLine(const Offset(13.0, 14.8), const Offset(16.0, 14.8), stroke);
  }

  void _canteen(Canvas canvas, Paint stroke) {
    // 饭碗：碗沿与圆弧碗身，右侧斜插一双筷子，上方两缕热气。
    final bowl = Path()
      ..moveTo(4.2, 12.4)
      ..lineTo(19.8, 12.4)
      ..cubicTo(19.2, 16.6, 16.2, 19.4, 12.0, 19.4)
      ..cubicTo(7.8, 19.4, 4.8, 16.6, 4.2, 12.4)
      ..close();
    canvas.drawPath(bowl, stroke);
    canvas.drawLine(const Offset(8.4, 21.0), const Offset(15.6, 21.0), stroke);
    canvas.drawLine(const Offset(13.6, 3.2), const Offset(17.2, 11.2), stroke);
    canvas.drawLine(const Offset(16.8, 3.0), const Offset(19.2, 11.2), stroke);
    final steamLeft = Path()
      ..moveTo(8.4, 9.8)
      ..cubicTo(7.0, 8.4, 9.4, 7.4, 8.2, 5.6);
    canvas.drawPath(steamLeft, stroke);
    final steamRight = Path()
      ..moveTo(11.8, 9.8)
      ..cubicTo(10.4, 8.4, 12.8, 7.4, 11.6, 5.6);
    canvas.drawPath(steamRight, stroke);
  }

  void _chaoxingWork(Canvas canvas, Paint stroke) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(5, 4.6, 14, 15.6),
        const Radius.circular(2.2),
      ),
      stroke,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(8.8, 2.8, 6.4, 3.6),
        const Radius.circular(1.2),
      ),
      stroke,
    );
    canvas.drawLine(const Offset(8.4, 10.4), const Offset(15.6, 10.4), stroke);
    canvas.drawLine(const Offset(8.4, 13.6), const Offset(12.4, 13.6), stroke);
    final check = Path()
      ..moveTo(8.6, 16.9)
      ..lineTo(10.4, 18.7)
      ..lineTo(14.6, 15.1);
    canvas.drawPath(check, stroke);
  }

  void _electricity(Canvas canvas, Paint stroke) {
    final bolt = Path()
      ..moveTo(13.4, 2.8)
      ..lineTo(6.4, 13.0)
      ..lineTo(11.4, 13.0)
      ..lineTo(10.6, 21.2)
      ..lineTo(17.6, 11.0)
      ..lineTo(12.6, 11.0)
      ..close();
    canvas.drawPath(bolt, stroke);
  }

  void _freeClassroom(Canvas canvas, Paint stroke, Paint fill) {
    final door = Path()
      ..moveTo(6.6, 20.2)
      ..lineTo(6.6, 5.6)
      ..quadraticBezierTo(6.6, 4.0, 8.2, 4.0)
      ..lineTo(15.8, 4.0)
      ..quadraticBezierTo(17.4, 4.0, 17.4, 5.6)
      ..lineTo(17.4, 20.2);
    canvas.drawPath(door, stroke);
    canvas.drawLine(const Offset(3.4, 20.2), const Offset(20.6, 20.2), stroke);
    canvas.drawCircle(const Offset(14.6, 12.2), 1.0, fill);
  }

  void _exam(Canvas canvas, Paint stroke) {
    // 学位帽：菱形帽顶 + 帽身 + 流苏。
    final cap = Path()
      ..moveTo(3.4, 9.4)
      ..lineTo(12, 5.2)
      ..lineTo(20.6, 9.4)
      ..lineTo(12, 13.6)
      ..close();
    canvas.drawPath(cap, stroke);
    final base = Path()
      ..moveTo(6.8, 11.4)
      ..lineTo(6.8, 15.6)
      ..cubicTo(6.8, 17.5, 9.2, 18.9, 12, 18.9)
      ..cubicTo(14.8, 18.9, 17.2, 17.5, 17.2, 15.6)
      ..lineTo(17.2, 11.4);
    canvas.drawPath(base, stroke);
    canvas.drawLine(const Offset(20.6, 9.6), const Offset(20.6, 14.8), stroke);
  }

  void _innovation(Canvas canvas, Paint stroke) {
    final bulb = Path()
      ..moveTo(9.0, 15.6)
      ..cubicTo(6.3, 14.0, 5.2, 11.6, 6.0, 9.1)
      ..cubicTo(6.9, 6.4, 9.2, 4.8, 12.0, 4.8)
      ..cubicTo(14.8, 4.8, 17.1, 6.4, 18.0, 9.1)
      ..cubicTo(18.8, 11.6, 17.7, 14.0, 15.0, 15.6)
      ..lineTo(14.4, 17.0)
      ..lineTo(9.6, 17.0)
      ..close();
    canvas.drawPath(bulb, stroke);
    canvas.drawLine(const Offset(10.2, 19.6), const Offset(13.8, 19.6), stroke);
    canvas.drawLine(const Offset(11.0, 21.4), const Offset(13.0, 21.4), stroke);
  }

  void _labor(Canvas canvas, Paint stroke) {
    canvas.drawLine(const Offset(12, 20.6), const Offset(12, 11.6), stroke);
    final left = Path()
      ..moveTo(12, 11.8)
      ..cubicTo(11.9, 8.4, 9.4, 6.4, 5.6, 6.2)
      ..cubicTo(5.5, 9.8, 7.9, 12.2, 12, 11.8)
      ..close();
    canvas.drawPath(left, stroke);
    final right = Path()
      ..moveTo(12, 13.4)
      ..cubicTo(12.1, 10.2, 14.5, 8.3, 18.4, 8.2)
      ..cubicTo(18.6, 11.6, 16.2, 13.8, 12, 13.4)
      ..close();
    canvas.drawPath(right, stroke);
  }

  void _library(Canvas canvas, Paint stroke) {
    final book = Path()
      ..moveTo(12, 6.4)
      ..cubicTo(10.0, 5.0, 7.4, 4.7, 4.6, 5.2)
      ..lineTo(4.6, 18.6)
      ..cubicTo(7.4, 18.1, 10.0, 18.4, 12, 19.8)
      ..cubicTo(14.0, 18.4, 16.6, 18.1, 19.4, 18.6)
      ..lineTo(19.4, 5.2)
      ..cubicTo(16.6, 4.7, 14.0, 5.0, 12, 6.4)
      ..close();
    canvas.drawPath(book, stroke);
    canvas.drawLine(const Offset(12, 6.4), const Offset(12, 19.8), stroke);
  }

  void _physicalTest(Canvas canvas, Paint stroke) {
    canvas.drawCircle(const Offset(12, 13.6), 6.2, stroke);
    canvas.drawLine(const Offset(10.2, 4.0), const Offset(13.8, 4.0), stroke);
    canvas.drawLine(const Offset(12, 4.0), const Offset(12, 7.4), stroke);
    canvas.drawLine(const Offset(16.4, 9.2), const Offset(18.4, 7.2), stroke);
    canvas.drawLine(const Offset(12, 13.6), const Offset(12, 10.0), stroke);
    canvas.drawLine(const Offset(12, 13.6), const Offset(15.2, 15.0), stroke);
  }

  void _score(Canvas canvas, Paint stroke, Paint fill) {
    for (final rect in const [
      Rect.fromLTWH(5.4, 12.4, 3.0, 6.0),
      Rect.fromLTWH(10.5, 8.4, 3.0, 10.0),
      Rect.fromLTWH(15.6, 5.2, 3.0, 13.2),
    ]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(1.2)),
        fill,
      );
    }
    canvas.drawLine(const Offset(4.0, 20.4), const Offset(20.0, 20.4), stroke);
  }

  void _sunshineRun(Canvas canvas, Paint stroke) {
    canvas.drawCircle(const Offset(15.8, 5.2), 2.0, stroke);
    canvas.drawLine(const Offset(14.4, 8.6), const Offset(11.6, 12.8), stroke);
    // 前臂向前摆，后臂向后。
    final frontArm = Path()
      ..moveTo(14.4, 8.8)
      ..lineTo(17.2, 10.8)
      ..lineTo(15.8, 13.2);
    canvas.drawPath(frontArm, stroke);
    final backArm = Path()
      ..moveTo(14.0, 8.8)
      ..lineTo(11.0, 8.0)
      ..lineTo(8.8, 10.0);
    canvas.drawPath(backArm, stroke);
    // 前腿向前下方落地，后腿向后蹬起。
    final frontLeg = Path()
      ..moveTo(11.6, 12.8)
      ..lineTo(15.0, 15.0)
      ..lineTo(14.2, 19.4);
    canvas.drawPath(frontLeg, stroke);
    final backLeg = Path()
      ..moveTo(11.6, 12.8)
      ..lineTo(8.4, 15.4)
      ..lineTo(5.0, 14.2);
    canvas.drawPath(backLeg, stroke);
  }

  void _venue(Canvas canvas, Paint stroke) {
    // 斜放的球拍：拍框、拍线与握柄。
    canvas.save();
    canvas.translate(9.0, 8.8);
    canvas.rotate(-0.72);
    canvas.drawOval(
      Rect.fromCenter(center: Offset.zero, width: 8.4, height: 10.8),
      stroke,
    );
    canvas.drawLine(const Offset(-2.0, 0), const Offset(2.0, 0), stroke);
    canvas.drawLine(const Offset(0, -3.0), const Offset(0, 3.0), stroke);
    canvas.restore();
    canvas.drawLine(const Offset(12.6, 12.8), const Offset(19.4, 19.6), stroke);
    // 羽毛球：球托与羽裙。
    canvas.drawCircle(const Offset(18.4, 5.8), 1.4, stroke);
    final skirt = Path()
      ..moveTo(16.6, 6.8)
      ..lineTo(14.4, 9.8)
      ..lineTo(18.2, 11.0)
      ..lineTo(19.4, 7.4);
    canvas.drawPath(skirt, stroke);
  }

  void _aolan(Canvas canvas, Paint stroke, Paint fill) {
    // 学生档案：折角文档 + 两行文字 + 右下角印章。
    final doc = Path()
      ..moveTo(6.0, 3.4)
      ..lineTo(14.0, 3.4)
      ..lineTo(18.8, 8.2)
      ..lineTo(18.8, 20.6)
      ..lineTo(6.0, 20.6)
      ..close();
    canvas.drawPath(doc, stroke);
    final fold = Path()
      ..moveTo(14.0, 3.4)
      ..lineTo(14.0, 8.2)
      ..lineTo(18.8, 8.2);
    canvas.drawPath(fold, stroke);
    canvas.drawLine(const Offset(8.6, 11.0), const Offset(13.6, 11.0), stroke);
    canvas.drawLine(const Offset(8.6, 13.8), const Offset(13.0, 13.8), stroke);
    canvas.drawCircle(const Offset(14.6, 17.0), 2.0, stroke);
    canvas.drawCircle(const Offset(14.6, 17.0), 0.7, fill);
  }

  @override
  bool shouldRepaint(covariant _ToolGlyphPainter oldDelegate) =>
      oldDelegate.glyph != glyph || oldDelegate.color != color;
}
