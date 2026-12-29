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
    for (final (name, brand) in [
      ('GOOGLE *YouTubePremium', 'youtube'),
      ('YouTube Premium', 'youtube'),
      ('Google YouTube Music', 'youtube_music'),
      ('Google One', 'google_one'),
      ('ENGINE', 'engine'),
      ('ENGINE LAHORE PK', 'engine'),
      ('HBO Max', 'hbo_max'),
      ('HBOMAX.COM', 'hbo_max'),
      ('GOOGLE *HBO Max', 'hbo_max'),
      ('B.GYM', 'burn_gym'),
      ('Burn Gym Lahore', 'burn_gym'),
      ('ELO', 'elo'),
      ('Elo Karachi', 'elo'),
      ('Export Leftovers', 'elo'),
      ('IONOS Inc', 'ionos'),
      ('Indrive', 'indrive'),
      ('Junaid Jamshed', 'junaid_jamshed'),
      ('Gul Ahmed Textile Mills', 'gul_ahmed'),
      ('PANDA RIYADH', 'panda'),
      ('Al Baik', 'albaik'),
      ('STC Pay', 'stc'),
      ('Zain KSA', 'zain'),
      ('Tamara', 'tamara'),
      ('Amazon Web Services', 'aws'),
      ('Amazon', 'amazon'),
      ('Foodpanda', 'foodpanda'),
    ]) {
      expect(of(name), brand, reason: name);
    }
  });

  test('a person who shares part of a name is not a company', () {
    for (final name in [
      'Imtiaz Ahmed',
      'Naheed Bibi',
      'Claude Martin',
      'Gul Ahmed',
      'Zain',
      'Zain Ali',
      'Tamara Lopez',
      'Jarir Hassan',
      'Nishat Fatima',
      'Lulu',
      'Engine oil change',
      'Panda toys',
      'Pakistan Railways',
      'Railway Booking',
      'Extra charges',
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
