import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:intl/intl.dart';
import 'package:pateros_tourist_app/screens/create_post_page.dart';
import 'package:pateros_tourist_app/screens/edit_post_page.dart';
import 'package:pateros_tourist_app/screens/home_page.dart';
import 'package:pateros_tourist_app/screens/post_detail_page.dart';
import 'package:pateros_tourist_app/screens/profile_page.dart';
import 'package:pateros_tourist_app/screens/spot_detail_page.dart';
import 'package:pateros_tourist_app/screens/tourist_map_page.dart';
import '../services/notification_service.dart';

class TimelinePage extends StatefulWidget {
  const TimelinePage({super.key});

  @override
  State<TimelinePage> createState() => _TimelinePageState();
}

class _TimelinePageState extends State<TimelinePage> {
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  final Map<String, String> _usernamesCache = {};
  final Map<String, String> _avatarsCache = {};
  final Map<String, TextEditingController> _commentControllers = {};
  final Map<String, bool> _showCommentField = {};

  // NEW STATE FOR EXPAND/COLLAPSE
  final Map<String, bool> _showAllComments =
      {}; // Key: postId, Value: show all or just one
  final Map<String, bool> _showReplies =
      {}; // Key: commentId, Value: show replies or not

  int _selectedIndex = 2; // Timeline tab

  @override
  void initState() {
    super.initState();
  }

