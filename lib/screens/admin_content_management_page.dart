import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:intl/intl.dart';

class AdminContentManagementPage extends StatefulWidget {
  const AdminContentManagementPage({super.key});

  @override
  State<AdminContentManagementPage> createState() =>
      _AdminContentManagementPageState();
}

class _AdminContentManagementPageState
    extends State<AdminContentManagementPage> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  // Confirmation dialog
  Future<bool> _showConfirmationDialog(
      String title, String content, Color actionColor) async {
    return await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(title),
            content: Text(content),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                onPressed: () => Navigator.of(context).pop(true),
                style: ElevatedButton.styleFrom(backgroundColor: actionColor),
                child: const Text('Confirm',
                    style: TextStyle(color: Colors.white)),
              ),
            ],
          ),
        ) ??
        false;
  }

  // --- POST CARD FOR REPORTED POSTS ---
  Widget _buildReportedPostTile(DocumentSnapshot postSnap) {
    final postData = postSnap.data() as Map<String, dynamic>? ?? {};
    final caption = postData['caption'] as String? ?? '';
    final imageUrl = postData['image'] as String? ?? '';
    final userId = postData['user'] as String? ?? '';
    final reportCount = postData['reportCount'] ?? 0;
    final edited = postData['edited'] as bool? ?? false;
    final timestamp = postData['createdAt'] as Timestamp?;

    final formattedDate = timestamp != null
        ? DateFormat('MMM d, yyyy @ h:mm a').format(timestamp.toDate())
        : 'Unknown date';

    return FutureBuilder<DocumentSnapshot>(
      future: _firestore.collection('users').doc(userId).get(),
      builder: (context, userSnap) {
        String username = userId;
        String avatarUrl = '';
        if (userSnap.hasData && userSnap.data!.exists) {
          final userData = userSnap.data!.data() as Map<String, dynamic>;
          username = userData['username'] ?? userId;
          avatarUrl = userData['avatar'] ?? '';
        }

        return Card(
          margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // User info row
              Padding(
                padding: const EdgeInsets.all(8.0),
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 22,
                      backgroundColor: Theme.of(context)
                          .primaryColor
                          .withAlpha((0.2 * 255).round()),
                      backgroundImage:
                          avatarUrl.isNotEmpty ? NetworkImage(avatarUrl) : null,
                      child: avatarUrl.isEmpty
                          ? Icon(Icons.person,
                              color: Theme.of(context).primaryColor, size: 24)
                          : null,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(username,
                              style:
                                  const TextStyle(fontWeight: FontWeight.bold),
                              overflow: TextOverflow.ellipsis),
                          Text(
                              'Post • $formattedDate${edited ? ' • Edited' : ''}',
                              style: TextStyle(
                                  fontSize: 12, color: Colors.grey[600])),
                          if (reportCount > 0)
                            Text('Reports: $reportCount',
                                style: const TextStyle(color: Colors.red)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              if (imageUrl.isNotEmpty)
                Image.network(imageUrl,
                    width: double.infinity, height: 250, fit: BoxFit.cover),
              if (caption.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.all(8.0),
                  child: Text(caption),
                ),
              // Admin actions
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8.0, vertical: 4),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    IconButton(
                      icon: const Icon(Icons.check_circle, color: Colors.green),
                      tooltip: 'Approve report (keep post)',
                      onPressed: () async {
                        await postSnap.reference.update({
                          'isReported': false,
                          'reportCount': 0,
                        });
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                                content:
                                    Text('Report approved. Post retained.')),
                          );
                        }
                      },
                    ),
                    IconButton(
                      icon: const Icon(Icons.cancel, color: Colors.red),
                      tooltip: 'Decline report (delete post)',
                      onPressed: () async {
                        final confirmed = await _showConfirmationDialog(
                            'Delete Post',
                            'Are you sure you want to permanently delete this post? This will also delete all comments.',
                            Colors.red);
                        if (!confirmed) return;

                        try {
                          final commentsSnapshot = await postSnap.reference
                              .collection('comments')
                              .get();
                          final batch = _firestore.batch();
                          for (var doc in commentsSnapshot.docs) {
                            batch.delete(doc.reference);
                          }
                          await batch.commit();
                          await postSnap.reference.delete();

                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                  content:
                                      Text('✅ Post deleted successfully!')),
                            );
                          }
                        } catch (e) {
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                  content: Text('❌ Error deleting post: $e')),
                            );
                          }
                        }
                      },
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

  // --- HELPER TO FETCH USER INFO ---
  Future<Map<String, String>> _fetchUserInfo(String userId) async {
    final userSnap = await _firestore.collection('users').doc(userId).get();
    if (!userSnap.exists) {
      return {'username': userId.substring(0, 8), 'avatar': ''};
    }
    final data = userSnap.data() as Map<String, dynamic>;
    return {
      'username': data['username'] ?? userId.substring(0, 8),
      'avatar': data['avatar'] ?? ''
    };
  }

  // --- FETCH COMMENT THREAD USING replyTo ---
  Future<List<Map<String, dynamic>>> _fetchCommentThread(
      DocumentSnapshot commentSnap) async {
    List<Map<String, dynamic>> thread = [];
    DocumentSnapshot? current = commentSnap;
    int depth = 0;

    while (current != null && current.exists) {
      final data = current.data() as Map<String, dynamic>? ?? {};
      final userId = data['userId'] as String? ?? '';
      final userSnap = await _firestore.collection('users').doc(userId).get();
      final username = userSnap.exists
          ? (userSnap.data() as Map<String, dynamic>)['username'] ?? userId
          : userId;

      thread.insert(0, {
        'ref': current.reference,
        'text': data['text'] as String? ?? '',
        'username': username,
        'isReported': data['isReported'] as bool? ?? false,
        'depth': depth,
      });

      final replyTo = data['replyTo'] as String?;
      if (replyTo == null || replyTo.isEmpty) break;

      // Fetch parent comment from the same post collection
      final postRef = current.reference.parent.parent!;
      current = await postRef.collection('comments').doc(replyTo).get();
      depth++;
    }

    return thread;
  }

  // --- DELETE COMMENT AND REPLIES ---
  Future<void> _deleteCommentThread(DocumentReference ref) async {
    final postRef = ref.parent.parent!;
    final batch = _firestore.batch();

    // Fetch replies recursively
    Future<void> deleteRecursively(DocumentReference r) async {
      final replies = await postRef
          .collection('comments')
          .where('replyTo', isEqualTo: r.id)
          .get();
      for (var reply in replies.docs) {
        await deleteRecursively(reply.reference);
      }
      batch.delete(r);
    }

    await deleteRecursively(ref);
    await batch.commit();
  }

  // Build a single card for a post and nest all reported comment threads under it.
  Widget _buildReportedCommentGroup(
      String postId, List<DocumentSnapshot> reportedComments) {
    return FutureBuilder<DocumentSnapshot>(
      future: _firestore.collection('posts').doc(postId).get(),
      builder: (context, postSnap) {
        if (!postSnap.hasData || !postSnap.data!.exists) {
          return const SizedBox.shrink();
        }
        final postData = postSnap.data!.data() as Map<String, dynamic>? ?? {};
        final postCaption = postData['caption'] as String? ?? '';
        final postImage = postData['image'] as String? ?? '';
        final postUserId = postData['user'] as String? ?? '';
        final postEdited = postData['edited'] as bool? ?? false;
        final postTimestamp = postData['createdAt'] as Timestamp?;
        final formattedDate = postTimestamp != null
            ? DateFormat('MMM d, yyyy @ h:mm a').format(postTimestamp.toDate())
            : 'Unknown date';

        return FutureBuilder<Map<String, String>>(
          future: _fetchUserInfo(postUserId),
          builder: (context, userSnap) {
            final userInfo = userSnap.data ??
                {'username': postUserId.substring(0, 8), 'avatar': ''};
            final username = userInfo['username']!;
            final avatarUrl = userInfo['avatar']!;

            // For each reported comment, fetch its ancestor thread.
            final threadsFuture = Future.wait<List<Map<String, dynamic>>>(
              reportedComments.map((doc) => _fetchCommentThread(doc)),
            );

            return FutureBuilder<List<List<Map<String, dynamic>>>>(
              future: threadsFuture,
              builder: (context, threadsSnap) {
                if (!threadsSnap.hasData) {
                  return const Padding(
                    padding: EdgeInsets.all(12.0),
                    child: Center(child: CircularProgressIndicator()),
                  );
                }
                final threads = threadsSnap.data!;

                return Card(
                  margin:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Post header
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
                                          fontWeight: FontWeight.bold)),
                                  Text(
                                      'Post • $formattedDate${postEdited ? ' • Edited' : ''}',
                                      style: TextStyle(
                                          fontSize: 12,
                                          color: Colors.grey[600])),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),

                      if (postImage.isNotEmpty)
                        Image.network(postImage,
                            width: double.infinity,
                            height: 250,
                            fit: BoxFit.cover),

                      if (postCaption.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.all(8.0),
                          child: Text(postCaption),
                        ),

                      const Divider(),

                      // Render each reported comment thread nested under the post
                      Padding(
                        padding: const EdgeInsets.all(8.0),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const SizedBox(height: 6),

                            // Flatten & dedupe comments across all reported threads.
                            // Keep the instance with the smallest depth (closest to root)
                            Builder(builder: (context) {
                              final Map<String, Map<String, dynamic>>
                                  uniqueById = {};
                              for (final thread in threads) {
                                for (final c in thread) {
                                  final ref = c['ref'] as DocumentReference;
                                  final id = ref.id;
                                  if (!uniqueById.containsKey(id) ||
                                      (c['depth'] as int) <
                                          (uniqueById[id]!['depth'] as int)) {
                                    uniqueById[id] = {...c};
                                  }
                                }
                              }

                              final uniqueList = uniqueById.values.toList()
                                ..sort((a, b) => (a['depth'] as int)
                                    .compareTo(b['depth'] as int));

                              return Column(
                                children: uniqueList.map((c) {
                                  final depth = c['depth'] as int;
                                  final text = c['text'] as String;
                                  final commentUser = c['username'] as String;
                                  final isReported = c['isReported'] as bool;
                                  final ref = c['ref'] as DocumentReference;

                                  return Container(
                                    margin: EdgeInsets.only(
                                        left: depth * 16.0, bottom: 6),
                                    padding: const EdgeInsets.all(6.0),
                                    decoration: isReported
                                        ? BoxDecoration(
                                            border:
                                                Border.all(color: Colors.red),
                                            borderRadius:
                                                BorderRadius.circular(6),
                                            color: Colors.red.shade50,
                                          )
                                        : null,
                                    child: Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.spaceBetween,
                                      children: [
                                        Expanded(
                                            child: Text(
                                          '$commentUser: $text',
                                          style: TextStyle(
                                              fontWeight: isReported
                                                  ? FontWeight.bold
                                                  : null),
                                        )),
                                        if (isReported)
                                          Row(
                                            children: [
                                              IconButton(
                                                icon: const Icon(
                                                    Icons.check_circle,
                                                    color: Colors.green),
                                                tooltip: 'Approve report',
                                                onPressed: () async {
                                                  await ref.update(
                                                      {'isReported': false});
                                                  if (mounted) {
                                                    ScaffoldMessenger.of(
                                                            context)
                                                        .showSnackBar(
                                                            const SnackBar(
                                                                content: Text(
                                                                    'Report approved.')));
                                                  }
                                                },
                                              ),
                                              IconButton(
                                                icon: const Icon(Icons.cancel,
                                                    color: Colors.red),
                                                tooltip: 'Delete comment',
                                                onPressed: () async {
                                                  final confirmed =
                                                      await _showConfirmationDialog(
                                                          'Delete Comment',
                                                          'Are you sure you want to delete this comment and all its replies?',
                                                          Colors.red);
                                                  if (!confirmed) return;
                                                  await _deleteCommentThread(
                                                      ref);
                                                  if (mounted) {
                                                    ScaffoldMessenger.of(
                                                            context)
                                                        .showSnackBar(
                                                            const SnackBar(
                                                                content: Text(
                                                                    'Comment deleted.')));
                                                  }
                                                },
                                              ),
                                            ],
                                          ),
                                      ],
                                    ),
                                  );
                                }).toList(),
                              );
                            }),

                            const Divider(),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Column(
        children: [
          const TabBar(
            tabs: [
              Tab(text: 'Review Posts', icon: Icon(Icons.image)),
              Tab(text: 'Review Comments', icon: Icon(Icons.comment)),
            ],
          ),
          Expanded(
            child: TabBarView(
              children: [
                // REVIEW POSTS
                StreamBuilder<QuerySnapshot>(
                  stream: _firestore
                      .collectionGroup('posts')
                      .where('isReported', isEqualTo: true)
                      .orderBy('createdAt', descending: true)
                      .snapshots(),
                  builder: (context, snapshot) {
                    if (snapshot.hasError) {
                      return Center(child: Text('Error: ${snapshot.error}'));
                    }
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    if (snapshot.data!.docs.isEmpty) {
                      return const Center(
                          child: Text('No reported posts to review.'));
                    }

                    return ListView(
                      children: snapshot.data!.docs
                          .map((d) => _buildReportedPostTile(d))
                          .toList(),
                    );
                  },
                ),

                // REVIEW COMMENTS
                StreamBuilder<QuerySnapshot>(
                  // listen to all reported comments across posts
                  stream: _firestore
                      .collectionGroup('comments')
                      .where('isReported', isEqualTo: true)
                      .orderBy('createdAt', descending: true)
                      .snapshots(),
                  builder: (context, snapshot) {
                    if (snapshot.hasError) {
                      return Center(child: Text('Error: ${snapshot.error}'));
                    }
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    final docs = snapshot.data!.docs;
                    if (docs.isEmpty) {
                      return const Center(
                          child: Text('No reported comments to review.'));
                    }

                    // Group reported comments by their parent post id to avoid duplicates
                    final Map<String, List<DocumentSnapshot>> grouped = {};
                    for (final commentDoc in docs) {
                      final postRef = commentDoc.reference.parent.parent;
                      if (postRef == null) continue;
                      final postId = postRef.id;
                      grouped.putIfAbsent(postId, () => []).add(commentDoc);
                    }

                    // Build one entry per post (with all reported comment threads nested)
                    return ListView(
                      children: grouped.entries.map((entry) {
                        final postId = entry.key;
                        final reportedComments = entry.value;
                        return _buildReportedCommentGroup(
                            postId, reportedComments);
                      }).toList(),
                    );
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
