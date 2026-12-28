import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../models/user_profile.dart';
import 'storage_service.dart';

/// Sync family profiles between local SharedPreferences (the source
/// of truth while the app runs) and Firestore at
/// users/{uid}/family/{pid} (the source of truth across devices).
///
/// Local → remote is fire-and-forget: every call to
/// StorageService._saveFamilyProfiles triggers a push, debounced only
/// by whichever network stack the Firestore SDK happens to be on. A
/// failed push is forgotten — the next local mutation will retry the
/// whole set.
///
/// Remote → local runs once per splash when the local family list is
/// empty but the user is signed in. The common case is a fresh
/// install / new device where the user has prior family entries on
/// their old phone; without this they'd have to retype every family
/// member they'd added.
///
/// The family document id is derived deterministically from name +
/// DOB + place so a same-person profile pushed from two devices
/// doesn't duplicate. Same content → same id → the second write
/// overwrites the first with identical fields.
class FamilySyncService {
  static FirebaseFirestore get _db => FirebaseFirestore.instance;

  static String? _uid() => FirebaseAuth.instance.currentUser?.uid;

  /// Stable id from name + DOB + (if present) placeOfBirth. Hashes
  /// are not reversible — the profile data itself is in the doc
  /// body. Length-prefixed so a name of "Ram" + "eshKumar..." can't
  /// collide with "Ramesh" + "Kumar...".
  static String familyDocId(UserProfile p) {
    final parts = [
      p.name.trim().toLowerCase(),
      p.dobFormatted,
      (p.placeOfBirth).trim().toLowerCase(),
    ];
    final key = parts.map((s) => '${s.length}:$s').join('|');
    return key
        .replaceAll(RegExp(r'[^a-z0-9|:]'), '-')
        .substring(0, key.length > 100 ? 100 : key.length);
  }

  /// Push the complete local family list to Firestore. Overwrites
  /// any doc with the same deterministic id (idempotent) and best-
  /// effort-deletes remote docs that no longer have a local twin.
  ///
  /// Called from StorageService after every family-list mutation.
  static Future<void> syncLocalToRemote() async {
    final uid = _uid();
    if (uid == null) return;
    try {
      final col = _db.collection('users/$uid/family');
      final local = StorageService.familyProfiles;
      // Push each local profile keyed by the stable id.
      final writeBatch = _db.batch();
      final keptIds = <String>{};
      for (final p in local) {
        final id = familyDocId(p);
        keptIds.add(id);
        writeBatch.set(col.doc(id), {
          'profile': p.toJson(),
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }
      await writeBatch.commit();

      // Prune remote docs that aren't in the local set any more.
      // Separate step because batch.delete can't skip-if-absent.
      final remoteSnap = await col.get();
      final toDelete = remoteSnap.docs
          .where((d) => !keptIds.contains(d.id))
          .toList();
      if (toDelete.isNotEmpty) {
        final deleteBatch = _db.batch();
        for (final d in toDelete) {
          deleteBatch.delete(d.reference);
        }
        await deleteBatch.commit();
      }
    } catch (_) {
      // Fire-and-forget: next local mutation retries the whole set.
    }
  }

  /// Pull remote family profiles and overwrite the local list,
  /// BUT only when the local list is empty (i.e. a fresh install).
  /// Prevents a scenario where a user adds a profile on device A
  /// while device B — still open on a stale local list — overwrites
  /// A's addition on next launch.
  ///
  /// Returns true if remote data was imported.
  static Future<bool> maybePullOnFirstRun() async {
    final uid = _uid();
    if (uid == null) return false;
    if (StorageService.familyProfiles.isNotEmpty) return false;
    try {
      final snap = await _db.collection('users/$uid/family').get();
      if (snap.docs.isEmpty) return false;
      for (final d in snap.docs) {
        final data = d.data();
        final profileMap = data['profile'] as Map<String, dynamic>?;
        if (profileMap == null) continue;
        try {
          final profile = UserProfile.fromJson(profileMap);
          await StorageService.addFamilyProfile(profile);
        } catch (_) {
          // Skip any corrupt entry, keep importing the others.
        }
      }
      return true;
    } catch (_) {
      return false;
    }
  }
}
