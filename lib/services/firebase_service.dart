import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'dart:io';

class FirebaseService {
  final _db = FirebaseFirestore.instance;
  final _storage = FirebaseStorage.instance;

  // Now accepts 4 positional arguments: spotId, userId, caption, and imageFile (File object)
  Future<void> createPost(
      String spotId, String userId, String caption, File imageFile) async {
    // Generate a unique file name for storage
    final fileName = DateTime.now().millisecondsSinceEpoch.toString();

    // ✅ FIX: Use ONLY .child() for Firebase Storage Reference
    // The path is structured for organization: 'spots/[spotId]/posts/[fileName]'
    final ref = _storage
        .ref()
        .child('spots')
        .child(spotId)
        .child('posts')
        .child(fileName);

    // Upload the File object
    await ref.putFile(imageFile);
    final url = await ref.getDownloadURL();

    // Save post metadata to Firestore
    await _db.collection('spots').doc(spotId).collection('posts').add({
      'user': userId,
      'image': url,
      'caption': caption, // Save the caption
      'createdAt': FieldValue.serverTimestamp(),
    });
  }
}
