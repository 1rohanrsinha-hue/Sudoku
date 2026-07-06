import 'package:cloud_firestore/cloud_firestore.dart';

enum Region {
  africa,
  asia,
  europe,
  northAmerica,
  southAmerica,
  oceania,
  antarctica;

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
      case Region.antarctica:
        return 'Antarctica';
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

  // "Complete" = all three fields present and non-empty. A missing doc
  // (doc.data() == null) is the commit-5 partial-failure recovery case —
  // AuthGate routes those users back to profile completion.
  Future<bool> isProfileComplete(String uid) async {
    final doc = await FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .get();
    final data = doc.data();
    return data != null &&
        (data['firstName'] as String?)?.isNotEmpty == true &&
        (data['lastName'] as String?)?.isNotEmpty == true &&
        (data['region'] as String?)?.isNotEmpty == true;
  }
}