  @override
  void dispose() {
    for (var controller in _commentControllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _createNotification({
    required String toUserId,
    required String fromUserId,
    required String type,
    required String postId,
    String? commentId,
    String? text,
    String? spotId,
    Timestamp? createdAt,
  }) async {
    if (toUserId == fromUserId) return;

    await NotificationService().createNotification(
      toUserId: toUserId,
      fromUserId: fromUserId,
      type: type,
      postId: postId,
      commentId: commentId,
      text: text,
      spotId: spotId,
      createdAt: createdAt,
    );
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
      final username = doc.data()?['username'] as String? ?? 'Unknown';
      final avatar = doc.data()?['avatar'] as String? ?? '';
      _usernamesCache[userId] = username;
      _avatarsCache[userId] = avatar;
      return {'username': username, 'avatar': avatar};
    } catch (e) {
      debugPrint('Error fetching user info for $userId: $e');
      return {'username': 'Unknown', 'avatar': ''};
    }
  }

  // NEW: Fetch parent username logic for comment replies
  Future<Map<String, String>> _fetchParentUsername(
      String postId, String parentId) async {
    final snap = await FirebaseFirestore.instance
        .collection('posts')
        .doc(postId)
        .collection('comments')
        .doc(parentId)
        .get();
    if (!snap.exists) return {'username': 'Unknown'};
    final data = snap.data()!;
    final parentUser = await FirebaseFirestore.instance
        .collection('users')
        .doc(data['userId'])
        .get();
    if (!parentUser.exists) return {'username': 'Unknown'};
    return {'username': parentUser.data()!['username'] ?? 'Unknown'};
  }

  void _onItemTapped(int index) {
    if (_selectedIndex == index) return;
    switch (index) {
      case 0:
        Navigator.pushReplacement(
            context, MaterialPageRoute(builder: (_) => const HomePage()));
        break;
      case 1:
        Navigator.pushReplacement(
            context, MaterialPageRoute(builder: (_) => const TouristMapPage()));
        break;
      case 2:
        // Already Timeline
        break;
      case 3:
        Navigator.pushReplacement(
            context, MaterialPageRoute(builder: (_) => const ProfilePage()));
        break;
    }
    setState(() => _selectedIndex = index);
  }

  Future<void> _handleRefresh() async {
    if (mounted) setState(() {});
    await Future.delayed(const Duration(milliseconds: 400));
  }

  // NEW: Post comment logic from PostDetailPage, updated for TimelinePage.
  // Handles both top-level comments (replyToId=null) and nested replies.
  Future<void> _postComment(String postId, {String? replyToId}) async {
    final user = _auth.currentUser;
    if (user == null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Login required')));
      return;
    }
    final userId = user.uid;

    final controller = replyToId != null
        ? _commentControllers[replyToId] ??= TextEditingController()
        : _commentControllers[postId] ??= TextEditingController();
    final text = controller.text.trim();
    if (text.isEmpty) return;

    final now = Timestamp.now();
    final postSnap = await _firestore.collection('posts').doc(postId).get();
    final postOwnerId = postSnap.data()?['user'] as String? ?? '';
    final spotId = postSnap.data()?['spotId'] as String?;

    final docRef = await _firestore
        .collection('posts')
        .doc(postId)
        .collection('comments')
        .add({
      'text': text,
      'userId': userId,
      'createdAt': now,
      'edited': false,
      'replyTo': replyToId ?? '',
      // Add spotId to replies as well for easier indexing/queries if needed
      'spotId': spotId,
    });

    controller.clear();
    setState(() {
      if (replyToId != null) {
        _showCommentField[replyToId] = false;
        // Also hide reply field for the top-level post if it was open (unlikely here)
        _showCommentField[postId] = false;
      } else {
        _showCommentField[postId] = false;
      }
      // Ensure comments are visible after a new comment/reply is posted
      _showAllComments[postId] = true;
      if (replyToId != null) {
        // Show replies after posting a reply
        _showReplies[replyToId] = true;
      } else {
        // Show comments after posting a top-level comment
        _showAllComments[postId] = true;
      }
    });

    if (replyToId != null) {
      // Logic for replies (Notification to direct parent and post owner)
      final parentSnap = await _firestore
          .collection('posts')
          .doc(postId)
          .collection('comments')
          .doc(replyToId)
          .get();
      final parentUserId = parentSnap.data()?['userId'] as String? ?? '';

      // Notify parent commenter
      if (parentUserId.isNotEmpty && parentUserId != userId) {
        await _createNotification(
          toUserId: parentUserId,
          fromUserId: userId,
          type: 'reply',
          postId: postId,
          commentId: docRef.id,
          text: text,
          spotId: spotId,
          createdAt: now,
        );
      }

      // Also notify post owner if different from parent and replier
      if (postOwnerId.isNotEmpty &&
          postOwnerId != userId &&
          postOwnerId != parentUserId) {
        await _createNotification(
          toUserId: postOwnerId,
          fromUserId: userId,
          type: 'reply_on_post',
          postId: postId,
          commentId: docRef.id,
          text: text,
          spotId: spotId,
          createdAt: now,
        );
      }
    } else {
      // Logic for top-level comment (Notification to post owner)
      if (postOwnerId.isNotEmpty && postOwnerId != userId) {
        await _createNotification(
          toUserId: postOwnerId,
          fromUserId: userId,
          type: 'comment',
          postId: postId,
          commentId: docRef.id,
          text: text,
          spotId: spotId,
          createdAt: now,
        );
      }
    }
  }

  // NEW: Show Report Dialog logic from PostDetailPage.
  Future<void> _showReportDialog(
      String collection, String docId, String label) async {
    final reasons = [
      'Bullying',
      'Suicide or self-harm',
      'Problem involving someone under 18',
      'Violent, hateful or disturbing content',
      'Selling or promoted restricted items',
      'Adult content',
      'Scam, fraud or false information',
      'Intellectual property',
      'Others',
    ];

    String? selectedReason;
    String? otherText;

    await showDialog(
      context: context,
      builder: (context) {
        return StatefulBuilder(builder: (context, setDialogState) {
          return AlertDialog(
            title: Text('Why are you reporting this $label?'),
            content: SizedBox(
              width: double.maxFinite,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ...reasons.map((r) {
                      return RadioListTile<String>(
                        title: Text(r),
                        value: r,
                        groupValue: selectedReason,
                        onChanged: (val) {
                          setDialogState(() {
                            selectedReason = val;
                          });
                        },
                      );
                    }),
                    if (selectedReason == 'Others') ...[
                      const SizedBox(height: 8),
                      TextField(
                        decoration: const InputDecoration(
                          labelText: 'Please describe',
                          border: OutlineInputBorder(),
                        ),
                        maxLines: 3,
                        onChanged: (v) => setDialogState(() => otherText = v),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                onPressed: selectedReason == null
                    ? null
                    : () async {
                        final userId = _auth.currentUser?.uid;
                        if (userId == null) {
                          Navigator.pop(context);
                          ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                  content: Text('Login required to report')));
                          return;
                        }

                        final reasonToStore = selectedReason == 'Others'
                            ? (otherText?.trim().isEmpty ?? true
                                ? 'Others'
                                : otherText!.trim())
                            : selectedReason!;

                        await _firestore.collection('reports').add({
                          'userId': userId,
                          'collection': collection,
                          'docId': docId,
                          'reason': reasonToStore,
                          'createdAt': Timestamp.now(),
                        });

                        try {
                          if (collection == 'posts') {
                            final ref =
                                _firestore.collection('posts').doc(docId);
                            await _firestore.runTransaction((tx) async {
                              final snap = await tx.get(ref);
                              if (!snap.exists) return;
                              final data = snap.data() ?? {};
                              final currentCount = data['reportCount'] ?? 0;
                              tx.update(ref, {
                                'isReported': true,
                                'reportCount': currentCount + 1,
                              });
                            });
                          } else if (collection == 'comments') {
                            // The logic here seems slightly incomplete in the original,
                            // as it doesn't apply the transaction. The dedicated comment dialog below is better.
                            // We keep this function for post reports only.
                            debugPrint(
                                'Comment reporting done via dedicated function.');
                          }
                        } catch (_) {}

                        Navigator.pop(context);
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                              content: Text('Reported successfully')),
                        );
                      },
                child: const Text('Submit'),
              ),
            ],
          );
        });
      },
    );
  }

  // OLD/Simpler Report Post (KEPT for simplicity and match to old TimelinePage structure)
  Future<void> reportPost(String postId) async {
    // This is the old/simpler logic. We will use the new dialog.
    await _showReportDialog('posts', postId, 'post');
  }

  // NEW: Report Comment (KEPT separate for clarity)
  Future<void> reportComment(String postId, String commentId) async {
    // This uses the new dialog, and is called from CommentCard.
    await _showReportDialogForComment('comments', postId, commentId, 'comment');
  }

  // NEW: Specific Report Comment Dialog (to handle nested structure)
  Future<void> _showReportDialogForComment(
      String collection, String postId, String docId, String label) async {
    // Same logic as _showReportDialog but with the explicit postId
    final reasons = [
      'Bullying',
      'Suicide or self-harm',
      'Problem involving someone under 18',
      'Violent, hateful or disturbing content',
      'Selling or promoted restricted items',
      'Adult content',
      'Scam, fraud or false information',
      'Intellectual property',
      'Others',
    ];

    String? selectedReason;
    String? otherText;

    await showDialog(
      context: context,
      builder: (context) {
        return StatefulBuilder(builder: (context, setDialogState) {
          return AlertDialog(
            title: Text('Why are you reporting this $label?'),
            content: SizedBox(
              width: double.maxFinite,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ...reasons.map((r) {
                      return RadioListTile<String>(
                        title: Text(r),
                        value: r,
                        groupValue: selectedReason,
                        onChanged: (val) {
                          setDialogState(() {
                            selectedReason = val;
                          });
                        },
                      );
                    }),
                    if (selectedReason == 'Others') ...[
                      const SizedBox(height: 8),
                      TextField(
                        decoration: const InputDecoration(
                          labelText: 'Please describe',
                          border: OutlineInputBorder(),
                        ),
                        maxLines: 3,
                        onChanged: (v) => setDialogState(() => otherText = v),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                onPressed: selectedReason == null
                    ? null
                    : () async {
                        final userId = _auth.currentUser?.uid;
                        if (userId == null) {
                          Navigator.pop(context);
                          ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                  content: Text('Login required to report')));
                          return;
                        }

                        final reasonToStore = selectedReason == 'Others'
                            ? (otherText?.trim().isEmpty ?? true
                                ? 'Others'
                                : otherText!.trim())
                            : selectedReason!;

                        await _firestore.collection('reports').add({
                          'userId': userId,
                          'collection': collection,
                          'docId': docId,
                          'reason': reasonToStore,
                          'createdAt': Timestamp.now(),
                          'postId': postId, // Store post ID for comments
                        });

                        try {
                          if (collection == 'comments') {
                            final commentRef = _firestore
                                .collection('posts')
                                .doc(postId)
                                .collection('comments')
                                .doc(docId);
                            await _firestore.runTransaction((tx) async {
                              final snap = await tx.get(commentRef);
                              if (!snap.exists) return;
                              final data = snap.data() ?? {};
                              final currentCount = data['reportCount'] ?? 0;
                              tx.update(commentRef, {
                                'isReported': true,
                                'reportCount': currentCount + 1,
                              });
                            });
                          }
                        } catch (_) {}

                        Navigator.pop(context);
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                              content: Text('Reported successfully')),
                        );
                      },
                child: const Text('Submit'),
              ),
            ],
          );
        });
      },
    );
  }

  // NEW: Recursive comment building logic from PostDetailPage
  Widget _buildComment(
    DocumentSnapshot comment,
    Map<String, List<DocumentSnapshot>> repliesMap, {
    bool isNestedReply = false,
  }) {
    final data = comment.data() as Map<String, dynamic>? ?? {};
    final commentId = comment.id;
    final replyTo = (data['replyTo'] as String?) ?? '';
    final bool isTopLevel = replyTo.isEmpty;
    final postId =
        comment.reference.parent.parent?.id ?? ''; // Safely get post ID

    // Use a CommentCard for the main comment display
    Widget commentCard = CommentCard(
      commentSnap: comment,
      postId: postId,
      currentUserId: _auth.currentUser?.uid ?? '',
      isTopLevel: isTopLevel,
      isNestedReply: isNestedReply,
      fetchUserInfo: _fetchUserInfo,
      fetchParentUsername: (parentId) => _fetchParentUsername(postId, parentId),
      showReportDialog: (docId, label) =>
          _showReportDialogForComment('comments', postId, docId, label),
      onPostReply: (parentCommentId) async {
        await _postComment(postId, replyToId: parentCommentId);
        setState(() {
          _showCommentField[parentCommentId] = false;
        });
      },
      commentControllers: _commentControllers,
      showCommentField: _showCommentField,
      toggleReplyField: (id) => setState(() {
        _commentControllers[id] ??= TextEditingController();
        _showCommentField[id] = !(_showCommentField[id] ?? false);
      }),
      onCommentUpdated: () => setState(() {}),
      // NEW: For View Replies toggle
      showReplies: _showReplies,
      toggleReplies: (id) => setState(() {
        _showReplies[id] = !(_showReplies[id] ?? false);
      }),
    );

    // Add recursive replies below
    if (repliesMap.containsKey(commentId)) {
      final bool showChildren = _showReplies[commentId] ?? false;
      final int childCount = repliesMap[commentId]!.length;

      // Determine which replies to show (all or none)
      final List<DocumentSnapshot> childrenSnaps =
          showChildren ? repliesMap[commentId]! : [];

      final children = childrenSnaps
          .map((r) => _buildComment(r, repliesMap, isNestedReply: !isTopLevel))
          .toList();

      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          commentCard,

          // "View/Hide replies" button
          if (childCount > 0 && !showChildren)
            Padding(
              padding: const EdgeInsets.only(left: 48.0, bottom: 4.0),
              child: GestureDetector(
                onTap: () {
                  setState(() {
                    _showReplies[commentId] = true;
                  });
                },
                child: Text(
                  'View $childCount replies',
                  style: TextStyle(
                    color: Theme.of(context).primaryColor,
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                  ),
                ),
              ),
            ),

          // The actual children (will be empty if showChildren is false)
          ...children,

          // "Hide replies" button
          if (childCount > 0 && showChildren)
            Padding(
              padding: const EdgeInsets.only(left: 48.0, top: 4.0, bottom: 4.0),
              child: GestureDetector(
                onTap: () {
                  setState(() {
                    _showReplies[commentId] = false;
                  });
                },
                child: Text(
                  'Hide replies',
                  style: TextStyle(
                    color: Colors.grey,
                    fontWeight: FontWeight.normal,
                    fontSize: 12,
                  ),
                ),
              ),
            ),
        ],
      );
    }

    return commentCard;
  }

  Widget _buildPostCard(BuildContext context, DocumentSnapshot postSnap) {
    final data = postSnap.data() as Map<String, dynamic>? ?? {};
    final postId = postSnap.id;
    final imageUrl = data['image'] as String? ?? 'assets/placeholder.jpg';
    final caption = data['caption'] as String? ?? '';
    final userId = data['user'] as String? ?? '';
    final spotId = data['spotId'] as String? ?? '';
    final timestamp = data['createdAt'] as Timestamp?;
    final edited = data['edited'] as bool? ?? false;
    final currentUserId = _auth.currentUser?.uid ?? '';

    final formattedDate = timestamp != null
        ? DateFormat('MMM d, yyyy @ h:mm a').format(timestamp.toDate())
        : 'Unknown date';

    // Fetch spot document from Firestore
    return FutureBuilder<DocumentSnapshot>(
      future: _firestore.collection('spots').doc(spotId).get(),
      builder: (context, spotSnapshot) {
        final spot = (spotSnapshot.data?.data() as Map<String, dynamic>?) ??
            {'id': spotId, 'name': 'Unknown Spot', 'image': ''};

        return FutureBuilder<Map<String, String>>(
          future: _fetchUserInfo(userId),
          builder: (context, snapshot) {
            final userInfo = snapshot.data ??
                {'username': userId.substring(0, 8), 'avatar': ''};
            final username = userInfo['username']!;
            final avatarUrl = userInfo['avatar']!;

            return Card(
              margin: const EdgeInsets.symmetric(vertical: 8.0, horizontal: 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  GestureDetector(
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => PostDetailPage(postId: postSnap.id),
                        ),
                      );
                    },
                    behavior: HitTestBehavior.opaque,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // --- User info row ---
                        Padding(
                          padding: const EdgeInsets.all(8.0),
                          child: Row(
                            children: [
                              CircleAvatar(
                                radius: 22,
                                backgroundColor: Theme.of(context)
                                    .primaryColor
                                    .withAlpha((0.2 * 255).round()),
                                backgroundImage: avatarUrl.isNotEmpty
                                    ? NetworkImage(avatarUrl)
                                    : null,
                                child: avatarUrl.isEmpty
                                    ? Icon(Icons.person,
                                        color: Theme.of(context).primaryColor,
                                        size: 24)
                                    : null,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(username,
                                        style: const TextStyle(
                                            fontWeight: FontWeight.bold),
                                        overflow: TextOverflow.ellipsis),
                                    GestureDetector(
                                      onTap: () {
                                        Navigator.push(
                                          context,
                                          MaterialPageRoute(
                                            builder: (_) =>
                                                SpotDetailPage(spot: spot),
                                          ),
                                        );
                                      },
                                      child: Text(
                                        spot['name'] ?? 'Unknown Spot',
                                        style: const TextStyle(
                                            fontWeight: FontWeight.bold),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Text(formattedDate,
                                              style: TextStyle(
                                                  fontSize: 12,
                                                  color: Colors.grey[600]),
                                              overflow: TextOverflow.ellipsis),
                                        ),
                                        if (edited)
                                          Text(' • Edited',
                                              style: TextStyle(
                                                  fontSize: 12,
                                                  color: Colors.grey[600])),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              PopupMenuButton<String>(
                                onSelected: (value) async {
                                  if (value == 'Report') {
                                    // Use new reporting logic
                                    await reportPost(postId);
                                  } else if (value == 'Edit') {
                                    Navigator.push(
                                        context,
                                        MaterialPageRoute(
                                            builder: (_) => EditPostPage(
                                                postSnap: postSnap)));
                                  } else if (value == 'Delete') {
                                    await _firestore
                                        .collection('posts')
                                        .doc(postId)
                                        .delete();
                                  }
                                },
                                itemBuilder: (context) => [
                                  if (userId != currentUserId)
                                    const PopupMenuItem(
                                        value: 'Report', child: Text('Report')),
                                  if (userId == currentUserId) ...[
                                    const PopupMenuItem(
                                        value: 'Edit', child: Text('Edit')),
                                    const PopupMenuItem(
                                        value: 'Delete', child: Text('Delete')),
                                  ],
                                ],
                              ),
                            ],
                          ),
                        ),
                        if (imageUrl.isNotEmpty)
                          Image.network(imageUrl,
                              width: double.infinity,
                              height: 250,
                              fit: BoxFit.cover),
                        if (caption.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.all(8.0),
                            child:
                                Text(caption, overflow: TextOverflow.visible),
                          ),
                      ],
                    ),
                  ),
                  // --- Likes & comment button ---
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8.0),
                    child: Row(
                      children: [
                        StreamBuilder<DocumentSnapshot>(
                          stream: _firestore
                              .collection('posts')
                              .doc(postId)
                              .collection('likes')
                              .doc(currentUserId)
                              .snapshots(),
                          builder: (context, snapshot) {
                            final isLiked = snapshot.data?.exists ?? false;

                            return IconButton(
                              icon: Icon(
                                isLiked
                                    ? Icons.thumb_up_alt
                                    : Icons.thumb_up_alt_outlined,
                                color: isLiked
                                    ? Theme.of(context).primaryColor
                                    : null,
                              ),
                              onPressed: () async {
                                final likeRef = _firestore
                                    .collection('posts')
                                    .doc(postId)
                                    .collection('likes')
                                    .doc(currentUserId);

                                final doc = await likeRef.get();

                                if (doc.exists) {
                                  await likeRef.delete();
                                } else {
                                  final now = Timestamp.now();
                                  await likeRef.set({'createdAt': now});

                                  if (userId != currentUserId) {
                                    final message =
                                        '@$username liked your post';
                                    await _createNotification(
                                      toUserId: userId,
                                      fromUserId: currentUserId,
                                      type: 'like',
                                      postId: postId,
                                      text: message,
                                      spotId: spotId,
                                      createdAt: now,
                                    );
                                  }
                                }
                              },
                            );
                          },
                        ),
                        const SizedBox(width: 4),

                        // Like count
                        StreamBuilder<QuerySnapshot>(
                          stream: _firestore
                              .collection('posts')
                              .doc(postId)
                              .collection('likes')
                              .snapshots(),
                          builder: (context, snapshot) {
                            final count = snapshot.data?.docs.length ?? 0;
                            return Text('$count likes');
                          },
                        ),

                        const SizedBox(width: 16),

                        IconButton(
                          icon: const Icon(Icons.comment_outlined),
                          onPressed: () {
                            setState(() {
                              // Use postId as the key for top-level comment field
                              _showCommentField[postId] =
                                  !(_showCommentField[postId] ?? false);
                            });
                          },
                        ),
                      ],
                    ),
                  ),
                  // --- Comment input field (Top-level) ---
                  if (_showCommentField[postId] ?? false)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8.0),
                      child: Column(
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _commentControllers[postId] ??=
                                      TextEditingController(),
                                  decoration: const InputDecoration(
                                      hintText: 'Write a comment...'),
                                ),
                              ),
                              IconButton(
                                  icon: const Icon(Icons.send),
                                  onPressed: () async {
                                    // Use new _postComment for top-level
                                    await _postComment(postId);
                                  })
                            ],
                          ),
                          const SizedBox(height: 8),
                        ],
                      ),
                    ),
                  // --- Comments (Recursive, Limited/Toggleable) ---
                  StreamBuilder<QuerySnapshot>(
                    stream: _firestore
                        .collection('posts')
                        .doc(postId)
                        .collection('comments')
                        .orderBy('createdAt', descending: false)
                        .snapshots(),
                    builder: (context, snapshot) {
                      if (!snapshot.hasData) return const SizedBox();

                      final allComments = snapshot.data!.docs;
                      final bool showAll = _showAllComments[postId] ?? false;

                      // Separate top-level comments and replies
                      final Map<String, List<DocumentSnapshot>> repliesMap = {};
                      final List<DocumentSnapshot> topLevel = [];

                      for (var c in allComments) {
                        final data = c.data() as Map<String, dynamic>? ?? {};
                        final replyTo = (data['replyTo'] as String?) ?? '';
                        if (replyTo.isNotEmpty) {
                          repliesMap[replyTo] = [
                            ...(repliesMap[replyTo] ?? []),
                            c
                          ];
                        } else {
                          topLevel.add(c);
                        }
                      }

                      // Determine which comments to show (all or just the last one)
                      final List<DocumentSnapshot> commentsToShow = showAll ||
                              topLevel.isEmpty
                          ? topLevel
                          : [
                              topLevel.last
                            ]; // Show only the latest comment if not expanded

                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // The visible comments
                          ...commentsToShow
                              .map((c) => _buildComment(c, repliesMap)),

                          // "View all comments" button logic
                          if (!showAll && topLevel.length > 1)
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12.0, vertical: 4.0),
                              child: GestureDetector(
                                onTap: () {
                                  setState(() {
                                    _showAllComments[postId] = true;
                                  });
                                },
                                child: Text(
                                  'View all ${topLevel.length} comments',
                                  style: TextStyle(
                                    color: Theme.of(context).primaryColor,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ),

                          // "Hide comments" button logic (Optional, to collapse)
                          if (showAll && topLevel.length > 1)
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12.0, vertical: 4.0),
                              child: GestureDetector(
                                onTap: () {
                                  setState(() {
                                    _showAllComments[postId] = false;
                                  });
                                },
                                child: Text(
                                  'Hide comments',
                                  style: TextStyle(
                                    color: Colors.grey,
                                    fontWeight: FontWeight.normal,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Pateros Timeline')),
      body: StreamBuilder<QuerySnapshot>(
        stream: _firestore
            .collection('posts')
            .orderBy('createdAt', descending: true)
            .snapshots(),
        builder: (context, snapshot) {
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final posts = snapshot.data!.docs;
          if (posts.isEmpty) {
            return const Center(
              child: Text(
                'No posts yet. Be the first!',
                style: TextStyle(fontSize: 16),
              ),
            );
          }

          return RefreshIndicator(
            onRefresh: _handleRefresh,
            child: ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.only(
                  left: 8, right: 8, bottom: 80), // FAB padding
              itemCount: posts.length,
              itemBuilder: (context, index) =>
                  _buildPostCard(context, posts[index]),
            ),
          );
        },
      ),
      // --- FAB like in MapPage ---
      floatingActionButton: Transform.translate(
        offset: const Offset(0, 10), // same as TouristMapPage
        child: FloatingActionButton(
          onPressed: () async {
            // Fetch first available spot from Firestore and navigate to CreatePostPage
            try {
              final snapshot =
                  await _firestore.collection('spots').limit(1).get();
              if (snapshot.docs.isNotEmpty) {
                final doc = snapshot.docs.first;
                final spot = doc.data();
                spot['id'] = doc.id;
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => CreatePostPage(spot: spot),
                  ),
                );
              } else {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content:
                        Text('No tourist spots available to create a post.'),
                  ),
                );
              }
            } catch (e) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text('Failed to load spots: $e')),
              );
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
              const SizedBox(width: 30), // space for FAB
              _buildNavItem(Icons.timeline, 'Feed', 2),
              _buildNavItem(Icons.person, 'Profile', 3),
            ],
          ),
        ),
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
                  color:
                      isActive ? Theme.of(context).primaryColor : Colors.grey,
                  fontWeight: isActive ? FontWeight.bold : FontWeight.normal),
            ),
          ],
        ),
      ),
    );
  }
}

