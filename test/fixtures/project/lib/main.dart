import 'package:flutter/widgets.dart';

/// Fixture for CLI smoke tests.
Widget used() => Image.asset('assets/images/used.png');

class Paths {
  // Mentioned but not loaded by a widget API.
  static const leftover = 'assets/images/mentioned.png';
}
