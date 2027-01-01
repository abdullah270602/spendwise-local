import 'package:flutter/foundation.dart';

/// A day for a test to stand on. What a month holds depends on how much of it
/// has gone by, so a test that reads the real one fails when a month begins.
@visibleForTesting
DateTime? debugNow;

/// What the clock says.
DateTime clockNow() => debugNow ?? DateTime.now();