// ------------------ CommentCard (Refactored CommentWidget for nested comments) ------------------
class CommentCard extends StatefulWidget {
  final DocumentSnapshot commentSnap;
  final String postId;
  final String currentUserId;
  final bool isTopLevel;
  final bool isNestedReply;
  final Future<Map<String, String>> Function(String userId) fetchUserInfo;
  final Future<Map<String, String>> Function(String parentId)
      fetchParentUsername;
  final Future<void> Function(String docId, String label) showReportDialog;
  final Future<void> Function(String parentCommentId) onPostReply;
  final Map<String, TextEditingController> commentControllers;
  final Map<String, bool> showCommentField;
  final void Function(String id) toggleReplyField;
  final VoidCallback onCommentUpdated;

  // NEW PROPS for Reply Toggle
  final Map<String, bool> showReplies;
  final void Function(String id) toggleReplies;

  const CommentCard({
    super.key,
    required this.commentSnap,
    required this.postId,
    required this.currentUserId,
    required this.isTopLevel,
    required this.isNestedReply,
    required this.fetchUserInfo,
    required this.fetchParentUsername,
    required this.showReportDialog,
    required this.onPostReply,
    required this.commentControllers,
    required this.showCommentField,
    required this.toggleReplyField,
    required this.onCommentUpdated,
    // NEW REQUIRED PROPS
    required this.showReplies,
    required this.toggleReplies,
  });

