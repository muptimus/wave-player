import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wave_player/ui/theme.dart';

void main() {
  test('theme constants keep their v10 values', () {
    expect(kAccent, const Color(0xFF5B8DEF));
    expect(kBlue, const Color(0xFF5B8DEF));
    expect(kCard, const Color(0xFF17171A));
    expect(kSheet, const Color(0xFF17171A));
    expect(kTeal, const Color(0xFF12333F));
    expect(kMuted, const Color(0xFFA7A7C3));
  });

  test('accent, surface, teal and muted colors are distinct', () {
    final colors = <Color>{kAccent, kSheet, kTeal, kMuted};
    expect(colors, hasLength(4));
  });
}
