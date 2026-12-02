import 'dart:convert';
import 'dart:typed_data';

/// The signed-in user's profile, as stored on the backend.
class UserProfile {
  const UserProfile({
    required this.name,
    required this.email,
    this.phone,
    this.dob,
    this.bio,
    this.avatarBase64,
  });

  final String name;

  /// Read-only: it is the login identity.
  final String email;
  final String? phone;
  final DateTime? dob;
  final String? bio;

  /// JPEG bytes, base64-encoded (the app resizes before upload).
  final String? avatarBase64;

  Uint8List? get avatarBytes {
    final data = avatarBase64;
    if (data == null || data.isEmpty) return null;
    try {
      return base64Decode(data);
    } on FormatException {
      return null;
    }
  }

  factory UserProfile.fromJson(Map<String, dynamic> json) => UserProfile(
        name: json['name'] as String,
        email: json['email'] as String,
        phone: json['phone'] as String?,
        dob: json['dob'] == null ? null : DateTime.tryParse(json['dob'] as String),
        bio: json['bio'] as String?,
        avatarBase64: json['avatar'] as String?,
      );

  /// Body for `PUT /api/me`. Every editable field is sent so null clears it.
  Map<String, Object?> toUpdateJson() => {
        'name': name,
        'phone': phone,
        'dob': dob == null ? null : _dateOnly(dob!),
        'bio': bio,
        'avatar': avatarBase64,
      };

  /// Full copy for the on-device cache.
  Map<String, Object?> toCacheJson() => {
        'name': name,
        'email': email,
        'phone': phone,
        'dob': dob == null ? null : _dateOnly(dob!),
        'bio': bio,
        'avatar': avatarBase64,
      };

  static String _dateOnly(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}
