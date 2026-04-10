import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

class CreatePostPage extends StatefulWidget {
  final Map<String, dynamic> spot;
  const CreatePostPage({super.key, required this.spot});

  @override
  State<CreatePostPage> createState() => _CreatePostPageState();
}

class _CreatePostPageState extends State<CreatePostPage> {
  File? _image;
  final _captionController = TextEditingController();
  bool _isUploading = false;

  // State to hold the currently selected spot (editable)
  late Map<String, dynamic> _currentSpot;
  // Load all spots for the dropdown menu
  Stream<QuerySnapshot<Map<String, dynamic>>> _spotStream() {
    return FirebaseFirestore.instance
        .collection('spots')
        .orderBy('name')
        .snapshots();
  }

  final picker = ImagePicker();
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  @override
  void initState() {
    super.initState();
    // Initialize the current spot with the one passed in the constructor
    _currentSpot = widget.spot;
  }

  @override
  void dispose() {
    _captionController.dispose();
    super.dispose();
  }

  // Modified _pickImage to allow gallery or camera (kept from original)
  Future<void> _pickImage() async {
    showModalBottomSheet(
      context: context,
      builder: (_) => SafeArea(
        child: Wrap(
          children: [
            ListTile(
              leading: const Icon(Icons.photo_library),
              title: const Text('Choose from Gallery'),
              onTap: () async {
                Navigator.of(context).pop();
                final pickedFile =
                    await picker.pickImage(source: ImageSource.gallery);
                if (pickedFile != null) {
                  setState(() => _image = File(pickedFile.path));
                }
              },
            ),
            ListTile(
              leading: const Icon(Icons.camera_alt),
              title: const Text('Take a Photo'),
              onTap: () async {
                Navigator.of(context).pop();
                final pickedFile =
                    await picker.pickImage(source: ImageSource.camera);
                if (pickedFile != null) {
                  setState(() => _image = File(pickedFile.path));
                }
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _uploadPost() async {
    if (_image == null) return;
    setState(() => _isUploading = true);

    try {
      final uid = _auth.currentUser!.uid;
      final fileName = DateTime.now().millisecondsSinceEpoch.toString();
      final ref = FirebaseStorage.instance.ref().child('posts/$fileName.jpg');
      await ref.putFile(_image!);
      final url = await ref.getDownloadURL();

      await _firestore.collection('posts').add({
        'spotId': _currentSpot['id'],
        'user': uid,
        'image': url,
        'caption': _captionController.text.trim(),
        'createdAt': FieldValue.serverTimestamp(),
      });

      if (!mounted) return;
      Navigator.pop(context);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Upload failed: $e')));
    } finally {
      if (mounted) setState(() => _isUploading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Upload Post')),
      body: SingleChildScrollView(
        // Changed to SingleChildScrollView for safety
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            // 🎯 NEW: Dropdown for Spot Selection
            StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: _spotStream(),
              builder: (context, snapshot) {
                if (!snapshot.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }

                final spots =
                    snapshot.data!.docs.map((doc) => doc.data()).toList();

                // Ensure current selected spot matches Firestore version
                if (!spots.any((s) => s['id'] == _currentSpot['id'])) {
                  _currentSpot = spots.first;
                }

                return DropdownButtonFormField<Map<String, dynamic>>(
                  decoration: const InputDecoration(
                    labelText: 'Tourist Spot',
                    border: OutlineInputBorder(),
                  ),
                  value: spots.firstWhere(
                    (spot) => spot['id'] == _currentSpot['id'],
                    orElse: () => spots.first,
                  ),
                  items: spots.map((spot) {
                    return DropdownMenuItem<Map<String, dynamic>>(
                      value: spot,
                      child: Text(spot['name']),
                    );
                  }).toList(),
                  onChanged: (value) {
                    if (value != null) {
                      setState(() => _currentSpot = value);
                    }
                  },
                  isExpanded: true,
                );
              },
            ),
            const SizedBox(height: 16),

            // Image Picker Area (Original Logic)
            GestureDetector(
              onTap: _pickImage,
              child: _image != null
                  ? Image.file(_image!, height: 200, fit: BoxFit.cover)
                  : Container(
                      height: 200,
                      color: Colors.grey[300],
                      child: const Center(child: Text('Tap to select image')),
                    ),
            ),
            const SizedBox(height: 16),

            // Caption Field (Original Logic)
            TextField(
              controller: _captionController,
              decoration: const InputDecoration(hintText: 'Caption'),
            ),
            const SizedBox(height: 16),

            // Upload Button (Original Logic)
            ElevatedButton(
              onPressed: _isUploading ? null : _uploadPost,
              child: _isUploading
                  ? const CircularProgressIndicator(color: Colors.white)
                  : const Text('Upload'),
            ),
          ],
        ),
      ),
    );
  }
}
