import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:image_picker/image_picker.dart';
import 'package:image_cropper/image_cropper.dart';
import 'package:pateros_tourist_app/screens/contact_us_page.dart';
import 'package:pateros_tourist_app/screens/about_us_page.dart';
import 'package:pateros_tourist_app/screens/home_page.dart';
import 'package:pateros_tourist_app/screens/timeline_page.dart';
import 'package:pateros_tourist_app/screens/tourist_map_page.dart';
import 'package:pateros_tourist_app/screens/create_post_page.dart';

class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key});

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage>
    with TickerProviderStateMixin {
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseStorage _storage = FirebaseStorage.instance;

  String _firstName = '';
  String _lastName = '';
  String _username = '';
  String _email = '';
  String _avatarUrl = '';
  bool _isUploading = false;

  int _selectedIndex = 3; // Profile tab active by default

  List<Map<String, dynamic>> _spots = [];

  @override
  void initState() {
    super.initState();
    _loadUserData();
    _loadSpotsFromFirestore();
  }

  Future<void> _loadSpotsFromFirestore() async {
    try {
      final snapshot = await _firestore.collection('spots').get();
      final spots = snapshot.docs.map((d) {
        final data = d.data();
        data['id'] = d.id;
        return data;
      }).toList();
      if (mounted) setState(() => _spots = spots.cast<Map<String, dynamic>>());
    } catch (e) {
      debugPrint('Error loading spots from Firestore: $e');
    }
  }

  Future<void> _loadUserData() async {
    final user = _auth.currentUser;
    if (user == null) return;

    try {
      await user.reload();
      final userDoc = await _firestore.collection('users').doc(user.uid).get();
      final data = userDoc.data() ?? {};

      if (mounted) {
        setState(() {
          _firstName = data['firstName'] ?? '';
          _lastName = data['lastName'] ?? '';
          _username = data['username'] ?? '';
          _avatarUrl = data['avatar'] ?? '';
          _email = data['email'] ?? '';
        });
      }
    } catch (e) {
      debugPrint('Error loading user data: $e');
    }
  }

  Future<void> _pickAvatar() async {
    try {
      final picked = await ImagePicker().pickImage(source: ImageSource.gallery);
      if (picked == null) return;

      final croppedFile = await ImageCropper().cropImage(
        sourcePath: picked.path,
        aspectRatio: const CropAspectRatio(ratioX: 1, ratioY: 1),
        uiSettings: [
          AndroidUiSettings(
            toolbarTitle: 'Crop Avatar',
            toolbarColor: Theme.of(context).primaryColor,
            toolbarWidgetColor: Colors.white,
            initAspectRatio: CropAspectRatioPreset.square,
            lockAspectRatio: true,
          ),
          IOSUiSettings(
            title: 'Crop Avatar',
            aspectRatioLockEnabled: true,
          ),
        ],
      );

      if (croppedFile == null) return;

      setState(() => _isUploading = true);
      final uploadedUrl = await _uploadAvatar(File(croppedFile.path));

      if (uploadedUrl != null) {
        final user = _auth.currentUser;
        if (user != null) {
          await _firestore
              .collection('users')
              .doc(user.uid)
              .update({'avatar': uploadedUrl});
          if (mounted) setState(() => _avatarUrl = uploadedUrl);
        }
      }
    } catch (e) {
      debugPrint('Error picking or cropping avatar: $e');
    } finally {
      if (mounted) setState(() => _isUploading = false);
    }
  }

  Future<String?> _uploadAvatar(File avatarFile) async {
    try {
      final user = _auth.currentUser;
      if (user == null) return null;
      final ref = _storage.ref().child('avatars/${user.uid}.jpg');
      await ref.putFile(avatarFile);
      return await ref.getDownloadURL();
    } catch (e) {
      debugPrint('Error uploading avatar: $e');
      return null;
    }
  }

  String _maskEmail(String email) {
    if (email.isEmpty || !email.contains('@')) return '';
    final parts = email.split('@');
    final name = parts[0];
    final domain = parts[1];
    final masked = name.length <= 2
        ? '***@$domain'
        : '${name[0]}***${name[name.length - 1]}@$domain';
    return masked;
  }

  String _maskPassword(String password) => '**' * 4;

  Future<void> _editTextField(String label, String currentValue) async {
    final controller = TextEditingController(text: currentValue);
    await showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: Text('Edit $label'),
        content: TextField(
          controller: controller,
          decoration: InputDecoration(hintText: 'Enter $label'),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () async {
              final newValue = controller.text.trim();
              if (newValue.isEmpty) return;

              final user = _auth.currentUser!;
              await _firestore
                  .collection('users')
                  .doc(user.uid)
                  .update({label.toLowerCase().replaceAll(' ', ''): newValue});

              setState(() {
                if (label == 'First Name') _firstName = newValue;
                if (label == 'Last Name') _lastName = newValue;
                if (label == 'Username') _username = newValue;
              });
              if (!mounted) return;
              Navigator.pop(context);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  Future<void> _editEmail() async {
    final currentEmailController = TextEditingController();
    final currentPasswordController = TextEditingController();
    final newEmailController = TextEditingController();

    await showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Edit Email'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: currentEmailController,
              keyboardType: TextInputType.emailAddress,
              decoration:
                  const InputDecoration(hintText: 'Enter current email'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: currentPasswordController,
              obscureText: true,
              decoration:
                  const InputDecoration(hintText: 'Enter current password'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: newEmailController,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(hintText: 'Enter new email'),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () async {
              final currentEmail = currentEmailController.text.trim();
              final currentPassword = currentPasswordController.text.trim();
              final newEmail = newEmailController.text.trim();

              if (currentEmail.isEmpty ||
                  currentPassword.isEmpty ||
                  newEmail.isEmpty) {
                ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Please fill in all fields')));
                return;
              }

              // Firestore pre-check for existing email
              final existing = await FirebaseFirestore.instance
                  .collection('users')
                  .where('email', isEqualTo: newEmail)
                  .get();

              if (existing.docs.isNotEmpty) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text(
                      '⚠️ The email is currently in use. Try another one instead.',
                    ),
                  ),
                );
                return;
              }

              try {
                final user = _auth.currentUser!;
                final cred = EmailAuthProvider.credential(
                    email: user.email!, password: currentPassword);
                await user.reauthenticateWithCredential(cred);

                // enforce verification email before login
                await user.verifyBeforeUpdateEmail(newEmail);

                // update Firestore immediately
                await FirebaseFirestore.instance
                    .collection('users')
                    .doc(user.uid)
                    .update({'email': newEmail});

                setState(() => _email = newEmail);

                // automatic logout after email update
                if (!mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                    content: Text(
                        'Email change initiated. Check your NEW email to verify. Logging out for security.')));
                await _auth.signOut();
                if (!mounted) return;
                Navigator.of(context)
                    .pushNamedAndRemoveUntil('/', (route) => false);
              } on FirebaseAuthException catch (e) {
                if (!mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                    content: Text('Error updating email: ${e.message}')));
              }
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  Future<void> _editPassword() async {
    final currentPasswordController = TextEditingController();
    final newPasswordController = TextEditingController();

    await showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Edit Password'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: currentPasswordController,
              obscureText: true,
              decoration:
                  const InputDecoration(hintText: 'Enter current password'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: newPasswordController,
              obscureText: true,
              decoration: const InputDecoration(hintText: 'Enter new password'),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () async {
              final currentPassword = currentPasswordController.text.trim();
              final newPassword = newPasswordController.text.trim();
              if (currentPassword.isEmpty || newPassword.isEmpty) return;

              try {
                final user = _auth.currentUser!;
                final cred = EmailAuthProvider.credential(
                    email: user.email!, password: currentPassword);
                await user.reauthenticateWithCredential(cred);
                await user.updatePassword(newPassword);

                if (!mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                    content: Text('Password updated successfully')));
                Navigator.pop(context);
              } on FirebaseAuthException catch (e) {
                if (!mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                    content: Text('Error updating password: ${e.message}')));
              }
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  void _logout(BuildContext context) async {
    await _auth.signOut();
    if (!mounted) return;
    Navigator.of(context).pushNamedAndRemoveUntil('/', (route) => false);
  }

  void _onItemTapped(int index) {
    if (_selectedIndex == index) return;

    switch (index) {
      case 0:
        _navigateTo(context, const HomePage());
        break;
      case 1:
        _navigateTo(context, const TouristMapPage());
        break;
      case 2:
        _navigateTo(context, const TimelinePage());
        break;
      case 3:
        break; // already here
    }

    setState(() => _selectedIndex = index);
  }

  void _navigateTo(BuildContext context, Widget page) {
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(builder: (_) => page),
    );
  }

  Widget _buildProfileRow(String label, String value,
      {bool isEmail = false, bool isPassword = false}) {
    final bool isEditable = isEmail ||
        isPassword ||
        label == 'First Name' ||
        label == 'Last Name' ||
        label == 'Username';
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 6),
      child: ListTile(
        title: Text(label),
        subtitle: Text(value),
        trailing: isEditable
            ? IconButton(
                icon: const Icon(Icons.edit),
                onPressed: () {
                  if (isEmail) {
                    _editEmail();
                  } else if (isPassword) {
                    _editPassword();
                  } else {
                    _editTextField(label, value);
                  }
                },
              )
            : null,
      ),
    );
  }

  Widget _buildNavItem(IconData icon, String label, int index) {
    final bool isActive = _selectedIndex == index;

    return InkWell(
      onTap: () => _onItemTapped(index),
      borderRadius: BorderRadius.circular(50),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 250),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        decoration: BoxDecoration(
          color: isActive
              ? Theme.of(context).primaryColor.withAlpha((0.15 * 255).round())
              : Colors.transparent,
          borderRadius: BorderRadius.circular(50),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon,
                color: isActive ? Theme.of(context).primaryColor : Colors.grey),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                color: isActive ? Theme.of(context).primaryColor : Colors.grey,
                fontWeight: isActive ? FontWeight.bold : FontWeight.normal,
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('My Profile'),
        automaticallyImplyLeading: false,
        actions: [
          IconButton(
              icon: const Icon(Icons.logout), onPressed: () => _logout(context))
        ],
      ),
      floatingActionButton: Transform.translate(
        offset: const Offset(0, 10),
        child: FloatingActionButton(
          onPressed: () {
            if (_spots.isNotEmpty) {
              Navigator.push(
                context,
                MaterialPageRoute(
                    builder: (_) => CreatePostPage(spot: _spots.first)),
              );
            } else {
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                  content:
                      Text('No tourist spots available to create a post.')));
            }
          },
          elevation: 2.0,
          backgroundColor: Theme.of(context).primaryColor,
          child: const Icon(Icons.add, color: Colors.white),
        ),
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerDocked,
      bottomNavigationBar: BottomAppBar(
        shape: const CircularNotchedRectangle(),
        notchMargin: 8.0,
        child: SizedBox(
          height: 60,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _buildNavItem(Icons.home, 'Home', 0),
              _buildNavItem(Icons.map, 'Map', 1),
              const SizedBox(width: 30),
              _buildNavItem(Icons.timeline, 'Feed', 2),
              _buildNavItem(Icons.person, 'Profile', 3),
            ],
          ),
        ),
      ),
      body: RefreshIndicator(
        onRefresh: _loadUserData,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 80),
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            GestureDetector(
              onTap: _isUploading ? null : _pickAvatar,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  CircleAvatar(
                    radius: 60,
                    backgroundColor: const Color.fromARGB(50, 128, 128, 128),
                    child: ClipOval(
                      child: _avatarUrl.isNotEmpty
                          ? Image.network(
                              _avatarUrl,
                              width: 120,
                              height: 120,
                              fit: BoxFit.cover,
                            )
                          : const Icon(Icons.person,
                              size: 60, color: Colors.white),
                    ),
                  ),
                  if (_isUploading)
                    Container(
                      width: 120,
                      height: 120,
                      decoration: BoxDecoration(
                        color: Colors.black.withAlpha((0.4 * 255).round()),
                        shape: BoxShape.circle,
                      ),
                      child: const Center(
                        child: CircularProgressIndicator(color: Colors.white),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            _buildProfileRow('First Name', _firstName),
            _buildProfileRow('Last Name', _lastName),
            _buildProfileRow('Username', _username),
            _buildProfileRow('Email', _maskEmail(_email), isEmail: true),
            _buildProfileRow('Password', _maskPassword(''), isPassword: true),
            const SizedBox(height: 20),
            ElevatedButton.icon(
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const ContactUsPage()),
                );
              },
              icon: const Icon(Icons.contact_mail),
              label: const Text('Contact Us'),
            ),
            const SizedBox(height: 10),
            ElevatedButton.icon(
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const AboutUsPage()),
                );
              },
              icon: const Icon(Icons.info),
              label: const Text('About Us'),
            ),
          ],
        ),
      ),
    );
  }
}
