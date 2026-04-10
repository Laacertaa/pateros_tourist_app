import 'dart:io';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:image_picker/image_picker.dart';

class EditPostPage extends StatefulWidget {
  final DocumentSnapshot postSnap;

  const EditPostPage({super.key, required this.postSnap});

  @override
  EditPostPageState createState() => EditPostPageState();
}

class EditPostPageState extends State<EditPostPage> {
  late TextEditingController _captionController;
  File? _newImageFile;
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    final data = widget.postSnap.data() as Map<String, dynamic>;
    _captionController = TextEditingController(text: data['caption'] ?? '');
  }

  @override
  void dispose() {
    _captionController.dispose();
    super.dispose();
  }

  // Modified _pickImage to allow gallery or camera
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
                    await ImagePicker().pickImage(source: ImageSource.gallery);
                if (pickedFile != null) {
                  setState(() => _newImageFile = File(pickedFile.path));
                }
              },
            ),
            ListTile(
              leading: const Icon(Icons.camera_alt),
              title: const Text('Take a Photo'),
              onTap: () async {
                Navigator.of(context).pop();
                final pickedFile =
                    await ImagePicker().pickImage(source: ImageSource.camera);
                if (pickedFile != null) {
                  setState(() => _newImageFile = File(pickedFile.path));
                }
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<String?> _uploadImage(File imageFile) async {
    try {
      final ref = FirebaseStorage.instance.ref().child('post_images').child(
          '${widget.postSnap.id}_${DateTime.now().millisecondsSinceEpoch}');
      final uploadTask = ref.putFile(imageFile);
      final snapshot = await uploadTask;
      final downloadUrl = await snapshot.ref.getDownloadURL();
      return downloadUrl;
    } catch (e) {
      if (!mounted) return null;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Image upload failed: $e')),
      );
      return null;
    }
  }

  Future<void> _savePost() async {
    setState(() {
      _isLoading = true;
    });

    final Map<String, dynamic> updateData = {
      'caption': _captionController.text.trim(),
    };

    if (_newImageFile != null) {
      final imageUrl = await _uploadImage(_newImageFile!);
      if (imageUrl != null) {
        updateData['image'] = imageUrl;
      }
    }

    try {
      await FirebaseFirestore.instance
          .collection('posts')
          .doc(widget.postSnap.id)
          .update(updateData);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Post updated')));
      Navigator.pop(context);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Update failed: $e')));
    } finally {
      setState(() {
        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.postSnap.data() as Map<String, dynamic>;
    final currentImageUrl = data['image'] as String? ?? '';

    return Scaffold(
      appBar: AppBar(
        title: const Text('Edit Post'),
        backgroundColor: Colors.teal,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            GestureDetector(
              onTap: _pickImage,
              child: _newImageFile != null
                  ? Image.file(_newImageFile!, height: 250, fit: BoxFit.cover)
                  : currentImageUrl.isNotEmpty
                      ? Image.network(currentImageUrl,
                          height: 250, fit: BoxFit.cover)
                      : Container(
                          height: 250,
                          color: Colors.grey[300],
                          child:
                              const Center(child: Icon(Icons.image, size: 50))),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _captionController,
              maxLines: null,
              decoration: const InputDecoration(
                labelText: 'Caption',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 20),
            _isLoading
                ? const CircularProgressIndicator()
                : ElevatedButton(
                    onPressed: _savePost,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.teal,
                    ),
                    child: const Text('Save Changes'),
                  ),
          ],
        ),
      ),
    );
  }
}
