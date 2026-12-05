import 'dart:io';

import 'package:cork/lookup/wine_index.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('wineIndexAssetVersion names the committed index asset', () {
    expect(wineIndexAssetKey, 'packages/cork_assets/assets/wine_index.db');
    final digest = sha256.convert(
      File('../shared/assets/wine_index.db').readAsBytesSync(),
    );
    expect(
      wineIndexAssetVersion,
      digest.toString().substring(0, 12),
      reason: 'shared/assets/wine_index.db changed: update wineIndexAssetVersion',
    );
  });
}
