// post_detail_page.dart
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:intl/intl.dart';
import 'package:pateros_tourist_app/screens/edit_post_page.dart';
import 'package:pateros_tourist_app/screens/spot_detail_page.dart';
import '../services/notification_service.dart';

class PostDetailPage extends StatefulWidget {
  final String postId;
  final bool isFromNotification;

  const PostDetailPage({
    super.key,
    required this.postId,
    this.isFromNotification = false,
  });

  @override
  State<PostDetailPage> createState() => _PostDetailPageState();
}

class _PostDetailPageState extends State<PostDetailPage> {
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  final Map<String, String> _usernamesCache = {};
  final Map<String, String> _avatarsCache = {};
  final Map<String, TextEditingController> _commentControllers = {};
  final Map<String, bool> _showCommentField = {};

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
        'avatar': _avatarsCache[userId] ?? '',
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

  // ------------------ Report dialog & submit (KEPT) ------------------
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
                            final commentRef = _firestore
                                .collection('posts')
                                .doc(widget.postId)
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

  // ------------------ Posting comments (and replies) (KEPT & REUSED) ------------------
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
    });

    controller.clear();

    if (replyToId != null) {
      final parentSnap = await _firestore
          .collection('posts')
          .doc(postId)
          .collection('comments')
          .doc(replyToId)
          .get();
      final parentUserId = parentSnap.data()?['userId'] as String? ?? '';
      final postSnap = await _firestore.collection('posts').doc(postId).get();
      final postOwnerId = postSnap.data()?['user'] as String? ?? '';
      final spotId = postSnap.data()?['spotId'] as String?;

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
      final postSnap = await _firestore.collection('posts').doc(postId).get();
      final postOwnerId = postSnap.data()?['user'] as String? ?? '';
      final spotId = postSnap.data()?['spotId'] as String?;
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

    setState(() {});
  }

  // ------------------ Toggle like using likes subcollection (KEPT) ------------------
  Future<void> _toggleLike(String postId) async {
    final user = _auth.currentUser;
    if (user == null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Login required')));
      return;
    }
    final uid = user.uid;
    final likeRef =
        _firestore.collection('posts').doc(postId).collection('likes').doc(uid);

    final doc = await likeRef.get();
    final now = Timestamp.now();

    if (doc.exists) {
      await likeRef.delete();
    } else {
      await likeRef.set({'createdAt': now});
      final postDoc = await _firestore.collection('posts').doc(postId).get();
      final postOwnerId = postDoc.data()?['user'] as String? ?? '';
      if (postOwnerId.isNotEmpty && postOwnerId != uid) {
        await _createNotification(
          toUserId: postOwnerId,
          fromUserId: uid,
          type: 'like',
          postId: postId,
          createdAt: now,
        );
      }
    }
    setState(() {});
  }

  // ------------------ Build a single comment recursively (KEPT) ------------------
  Widget _buildComment(
    DocumentSnapshot comment,
    Map<String, List<DocumentSnapshot>> repliesMap, {
    bool isNestedReply = false,
  }) {
    final data = comment.data() as Map<String, dynamic>? ?? {};
    final commentId = comment.id;
    final replyTo = (data['replyTo'] as String?) ?? '';
    final bool isTopLevel = replyTo.isEmpty;

    // Use a CommentCard for the main comment display
    Widget commentCard = CommentCard(
      commentSnap: comment,
      postId: widget.postId,
      currentUserId: _auth.currentUser?.uid ?? '',
      isTopLevel: isTopLevel,
      isNestedReply: isNestedReply,
      fetchUserInfo: _fetchUserInfo,
      showReportDialog: (docId, label) =>
          _showReportDialog('comments', docId, label),
      onPostReply: (parentCommentId) async {
        await _postComment(widget.postId, replyToId: parentCommentId);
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
    );

    // Add recursive replies below
    if (repliesMap.containsKey(commentId)) {
      final children = repliesMap[commentId]!
          .map((r) => _buildComment(r, repliesMap, isNestedReply: !isTopLevel))
          .toList();

      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          commentCard,
          ...children,
        ],
      );
    }

    return commentCard;
  }

  // ------------------ Build post card (KEPT) ------------------
  Widget _buildPostCard(BuildContext context, DocumentSnapshot postSnap) {
    final data = postSnap.data() as Map<String, dynamic>? ?? {};
    final postId = widget.postId;
    final imageUrl = data['image'] as String? ?? '';
    final caption = data['caption'] as String? ?? '';
    final userId = data['user'] as String? ?? '';
    final spotId = data['spotId'] as String? ?? '';
    final timestamp = data['createdAt'] as Timestamp?;
    final edited = data['edited'] as bool? ?? false;
    final currentUserId = _auth.currentUser?.uid ?? '';

    final formattedDate = timestamp != null
        ? DateFormat('MMM d, yyyy @ h:mm a').format(timestamp.toDate())
        : 'Unknown date';

    return FutureBuilder<DocumentSnapshot>(
      future: _firestore.collection('spots').doc(spotId).get(),
      builder: (context, spotSnapshot) {
        final spotData = spotSnapshot.data?.data() as Map<String, dynamic>? ??
            {'id': spotId, 'name': 'Unknown Spot', 'image': ''};

        return FutureBuilder<Map<String, String>>(
          future: _fetchUserInfo(userId),
          builder: (context, snapshot) {
            final userInfo = snapshot.data ??
                {
                  'username':
                      userId.isNotEmpty ? userId.substring(0, 8) : 'Unknown',
                  'avatar': ''
                };
            final username = userInfo['username']!;
            final avatarUrl = userInfo['avatar']!;

            return Card(
              margin: const EdgeInsets.symmetric(vertical: 8.0, horizontal: 4),
              child: Padding(
                padding: const EdgeInsets.all(8.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // header
                    Row(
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
                                      fontWeight: FontWeight.bold)),
                              GestureDetector(
                                onTap: () {
                                  Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                          builder: (_) =>
                                              SpotDetailPage(spot: spotData)));
                                },
                                child: Text(spotData['name'] ?? 'Unknown Spot',
                                    style: const TextStyle(
                                        fontWeight: FontWeight.bold)),
                              ),
                              Row(
                                children: [
                                  Expanded(
                                      child: Text(formattedDate,
                                          style: TextStyle(
                                              fontSize: 12,
                                              color: Colors.grey[600]))),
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
                              await _showReportDialog('posts', postId, 'post');
                            } else if (value == 'Edit' &&
                                currentUserId == userId) {
                              Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                      builder: (_) =>
                                          EditPostPage(postSnap: postSnap)));
                            } else if (value == 'Delete' &&
                                currentUserId == userId) {
                              await _firestore
                                  .collection('posts')
                                  .doc(postId)
                                  .delete();
                              if (mounted) Navigator.pop(context);
                            }
                          },
                          itemBuilder: (ctx) {
                            final items = <PopupMenuEntry<String>>[];
                            if (userId != currentUserId) {
                              items.add(const PopupMenuItem(
                                  value: 'Report', child: Text('Report')));
                            }
                            if (userId == currentUserId) {
                              items.addAll([
                                const PopupMenuItem(
                                    value: 'Edit', child: Text('Edit')),
                                const PopupMenuItem(
                                    value: 'Delete', child: Text('Delete')),
                              ]);
                            }
                            return items;
                          },
                        ),
                      ],
                    ),

                    const SizedBox(height: 8),

                    if (imageUrl.isNotEmpty)
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: Image.network(imageUrl,
                            width: double.infinity,
                            height: 250,
                            fit: BoxFit.cover),
                      ),

                    if (caption.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.all(8.0),
                        child: Text(caption),
                      ),

                    // likes + comments
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 0.0),
                      child: Row(
                        children: [
                          StreamBuilder<DocumentSnapshot>(
                            stream: _firestore
                                .collection('posts')
                                .doc(postId)
                                .collection('likes')
                                .doc(currentUserId)
                                .snapshots(),
                            builder: (context, snapLike) {
                              final isLiked = snapLike.data?.exists ?? false;
                              return IconButton(
                                icon: Icon(
                                    isLiked
                                        ? Icons.thumb_up
                                        : Icons.thumb_up_alt_outlined,
                                    color: isLiked
                                        ? Theme.of(context).primaryColor
                                        : null),
                                onPressed: () => _toggleLike(postId),
                              );
                            },
                          ),
                          const SizedBox(width: 4),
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
                                _showCommentField[postId] =
                                    !(_showCommentField[postId] ?? false);
                                _commentControllers[postId] ??=
                                    TextEditingController();
                              });
                            },
                          ),
                        ],
                      ),
                    ),

                    if (_showCommentField[postId] ?? false)
                      Padding(
                        padding: const EdgeInsets.only(
                            left: 12, right: 12, bottom: 8),
                        child: Row(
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
                              onPressed: () => _postComment(postId),
                            ),
                          ],
                        ),
                      ),

                    // comments & nested replies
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

                        // Separate top-level comments and replies
                        final Map<String, List<DocumentSnapshot>> repliesMap =
                            {};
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

                        return Column(
                          children: topLevel
                              .map((c) => _buildComment(c, repliesMap))
                              .toList(),
                        );
                      },
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _onRefresh() async {
    try {
      await _firestore.collection('posts').doc(widget.postId).get();
    } catch (e) {
      debugPrint('Refresh failed: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Post Detail'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: RefreshIndicator(
        onRefresh: _onRefresh,
        child: StreamBuilder<DocumentSnapshot>(
          stream: _firestore.collection('posts').doc(widget.postId).snapshots(),
          builder: (context, snapshot) {
            if (!snapshot.hasData) {
              return ListView(
                children: const [
                  SizedBox(
                    height: 200,
                    child: Center(child: CircularProgressIndicator()),
                  )
                ],
              );
            }
            if (!snapshot.data!.exists) {
              return ListView(
                children: const [
                  Center(
                    child: Padding(
                      padding: EdgeInsets.all(16.0),
                      child: Text('Post not found.'),
                    ),
                  )
                ],
              );
            }
            return ListView(
              padding: const EdgeInsets.all(8.0),
              children: [
                _buildPostCard(context, snapshot.data!),
              ],
            );
          },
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
  final Future<void> Function(String docId, String label) showReportDialog;
  final Future<void> Function(String parentCommentId) onPostReply;
  final Map<String, TextEditingController> commentControllers;
  final Map<String, bool> showCommentField;
  final void Function(String id) toggleReplyField;
  final VoidCallback onCommentUpdated;

  const CommentCard({
    super.key,
    required this.commentSnap,
    required this.postId,
    required this.currentUserId,
    required this.isTopLevel,
    required this.isNestedReply,
    required this.fetchUserInfo,
    required this.showReportDialog,
    required this.onPostReply,
    required this.commentControllers,
    required this.showCommentField,
    required this.toggleReplyField,
    required this.onCommentUpdated,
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

  Future<Map<String, String>> _fetchParentUsername(String parentId) async {
    final snap = await FirebaseFirestore.instance
        .collection('posts')
        .doc(widget.postId)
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

    final double leftPadding = widget.isTopLevel ? 12.0 : 36.0;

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
                                      future: _fetchParentUsername(replyTo),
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
