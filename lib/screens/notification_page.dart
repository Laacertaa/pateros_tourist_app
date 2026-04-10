import 'dart:async';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:intl/intl.dart';
import 'package:pateros_tourist_app/screens/spot_detail_page.dart';
import 'package:pateros_tourist_app/screens/post_detail_page.dart';

class NotificationPage extends StatefulWidget {
  const NotificationPage({super.key});

  @override
  State<NotificationPage> createState() => _NotificationPageState();
}

class _NotificationPageState extends State<NotificationPage> {
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final Map<String, String> _usernamesCache = {};
  final Map<String, String> _avatarsCache = {};
  final ValueNotifier<bool> _isExpanded = ValueNotifier(false);
  final Map<String, Map<String, dynamic>> _spotsCache = {};
  Timer? _collapseTimer;

  @override
  void initState() {
    super.initState();
    _markAllAsRead();
  }

  @override
  void dispose() {
    _collapseTimer?.cancel();
    _isExpanded.dispose();
    super.dispose();
  }

  Future<void> _markAllAsRead() async {
    final user = _auth.currentUser;
    if (user == null) return;
    try {
      final unread = await _firestore
          .collection('users')
          .doc(user.uid)
          .collection('notifications')
          .where('isRead', isEqualTo: false)
          .get();

      if (unread.docs.isEmpty) return;

      final batch = _firestore.batch();
      for (final doc in unread.docs) {
        batch.update(doc.reference, {'isRead': true});
      }
      await batch.commit();
    } catch (e) {
      debugPrint('Error marking as read: $e');
    }
  }

  Future<void> _clearAllNotifications() async {
    final user = _auth.currentUser;
    if (user == null) return;
    try {
      final snap = await _firestore
          .collection('users')
          .doc(user.uid)
          .collection('notifications')
          .get();

      final batch = _firestore.batch();
      for (final doc in snap.docs) {
        batch.delete(doc.reference);
      }
      await batch.commit();
    } catch (e) {
      debugPrint('Error clearing notifications: $e');
    }
  }

  Future<Map<String, String>> _fetchUserInfo(String userId) async {
    if (_usernamesCache.containsKey(userId)) {
      return {
        'username': _usernamesCache[userId]!,
        'avatar': _avatarsCache[userId] ?? ''
      };
    }
    try {
      final doc = await _firestore.collection('users').doc(userId).get();
      final data = doc.data();
      final username = data?['username'] as String? ?? 'Unknown';
      final avatar = data?['avatar'] as String? ?? '';
      _usernamesCache[userId] = username;
      _avatarsCache[userId] = avatar;
      return {'username': username, 'avatar': avatar};
    } catch (e) {
      debugPrint('Error fetching user info: $e');
      return {'username': 'Unknown', 'avatar': ''};
    }
  }

  Future<Map<String, dynamic>> _fetchSpotInfo(String spotId) async {
    if (_spotsCache.containsKey(spotId)) {
      return _spotsCache[spotId]!;
    }

    try {
      final doc = await _firestore.collection('spots').doc(spotId).get();
      if (!doc.exists) {
        return {'id': spotId, 'name': 'Unknown Spot', 'image': ''};
      }

      final data = doc.data()!;
      _spotsCache[spotId] = data;
      return data;
    } catch (e) {
      debugPrint('Error fetching spot info: $e');
      return {'id': spotId, 'name': 'Unknown Spot', 'image': ''};
    }
  }

