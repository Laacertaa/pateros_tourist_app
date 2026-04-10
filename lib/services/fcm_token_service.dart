import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

class FcmTokenService {
  static final FirebaseAuth _auth = FirebaseAuth.instance;
  static final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  static final FirebaseMessaging _messaging = FirebaseMessaging.instance;

  /// Call this after user signs in or the app starts
  static Future<void> saveUserFcmToken() async {
    final user = _auth.currentUser;
    if (user == null) {
      debugPrint("❌ No user logged in. Skipping FCM token save.");
      return;
    }

    try {
      final token = await _messaging.getToken();
      if (token == null) {
        debugPrint("⚠️ Could not get FCM token.");
        return;
      }

      await _firestore.collection('users').doc(user.uid).update({
        'fcmToken': token,
      });

      debugPrint("✅ Saved FCM token for user ${user.uid}: $token");
    } catch (e) {
      debugPrint("❌ Error saving FCM token: $e");
    }
  }

  /// Handle token refresh
  static void listenForTokenRefresh() {
    _messaging.onTokenRefresh.listen((newToken) async {
      final user = _auth.currentUser;
      if (user != null) {
        await _firestore.collection('users').doc(user.uid).update({
          'fcmToken': newToken,
        });
        debugPrint("🔄 Updated FCM token for user ${user.uid}");
      }
    });
  }
}
