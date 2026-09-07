import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

import '../../domain/models/enums.dart';
import '../../domain/services/growth_reference.dart';

/// Loads the bundled WHO and CDC LMS tables from assets.
///
/// The tables are about 40 KB each, so they are read lazily the first time a
/// percentile is asked for and then cached for the life of the app; the growth
/// screens are the only thing that needs them. In-flight loads are shared so a
/// screen that asks twice does not decode twice.
class GrowthReferenceService {
  GrowthReferenceService();

  static const Map<GrowthReference, String> _assets = {
    GrowthReference.who: 'assets/growth/who.json',
    GrowthReference.cdc: 'assets/growth/cdc.json',
  };

  final Map<GrowthReference, GrowthReferenceTables> _cache = {};
  final Map<GrowthReference, Future<GrowthReferenceTables>> _inFlight = {};

  /// The tables for [reference], loading them on first use.
  Future<GrowthReferenceTables> load(GrowthReference reference) {
    final cached = _cache[reference];
    if (cached != null) return Future.value(cached);
    return _inFlight[reference] ??= _read(reference).then((tables) {
      _cache[reference] = tables;
      _inFlight.remove(reference);
      return tables;
    }, onError: (Object e) {
      _inFlight.remove(reference);
      throw e;
    });
  }

  /// The tables for [reference] if they are already loaded, else null. Lets a
  /// widget render synchronously on rebuilds without flashing a spinner.
  GrowthReferenceTables? cached(GrowthReference reference) => _cache[reference];

  Future<GrowthReferenceTables> _read(GrowthReference reference) async {
    final raw = await rootBundle.loadString(_assets[reference]!);
    final json = jsonDecode(raw) as Map<String, dynamic>;
    return GrowthReferenceTables.fromJson(reference, json);
  }
}
