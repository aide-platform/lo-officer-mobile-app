import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:liaison_officer/features/liaison_officer/data/models/cap/cap_models.dart';

void main() {
  test('cached profile keeps document slots and other fields', () {
    final original = LiaisonOfficerDto.fromJson({
      'id': 'lo-1',
      'profileStatus': 'COMPLETED',
      'salutationName': 'Mr.',
      'genderName': 'Male',
      'hasPrevLoExp': true,
      'yearsOfExperience': 3,
      'trouserWaist': 32,
      'languageNames': ['English', 'Hindi'],
      'photoFileId': 'f1',
      'photoFileName': 'photo.jpg',
      'signatureFileId': 'f2',
      'aadhaarFrontId': 'f3',
      'aadhaarBackId': 'f4',
      'orgBadgeFrontId': 'f5',
      'orgBadgeBackId': 'f6',
      'orgBadgeBackFileName': 'badge-back.png',
    });

    final restored = LiaisonOfficerDto.fromJson(
      Map<String, dynamic>.from(
        jsonDecode(jsonEncode(original.toJson())) as Map,
      ),
    );

    expect(restored.documentFileIds.length, 6);
    expect(restored.photoFileName, 'photo.jpg');
    expect(restored.orgBadgeBackFileName, 'badge-back.png');
    expect(restored.profileStatus, 'COMPLETED');
    expect(restored.salutationName, 'Mr.');
    expect(restored.genderName, 'Male');
    expect(restored.hasPrevLoExp, true);
    expect(restored.yearsOfExperience, 3);
    expect(restored.trouserWaist, 32);
    expect(restored.languages, ['English', 'Hindi']);
  });
}
