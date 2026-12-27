import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/core/brands.dart';

void main() {
  String? of(String payee) =>
      brandAsset(payee)?.split('/').last.split('.').first;

  test('a company is known however the alert spelt it', () {
    expect(of('FOOD PANDA KARA'), 'foodpanda');
    expect(of('Foodpanda Karachi Pakista'), 'foodpanda');
    expect(of('CAKES & BAKES'), 'cakes_bakes');
    expect(of('CAKES AND BAKES'), 'cakes_bakes');
    expect(of('KFC-MAIN ROAD'), 'kfc');
    expect(of('Google One'), 'google_one');
    expect(of('Google Some Game 650-'), 'google');
    expect(of('K-Electric bill'), 'k_electric');
    expect(of("McDonald's"), 'mcdonalds');
    for (final name in [
      'Claude',
      'CLAUDE.AI SUBSCRIPTION',
      'Claude Pro',
      'Anthropic',
      'ANTHROPIC, PBC',
    ]) {
      expect(of(name), 'claude', reason: name);
    }
    expect(of('HOSTINGER INTERNATIONAL'), 'hostinger');
    expect(of('Hostinger.com'), 'hostinger');
    expect(of('OPENROUTER, INC'), 'openrouter');
  });

  test('a person who shares part of a name is not a company', () {
    for (final name in [
      'Imtiaz Ahmed',
      'Naheed Bibi',
      'Claude Martin',
      'Shellina',
      'Jazzy',
      '',
      '...',
    ]) {
      expect(of(name), isNull, reason: name);
    }
    expect(of('JazzCash'), isNull);
  });

  test('every company listed has its picture, and no picture is unused', () {
    final listed = RegExp(r"^  '(\w+)': \[", multiLine: true)
        .allMatches(File('lib/core/brands.dart').readAsStringSync())
        .map((m) => m[1])
        .toSet();
    final drawn = Directory('assets/brands')
        .listSync()
        .map((f) => f.uri.pathSegments.last.split('.').first)
        .toSet();
    expect(drawn, listed);
  });
}
