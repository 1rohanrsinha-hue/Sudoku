import 'package:cloud_firestore/cloud_firestore.dart';

enum Region {
  africa,
  asia,
  europe,
  northAmerica,
  southAmerica,
  oceania;

  String get displayName {
    switch (this) {
      case Region.africa:
        return 'Africa';
      case Region.asia:
        return 'Asia';
      case Region.europe:
        return 'Europe';
      case Region.northAmerica:
        return 'North America';
      case Region.southAmerica:
        return 'South America';
      case Region.oceania:
        return 'Oceania';
    }
  }
}

class ProfileService {
  Future<void> writeProfile({
    required String uid,
    required String email,
    required String firstName,
    required String lastName,
    required Region region,
  }) {
    return FirebaseFirestore.instance.collection('users').doc(uid).set({
      'firstName': firstName,
      'lastName': lastName,
      'email': email,
      'region': region.name,
    });
  }

  // Deletes the profile doc. Account deletion calls this BEFORE deleting the
  // Auth user, while the owner-lock rule (request.auth.uid == uid) still
  // permits the write — the reverse order would strand a doc no one can ever
  // delete. Idempotent: Firestore treats deleting a missing doc as success,
  // so retrying after a partial failure is safe.
  Future<void> deleteProfile(String uid) =>
      FirebaseFirestore.instance.collection('users').doc(uid).delete();

  // Superseded isProfileComplete(): AuthGate needs the completeness answer AND
  // the welcome screen needs firstName, and both come off the same document —
  // so this is one read serving both, not two reads racing each other.
  //
  // A missing doc returns null (the commit-5 partial-failure recovery case —
  // AuthGate routes those users back to profile completion). Missing individual
  // fields degrade to '' rather than throwing, so a half-written doc reads as
  // incomplete instead of crashing the gate.
  Future<UserProfile?> fetchProfile(String uid) async {
    final doc = await FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .get();
    final data = doc.data();
    if (data == null) return null;
    return UserProfile(
      firstName: (data['firstName'] as String?) ?? '',
      lastName: (data['lastName'] as String?) ?? '',
      region: (data['region'] as String?) ?? '',
    );
  }
}

class UserProfile {
  const UserProfile({
    required this.firstName,
    required this.lastName,
    required this.region,
  });

  final String firstName;
  final String lastName;
  final String region;

  // "Complete" = all three fields present and non-empty — the same rule the old
  // isProfileComplete() applied, moved onto the data it describes.
  bool get isComplete =>
      firstName.isNotEmpty && lastName.isNotEmpty && region.isNotEmpty;
}