  @override
  State<CommentCard> createState() => _CommentCardState();
}

class _CommentCardState extends State<CommentCard> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  // NEW METHOD: Recursively deletes a comment and all its replies.
  Future<void> _deleteCommentAndReplies(String commentId) async {
    // 1. Find all direct replies to the current comment
    final repliesSnapshot = await _firestore
        .collection('posts')
        .doc(widget.postId)
        .collection('comments')
        .where('replyTo', isEqualTo: commentId)
        .get();

    // 2. Recursively call this function for each reply
    final deleteFutures = repliesSnapshot.docs.map((replyDoc) {
      // Delete the replies of the reply first (deep deletion)
      return _deleteCommentAndReplies(replyDoc.id);
    }).toList();

    await Future.wait(deleteFutures);

    // 3. Finally, delete the parent comment itself
    await _firestore
        .collection('posts')
        .doc(widget.postId)
        .collection('comments')
        .doc(commentId)
        .delete();
  }

  // Edit logic from PostDetailPage's _buildComment
  Future<void> _editComment(String commentId, String currentText) async {
    final TextEditingController editController =
        TextEditingController(text: currentText);
    final res = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Edit comment'),
        content: TextField(controller: editController, maxLines: 4),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Save')),
        ],
      ),
    );
    if (res == true) {
      await _firestore
          .collection('posts')
          .doc(widget.postId)
          .collection('comments')
          .doc(commentId)
          .update({'text': editController.text.trim(), 'edited': true});
      widget.onCommentUpdated();
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.commentSnap.data() as Map<String, dynamic>? ?? {};
    final commentId = widget.commentSnap.id;
    final text = data['text'] as String? ?? '';
    final userId = data['userId'] as String? ?? '';
    final replyTo = data['replyTo'] as String?;
    final createdAt = data['createdAt'] as Timestamp?;
    final edited = data['edited'] as bool? ?? false;
    final isReply = replyTo != null && replyTo.isNotEmpty;

    final formattedDate = createdAt != null
        ? DateFormat('MM/dd/yyyy h:mm a').format(createdAt.toDate())
        : 'Unknown date';

    final double leftPadding = widget.isTopLevel ? 12.0 : 48.0;

    return FutureBuilder<Map<String, String>>(
      future: widget.fetchUserInfo(userId),
      builder: (context, snapshot) {
        final userInfo = snapshot.data ?? {'username': 'Unknown', 'avatar': ''};
        final username = userInfo['username']!;
        final avatarUrl = userInfo['avatar']!;

        // Check if the reply field for this specific comment is open
        final isReplyFieldVisible = widget.showCommentField[commentId] ?? false;
        final replyController =
            widget.commentControllers[commentId] ?? TextEditingController();

        return Padding(
          padding: EdgeInsets.only(
            left: leftPadding,
            right: 12.0,
            top: 6.0,
            bottom: 6.0,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CircleAvatar(
                    radius: 18,
                    backgroundColor: Theme.of(context)
                        .primaryColor
                        .withAlpha((0.2 * 255).round()),
                    backgroundImage:
                        avatarUrl.isNotEmpty ? NetworkImage(avatarUrl) : null,
                    child: avatarUrl.isEmpty
                        ? Icon(Icons.person,
                            color: Theme.of(context).primaryColor, size: 20)
                        : null,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Username + optional "↦ @parent"
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Expanded(
                              child: Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      username,
                                      style: const TextStyle(
                                          fontWeight: FontWeight.bold),
                                    ),
                                  ),
                                  if (isReply)
                                    FutureBuilder<Map<String, String>>(
                                      future:
                                          widget.fetchParentUsername(replyTo),
                                      builder: (context, parentSnapshot) {
                                        final parent = parentSnapshot.data ??
                                            {'username': 'Unknown'};
                                        return Padding(
                                          padding:
                                              const EdgeInsets.only(left: 6.0),
                                          child: Text(
                                            '↦ @${parent['username']}',
                                            style: const TextStyle(
                                              fontStyle: FontStyle.italic,
                                              color: Colors.grey,
                                              fontSize: 12,
                                            ),
                                          ),
                                        );
                                      },
                                    ),
                                ],
                              ),
                            ),
                            PopupMenuButton<String>(
                              onSelected: (value) async {
                                final label = isReply ? 'reply' : 'comment';
                                if (value == 'Report') {
                                  widget.showReportDialog(commentId, label);
                                } else if (value == 'Edit') {
                                  await _editComment(commentId, text);
                                } else if (value == 'Delete') {
                                  // ------------------- NEW DELETE LOGIC -------------------
                                  await _deleteCommentAndReplies(commentId);
                                  widget.onCommentUpdated();
                                  // --------------------------------------------------------
                                }
                              },
                              itemBuilder: (context) {
                                // Comment owner
                                if (userId == widget.currentUserId) {
                                  return const [
                                    PopupMenuItem(
                                        value: 'Edit', child: Text('Edit')),
                                    PopupMenuItem(
                                        value: 'Delete', child: Text('Delete')),
                                  ];
                                }

                                // Not the owner -> only show REPORT
                                return const [
                                  PopupMenuItem(
                                      value: 'Report', child: Text('Report')),
                                ];
                              },
                            ),
                          ],
                        ),

                        const SizedBox(height: 4),

                        Padding(
                          padding: const EdgeInsets.only(top: 2.0),
                          child: Text(
                            text,
                            style: const TextStyle(fontSize: 14),
                          ),
                        ),

                        const SizedBox(height: 6),

                        Row(
                          children: [
                            Text(
                              formattedDate,
                              style: TextStyle(
                                fontSize: 12,
                                color: Colors.grey[600],
                              ),
                            ),
                            if (edited)
                              Text(
                                ' • Edited',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Colors.grey[600],
                                ),
                              ),
                            const Spacer(),
                            TextButton(
                              onPressed: () =>
                                  widget.toggleReplyField(commentId),
                              child: const Text('Reply'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              // Inline reply field
              if (isReplyFieldVisible)
                Padding(
                  padding: const EdgeInsets.only(top: 8.0, left: 48),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: replyController,
                          decoration: const InputDecoration(
                            hintText: 'Write a reply...',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.send),
                        onPressed: () => widget.onPostReply(commentId),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
