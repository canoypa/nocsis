import 'package:flutter_test/flutter_test.dart';
import 'package:nocsis/features/classroom/daydudy_rotation.dart';

void main() {
  test('はじめは1人目を見せている', () {
    final rotation = DaydudyRotation.at(Duration.zero, 3);

    expect(rotation.current, 0);
    expect(rotation.next, 1);
    expect(rotation.stillProgress, 0);
    expect(rotation.changeProgress, 0);
  });

  test('3秒見せたあと、0.7秒かけて次の人へ替わる', () {
    final showing = DaydudyRotation.at(const Duration(milliseconds: 1500), 3);
    expect(showing.stillProgress, 0.5);
    expect(showing.changeProgress, 0);

    final changing = DaydudyRotation.at(const Duration(milliseconds: 3350), 3);
    expect(changing.current, 0);
    expect(changing.stillProgress, 1);
    expect(changing.changeProgress, 0.5);

    final changed = DaydudyRotation.at(const Duration(milliseconds: 3700), 3);
    expect(changed.current, 1);
    expect(changed.changeProgress, 0);
  });

  test('最後の人の次は、最初の人に戻る', () {
    final rotation = DaydudyRotation.at(const Duration(milliseconds: 7400), 3);

    expect(rotation.current, 2);
    expect(rotation.next, 0);
  });

  test('替わり目ちょうどの時刻でも、その時の人を見せる', () {
    final rotation = DaydudyRotation.at(const Duration(seconds: 37), 12);

    expect(rotation.current, 10);
    expect(rotation.changeProgress, 0);
  });
}
