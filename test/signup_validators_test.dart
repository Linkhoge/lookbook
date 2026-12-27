import 'package:flutter_test/flutter_test.dart';
import 'package:lookbook_app/validators/signup_validators.dart';

void main() {
  test('accepts a setu email regardless of case or surrounding spaces', () {
    expect(SignUpValidators.isSchoolEmail(' Jamie@SETU.IE '), isTrue);
  });

  test('rejects invalid addresses and other domains', () {
    expect(SignUpValidators.isSchoolEmail('jamie@example.com'), isFalse);
    expect(SignUpValidators.isSchoolEmail('not an email'), isFalse);
  });
}