  String _getGroupLabel(DateTime date) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final yesterday = today.subtract(const Duration(days: 1));
    if (date.isAfter(today)) return 'Today';
    if (date.isAfter(yesterday)) return 'Yesterday';
    if (date.isAfter(today.subtract(const Duration(days: 30)))) {
      return 'Last 30 Days';
    }
    return 'Older';
  }

  Widget _buildNotificationCard(DocumentSnapshot notifSnap) {
    final data = notifSnap.data() as Map<String, dynamic>? ?? {};
    final fromUserId = data['fromUserId'] as String? ?? '';
    final type = data['type'] as String? ?? 'unknown';
    final replyText = data['text'] as String? ?? '';
    final spotId = data['spotId'] as String? ?? '';
    final postId = data['postId'] as String? ?? '';
    final timestamp = data['createdAt'] as Timestamp?;

    final formattedDate = timestamp != null
        ? DateFormat('MMM d, yyyy @ h:mm a').format(timestamp.toDate())
        : 'Unknown date';

    return FutureBuilder<Map<String, dynamic>>(
      future: _fetchSpotInfo(spotId),
      builder: (context, spotSnapshot) {
        final spot = spotSnapshot.data ??
            {'id': spotId, 'name': 'Unknown Spot', 'image': ''};

        return FutureBuilder<Map<String, String>>(
          future: _fetchUserInfo(fromUserId),
          builder: (context, snapshot) {
            final userInfo = snapshot.data ??
                {
                  'username': fromUserId.isNotEmpty
                      ? fromUserId.substring(0, 8)
                      : 'User',
                  'avatar': ''
                };

            final username = userInfo['username']!;
            final avatarUrl = userInfo['avatar']!;

            String message;
            switch (type) {
              case 'like':
                message = '$username liked your post.';
                break;
              case 'comment':
                message = '$username commented: "$replyText"';
                break;
              case 'reply':
                message = '$username replied: "$replyText"';
                break;
              case 'reply_on_post':
                message =
                    '$username replied to a comment on your post: "$replyText"';
                break;
              default:
                message = '$username interacted with your post.';
            }

            return Card(
              margin: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
              child: ListTile(
                leading: CircleAvatar(
                  radius: 22,
                  backgroundColor: Theme.of(context)
                      .primaryColor
                      .withAlpha((0.2 * 255).round()),
                  backgroundImage:
                      avatarUrl.isNotEmpty ? NetworkImage(avatarUrl) : null,
                  child: avatarUrl.isEmpty
                      ? Icon(Icons.person,
                          color: Theme.of(context).primaryColor, size: 22)
                      : null,
                ),
                title: Text(message,
                    style: const TextStyle(fontWeight: FontWeight.w500)),
                subtitle: Text(
                  '$formattedDate\n${spot['name']}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                onTap: () {
                  if (postId.isNotEmpty) {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => PostDetailPage(
                          postId: postId,
                          isFromNotification: true,
                        ),
                      ),
                    );
                  } else {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => SpotDetailPage(spot: spot),
                      ),
                    );
                  }
                },
              ),
            );
          },
        );
      },
    );
  }

  void _expandCloseButton() {
    _collapseTimer?.cancel();
    _isExpanded.value = true;

    // auto-collapse after 2 seconds
    _collapseTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) _isExpanded.value = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final userId = _auth.currentUser?.uid;
    if (userId == null) {
      return const Scaffold(
        body: Center(child: Text('Please log in to see notifications.')),
      );
    }

    final notifStream = _firestore
        .collection('users')
        .doc(userId)
        .collection('notifications')
        .orderBy('createdAt', descending: true)
        .snapshots();

    final groupOrder = ['Today', 'Yesterday', 'Last 30 Days', 'Older'];

    return Scaffold(
      appBar: AppBar(
        title: const Text('Notifications'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12.0),
            child: ValueListenableBuilder<bool>(
              valueListenable: _isExpanded,
              builder: (context, expanded, _) {
                return AnimatedSwitcher(
                  duration: const Duration(milliseconds: 450),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  transitionBuilder: (child, animation) {
                    return FadeTransition(
                      opacity: animation,
                      child: SlideTransition(
                        position: Tween<Offset>(
                          begin: const Offset(0.3, 0),
                          end: Offset.zero,
                        ).animate(animation),
                        child: child,
                      ),
                    );
                  },
                  child: expanded
                      ? Row(
                          key: const ValueKey('expanded'),
                          children: [
                            IconButton(
                              icon: const Icon(Icons.close),
                              onPressed: () async {
                                // stop auto-collapse timer so it doesn't fight us
                                _collapseTimer?.cancel();

                                // clear notifications
                                await _clearAllNotifications();

                                // collapse the button and refresh UI (no navigation)
                                _isExpanded.value = false;
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                      content:
                                          Text('All notifications cleared')),
                                );
                                setState(() {});
                              },
                            ),
                            const SizedBox(
                                width: 1), // spacing so X isn't glued to text
                            GestureDetector(
                              onTap: () async {
                                _collapseTimer?.cancel();
                                await _clearAllNotifications();
                                _isExpanded.value = false;
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                      content:
                                          Text('All notifications cleared')),
                                );
                                setState(() {});
                              },
                              child: const Padding(
                                padding: EdgeInsets.only(right: 6.0),
                                child: Text(
                                  'Clear',
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        )
                      : IconButton(
                          key: const ValueKey('collapsed'),
                          icon: const Icon(Icons.close),
                          onPressed: _expandCloseButton,
                        ),
                );
              },
            ),
          ),
        ],
      ),
      body: StreamBuilder<QuerySnapshot>(
        stream: notifStream,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
            return const Center(child: Text('No notifications yet.'));
          }

          final notifs = snapshot.data!.docs;
          final grouped = <String, List<DocumentSnapshot>>{};

          for (final notif in notifs) {
            final ts = (notif['createdAt'] as Timestamp?)?.toDate();
            if (ts == null) continue;
            final group = _getGroupLabel(ts);
            grouped.putIfAbsent(group, () => []).add(notif);
          }

          return ListView(
            children: groupOrder.where(grouped.containsKey).map((label) {
              final items = grouped[label]!;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    child: Text(label,
                        style: const TextStyle(
                            fontSize: 18, fontWeight: FontWeight.bold)),
                  ),
                  ...items.map(_buildNotificationCard),
                ],
              );
            }).toList(),
          );
        },
      ),
    );
  }
}
