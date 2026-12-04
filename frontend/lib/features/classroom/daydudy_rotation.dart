class DaydudyRotation {
  const DaydudyRotation._({
    required this.current,
    required this.next,
    required this.stillProgress,
    required this.changeProgress,
  });

  factory DaydudyRotation.at(Duration elapsed, int count) {
    // 秒を小数で割ると、替わり目ちょうどの時刻に見せる人と切り替えの進み具合が食い違うので、整数のマイクロ秒で割っている。
    final still = DaydudyRotation.still.inMicroseconds;
    final change = DaydudyRotation.changing.inMicroseconds;
    final micros = elapsed.inMicroseconds;
    final current = (micros ~/ (still + change)) % count;
    final phase = micros % (still + change);
    return DaydudyRotation._(
      current: current,
      next: (current + 1) % count,
      stillProgress: phase < still ? phase / still : 1,
      changeProgress: phase < still ? 0 : (phase - still) / change,
    );
  }

  static const still = Duration(seconds: 3);
  static const changing = Duration(milliseconds: 700);

  static Duration cycle(int count) => (still + changing) * count;

  final int current;

  final int next;

  final double stillProgress;

  final double changeProgress;
}
