import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:intl/intl.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'create_post_page.dart';

class SpotDetailPage extends StatefulWidget {
  final Map<String, dynamic> spot;
  const SpotDetailPage({super.key, required this.spot});

  @override
  State<SpotDetailPage> createState() => _SpotDetailPageState();
}

class _SpotDetailPageState extends State<SpotDetailPage> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final TextEditingController _commentController = TextEditingController();

  String? _imageUrl;
  bool _isLoadingImage = true;

  @override
  void initState() {
    super.initState();
    // This loads the featured image using its path.
    _loadImageFromFirebase();
  }

  // -------------------------------
  // 🔥 OPTION 2: Convert Storage Path → Download URL
  // -------------------------------
  Future<void> _loadImageFromFirebase() async {
    // path is the value from 'image' field, e.g., "spot_images/lolomangotree.jpg"
    final path = widget.spot['image'];

    if (path == null || path.isEmpty) {
      setState(() => _isLoadingImage = false);
      return;
    }

    try {
      final ref = FirebaseStorage.instance.ref().child(path);
      final url = await ref.getDownloadURL();

      if (mounted) {
        setState(() {
          _imageUrl = url;
          _isLoadingImage = false;
        });
      }
    } catch (e) {
      debugPrint('Error loading featured image from path: $e');
      if (mounted) {
        setState(() => _isLoadingImage = false);
      }
    }
  }

  // --- FIXED HELPER FUNCTION: Resolve Storage Paths to Download URLs ---
  Future<List<String>> _resolvePathsToUrls(List<String> paths) async {
    final List<Future<String>> urlFutures = [];

    for (final path in paths) {
      if (path.isNotEmpty) {
        // Create a future for each path to get its download URL
        urlFutures
            .add(FirebaseStorage.instance.ref().child(path).getDownloadURL());
      }
    }

    // Wait for all URLs to resolve, handling any errors by excluding failed ones.
    // The fix is to use .then((value) => value as String?) on the mapped Future
    // to ensure the Future's type argument is String?, allowing the catchError
    // handler to return null.
    final List<String?> results = await Future.wait(
      urlFutures.map((future) => future
              .then((value) =>
                  value as String?) // Explicitly cast to Future<String?>
              .catchError((e) {
            debugPrint('Failed to resolve URL for a gallery image path: $e');
            return null; // This is now allowed because the Future type is String?
          })),
    );

    // Filter out null results (failed URLs) and return the valid list of URLs
    return results.whereType<String>().toList();
  }
  // -----------------------------------------------------------------

  Future<void> _refreshPage() async {
    setState(() {});
  }

  static Future<void> _toggleLikeLogic(
      FirebaseFirestore firestore, String spotId, String? uid) async {
    if (uid == null) return;
    final ref = firestore.collection('spots').doc(spotId);

    return firestore.runTransaction((tx) async {
      final snap = await tx.get(ref);
      if (!snap.exists) {
        tx.set(ref, {
          'likes': 0,
          'likedBy': [],
        });
      }
      final data = snap.data() ?? {};
      final likedBy = List<String>.from(data['likedBy'] ?? []);
      if (likedBy.contains(uid)) {
        tx.update(ref, {
          'likes': FieldValue.increment(-1),
          'likedBy': FieldValue.arrayRemove([uid]),
        });
      } else {
        tx.update(ref, {
          'likes': FieldValue.increment(1),
          'likedBy': FieldValue.arrayUnion([uid]),
        });
      }
    });
  }

  Future<void> _openNavigation() async {
    final lat = widget.spot['lat'];
    final lng = widget.spot['lng'];

    if (lat == null || lng == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Coordinates not available')),
      );
      return;
    }

    final url = Uri.parse(
      "https://www.google.com/maps/dir/?api=1"
      "&destination=$lat,$lng"
      "&travelmode=driving",
    );

    if (await canLaunchUrl(url)) {
      await launchUrl(url, mode: LaunchMode.externalApplication);
    } else {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not launch Google Maps')),
      );
    }
  }

  Future<void> _openStreetView() async {
    final lat = widget.spot['lat'];
    final lng = widget.spot['lng'];
    final heading = widget.spot['heading'] ?? 0.0;
    final pitch = widget.spot['pitch'] ?? 0.0;
    final fov = widget.spot['fov'] ?? 90;

    final url = Uri.parse('https://www.google.com/maps/@?api=1&map_action=pano'
        '&viewpoint=$lat,$lng'
        '&heading=$heading'
        '&pitch=$pitch'
        '&fov=$fov');

    if (await canLaunchUrl(url)) {
      await launchUrl(url, mode: LaunchMode.externalApplication);
    } else {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not launch Street View')),
      );
    }
  }

  Future<void> _postComment() async {
    final text = _commentController.text.trim();
    if (text.isEmpty) return;

    final user = _auth.currentUser;
    if (user == null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Login required')));
      return;
    }

    final uid = user.uid;
    final userDoc = await _firestore
        .collection('users')
        .doc(uid)
        .get(const GetOptions(source: Source.server));
    final username = userDoc.data()?['username'] ?? 'Anonymous';

    await _firestore
        .collection('spots')
        .doc(widget.spot['id'])
        .collection('comments')
        .add({
      'text': text,
      'userId': uid,
      'username': username,
      'createdAt': FieldValue.serverTimestamp(),
    });
    _commentController.clear();
  }

  Future<void> _deleteComment(String commentId) async {
    try {
      await _firestore
          .collection('spots')
          .doc(widget.spot['id'])
          .collection('comments')
          .doc(commentId)
          .delete();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to delete comment: $e')));
    }
  }

  Widget _buildComments() {
    final uid = _auth.currentUser?.uid;
    final stream = _firestore
        .collection('spots')
        .doc(widget.spot['id'])
        .collection('comments')
        .orderBy('createdAt', descending: true)
        .snapshots();

    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: stream,
      builder: (context, snapshot) {
        if (!snapshot.hasData) return const CircularProgressIndicator();
        final docs = snapshot.data!.docs;
        if (docs.isEmpty) return const Text('No comments yet');

        return ListView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: docs.length,
          itemBuilder: (context, i) {
            final data = docs[i].data();
            final commentId = docs[i].id;
            final commentUserId = data['userId'] as String?;
            final ts = data['createdAt'] as Timestamp?;
            final time = ts != null
                ? DateFormat('MM/dd/yyyy – hh:mm a').format(ts.toDate())
                : '';
            final username = data['username'] ?? 'Unknown';
            final text = data['text'] ?? '';

            return Card(
              margin: const EdgeInsets.symmetric(vertical: 6),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(username,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color:
                                      Theme.of(context).colorScheme.primary)),
                        ),
                        Row(
                          children: [
                            Text(time,
                                style: const TextStyle(
                                    fontSize: 12, color: Colors.grey)),
                            if (uid != null && commentUserId == uid)
                              IconButton(
                                icon: Icon(Icons.delete,
                                    color: Theme.of(context).colorScheme.error,
                                    size: 18),
                                onPressed: () => _deleteComment(commentId),
                              ),
                          ],
                        ),
                      ],
                    ),
                    const Divider(height: 8, thickness: 0.5),
                    Text(text, style: const TextStyle(fontSize: 16)),
                    const SizedBox(height: 8),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildGallery() {
    // 1. Get the list of gallery image paths stored directly in the spot document
    final List<String> spotGalleryPaths =
        List<String>.from(widget.spot['imageUrls'] ?? []);

    // 2. Set up the stream for images from posts
    final postsStream = _firestore
        .collection('posts')
        .orderBy('createdAt', descending: true)
        .snapshots();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 8),
          child: Text('Community Gallery',
              style: TextStyle(fontWeight: FontWeight.bold)),
        ),

        // 3. Use FutureBuilder to resolve stored paths to URLs first
        FutureBuilder<List<String>>(
          future: _resolvePathsToUrls(spotGalleryPaths),
          builder: (context, gallerySnapshot) {
            final List<String> spotImageUrls = gallerySnapshot.data ?? [];
            final bool spotImagesLoading =
                gallerySnapshot.connectionState == ConnectionState.waiting;

            // 4. Use StreamBuilder to get image URLs from posts
            return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: postsStream,
              builder: (context, postsSnapshot) {
                if (spotImagesLoading ||
                    (postsSnapshot.connectionState == ConnectionState.waiting &&
                        spotImageUrls.isEmpty)) {
                  return const Center(child: CircularProgressIndicator());
                }

                // Get URLs from posts that match the current spotId
                final postImageUrls = postsSnapshot.data?.docs
                        .where(
                            (doc) => doc.data()['spotId'] == widget.spot['id'])
                        .map((doc) => doc.data()['image'] as String?)
                        .whereType<String>()
                        .toList() ??
                    [];

                // 5. Combine all image URLs
                final allImageUrls = [...spotImageUrls, ...postImageUrls];

                if (allImageUrls.isEmpty) {
                  return const Text('No gallery images or posts yet');
                }

                return SizedBox(
                  height: 120,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: allImageUrls.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 8),
                    itemBuilder: (context, i) {
                      final imageUrl = allImageUrls[i];

                      return GestureDetector(
                        onTap: () {
                          showDialog(
                            context: context,
                            builder: (_) {
                              return Dialog(
                                backgroundColor: Colors.black,
                                insetPadding: const EdgeInsets.all(16),
                                child: InteractiveViewer(
                                  panEnabled: true,
                                  minScale: 0.5,
                                  maxScale: 5.0,
                                  child: Image.network(imageUrl),
                                ),
                              );
                            },
                          );
                        },
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: Image.network(
                            imageUrl,
                            width: 120,
                            height: 120,
                            fit: BoxFit.cover,
                            loadingBuilder: (context, child, loadingProgress) {
                              if (loadingProgress == null) return child;
                              return Container(
                                width: 120,
                                height: 120,
                                color: Colors.grey[200],
                                child: const Center(
                                    child: CircularProgressIndicator(
                                        strokeWidth: 2)),
                              );
                            },
                            errorBuilder: (_, __, ___) => Container(
                              width: 120,
                              height: 120,
                              color: Colors.red[100],
                              child: const Center(
                                  child: Icon(Icons.error_outline,
                                      color: Colors.red)),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                );
              },
            );
          },
        ),
      ],
    );
  }

  void _navigateToCreatePostPage() {
    if (_auth.currentUser == null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Login required')));
      return;
    }
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => CreatePostPage(spot: widget.spot),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.spot['name'] ?? 'Spot Details'),
        backgroundColor: Theme.of(context).colorScheme.primary,
        foregroundColor: Colors.white,
      ),
      body: RefreshIndicator(
        onRefresh: _refreshPage,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // ----------------------------------------------------------
              // 🔥 Firebase Storage Image Loader (Option 2)
              // ----------------------------------------------------------
              if (_isLoadingImage)
                const SizedBox(
                  width: double.infinity,
                  height: 250,
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_imageUrl != null)
                Image.network(
                  _imageUrl!,
                  width: double.infinity,
                  height: 250,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => const SizedBox(
                    height: 250,
                    child: Center(child: Icon(Icons.broken_image, size: 80)),
                  ),
                )
              else
                const SizedBox(
                  width: double.infinity,
                  height: 250,
                  child: Center(child: Icon(Icons.broken_image, size: 80)),
                ),

              Padding(
                padding: const EdgeInsets.all(16.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(widget.spot['desc'] ?? '',
                        style: const TextStyle(fontSize: 16)),
                    const SizedBox(height: 16),
                    GridView.count(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      crossAxisCount: 2,
                      mainAxisSpacing: 12,
                      crossAxisSpacing: 12,
                      childAspectRatio: 3,
                      children: [
                        _LikeButtonWidget(
                          spotId: widget.spot['id'],
                          auth: _auth,
                          firestore: _firestore,
                          toggleLikeLogic: _toggleLikeLogic,
                        ),
                        ElevatedButton(
                          onPressed: _navigateToCreatePostPage,
                          child: const Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              FaIcon(FontAwesomeIcons.cameraRetro, size: 16),
                              SizedBox(width: 8),
                              Text('Upload Post'),
                            ],
                          ),
                        ),
                        ElevatedButton(
                          onPressed: _openNavigation,
                          child: const Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              FaIcon(FontAwesomeIcons.road, size: 16),
                              SizedBox(width: 8),
                              Text('Navigate'),
                            ],
                          ),
                        ),
                        ElevatedButton(
                          onPressed: _openStreetView,
                          child: const Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              FaIcon(FontAwesomeIcons.mapLocationDot, size: 16),
                              SizedBox(width: 8),
                              Text('Street View'),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    _buildGallery(),
                    const SizedBox(height: 24),
                    const Text('Leave a comment',
                        style: TextStyle(fontWeight: FontWeight.bold)),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _commentController,
                            decoration: const InputDecoration(
                                hintText: 'Type anything!'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        ElevatedButton(
                            onPressed: _postComment,
                            child: const Text('Post Comment')),
                      ],
                    ),
                    const SizedBox(height: 16),
                    const Text('Comments',
                        style: TextStyle(fontWeight: FontWeight.bold)),
                    _buildComments(),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LikeButtonWidget extends StatefulWidget {
  final String spotId;
  final FirebaseAuth auth;
  final FirebaseFirestore firestore;
  final Future<void> Function(FirebaseFirestore, String, String?)
      toggleLikeLogic;

  const _LikeButtonWidget({
    required this.spotId,
    required this.auth,
    required this.firestore,
    required this.toggleLikeLogic,
  });

  @override
  State<_LikeButtonWidget> createState() => _LikeButtonWidgetState();
}

class _LikeButtonWidgetState extends State<_LikeButtonWidget> {
  bool _isLiking = false;

  Future<void> _handleToggleLike() async {
    if (_isLiking) return;
    setState(() => _isLiking = true);
    try {
      await widget.toggleLikeLogic(
          widget.firestore, widget.spotId, widget.auth.currentUser?.uid);
    } finally {
      if (mounted) setState(() => _isLiking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream:
          widget.firestore.collection('spots').doc(widget.spotId).snapshots(),
      builder: (context, snapshot) {
        final uid = widget.auth.currentUser?.uid;
        final data = snapshot.data?.data() ?? {};
        final likes = data['likes'] ?? 0;
        final likedBy = List<String>.from(data['likedBy'] ?? []);
        final hasLiked = uid != null && likedBy.contains(uid);

        return ElevatedButton(
          onPressed: _isLiking ? null : _handleToggleLike,
          child: _isLiking
              ? const CircularProgressIndicator(color: Colors.white)
              : Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(hasLiked ? Icons.favorite : Icons.favorite_border,
                        color: hasLiked ? Colors.red : Colors.white),
                    const SizedBox(width: 8),
                    Text('Likes ($likes)'),
                  ],
                ),
        );
      },
    );
  }
}
