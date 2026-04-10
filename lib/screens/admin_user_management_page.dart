import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

class AdminUserManagementPage extends StatefulWidget {
  const AdminUserManagementPage({super.key});

  @override
  State<AdminUserManagementPage> createState() =>
      _AdminUserManagementPageState();
}

class _AdminUserManagementPageState extends State<AdminUserManagementPage> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;
  String _searchQuery = '';

  String get _currentUserId => _auth.currentUser?.uid ?? '';

  // 1. Toggle Admin Status
  Future<void> _toggleAdminStatus(
      String userId, String userName, bool currentStatus) async {
    final newStatus = !currentStatus;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(newStatus ? 'Grant Admin Access' : 'Revoke Admin Access'),
        content: Text(
            'Are you sure you want to ${newStatus ? 'grant' : 'revoke'} administrative privileges for "$userName"?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: ElevatedButton.styleFrom(
                backgroundColor: newStatus ? Colors.green : Colors.orange),
            child: Text(newStatus ? 'Grant' : 'Revoke',
                style: const TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      try {
        // --- Core Logic: Update the isAdmin field ---
        await _firestore.collection('users').doc(userId).update({
          'isAdmin': newStatus,
        });
        // Note: For a real-world app, you should also update the user's
        // Firebase Auth custom claims using the Admin SDK from a backend function.
        // This makes sure the user can't spoof their role.

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
                content: Text(
                    '✅ Admin status for "$userName" ${newStatus ? 'granted' : 'revoked'}!')),
          );
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('❌ Error updating user role: $e')),
          );
        }
      }
    }
  }

  // 2. Delete User Profile
  Future<void> _deleteUser(String userId, String userName) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Confirm User Deletion'),
        content: Text(
            'Are you sure you want to delete the user profile for "$userName"?\n\n⚠️ This will delete all their posts, comments, and likes from Firestore. The Firebase Auth account must still be deleted manually.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            child: const Text('Delete Profile',
                style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    try {
      // 1. Delete all posts by the user
      final userPosts = await _firestore
          .collection('posts')
          .where('userId', isEqualTo: userId)
          .get();
      for (var post in userPosts.docs) {
        // Delete comments & likes inside each post
        final comments = await post.reference.collection('comments').get();
        for (var comment in comments.docs) {
          await comment.reference.delete();
        }
        final likes = await post.reference.collection('likes').get();
        for (var like in likes.docs) {
          await like.reference.delete();
        }
        await post.reference.delete();
      }

      // 2. Delete all comments made by the user on other posts
      final allPosts = await _firestore.collection('posts').get();
      for (var post in allPosts.docs) {
        final userComments = await post.reference
            .collection('comments')
            .where('userId', isEqualTo: userId)
            .get();
        for (var comment in userComments.docs) {
          await comment.reference.delete();
        }

        // Optional: Delete likes made by the user
        final userLikes = await post.reference
            .collection('likes')
            .where('userId', isEqualTo: userId)
            .get();
        for (var like in userLikes.docs) {
          await like.reference.delete();
        }
      }

      // 3. Finally delete the user document
      await _firestore.collection('users').doc(userId).delete();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content:
                  Text('✅ User profile "$userName" and related data deleted!')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('❌ Error deleting user: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16.0),
            child: TextField(
              decoration: InputDecoration(
                labelText: 'Search Users by Name or Email',
                prefixIcon: const Icon(Icons.search),
                border:
                    OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onChanged: (value) {
                setState(() {
                  _searchQuery = value.toLowerCase();
                });
              },
            ),
          ),
          Expanded(
            child: StreamBuilder<QuerySnapshot>(
              stream: _firestore.collection('users').snapshots(),
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Center(child: Text('Error: ${snapshot.error}'));
                }
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }

                // Filter out the current user (admin cannot manage themselves)
                final userDocs = snapshot.data!.docs.where((doc) {
                  if (doc.id == _currentUserId) return false;

                  final data = doc.data() as Map<String, dynamic>;
                  final fullName =
                      '${data['firstName'] ?? ''} ${data['lastName'] ?? ''}'
                          .toLowerCase();
                  final email = (data['email'] as String? ?? '').toLowerCase();

                  return fullName.contains(_searchQuery) ||
                      email.contains(_searchQuery);
                }).toList();

                if (userDocs.isEmpty) {
                  return const Center(
                      child: Text('No other user accounts found.'));
                }

                return ListView.builder(
                  itemCount: userDocs.length,
                  itemBuilder: (context, index) {
                    final doc = userDocs[index];
                    final data = doc.data() as Map<String, dynamic>;
                    final firstName = data['firstName'] ?? 'N/A';
                    final lastName = data['lastName'] ?? 'N/A';
                    final email = data['email'] ?? 'N/A';
                    // --- Check the isAdmin field, defaulting to false ---
                    final isAdmin = data['isAdmin'] == true;

                    return Card(
                      margin: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 8),
                      child: ListTile(
                        leading: CircleAvatar(
                          backgroundColor: isAdmin
                              ? Colors.teal.shade100
                              : Colors.blue.shade100,
                          child: Icon(
                              isAdmin
                                  ? Icons.admin_panel_settings
                                  : Icons.person,
                              color: isAdmin ? Colors.teal : Colors.blue),
                        ),
                        title: Text('$firstName $lastName',
                            style:
                                const TextStyle(fontWeight: FontWeight.bold)),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(email),
                            Text(
                              isAdmin
                                  ? 'Role: Administrator'
                                  : 'Role: Regular User',
                              style: TextStyle(
                                  color: isAdmin
                                      ? Colors.teal.shade700
                                      : Colors.blue.shade700,
                                  fontWeight: FontWeight.w600),
                            ),
                          ],
                        ),
                        isThreeLine: true,
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            // Admin Toggle Button
                            Tooltip(
                              message: isAdmin ? 'Revoke Admin' : 'Grant Admin',
                              child: IconButton(
                                icon: Icon(
                                    isAdmin
                                        ? Icons.person_remove
                                        : Icons.person_add,
                                    color:
                                        isAdmin ? Colors.orange : Colors.green),
                                onPressed: () => _toggleAdminStatus(
                                    doc.id, '$firstName $lastName', isAdmin),
                              ),
                            ),
                            // Delete Button
                            IconButton(
                              icon: const Icon(Icons.delete, color: Colors.red),
                              onPressed: () =>
                                  _deleteUser(doc.id, '$firstName $lastName'),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
