import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wifi_rtt_positioning/main.dart';

void main() {
  test('WifiRttApp widget can be constructed', () {
    const app = WifiRttApp();
    expect(app, isA<StatelessWidget>());
  });
}
