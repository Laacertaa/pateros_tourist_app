import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'admin_edit_spot_page.dart';
import 'package:firebase_storage/firebase_storage.dart';

class AdminSpotManagementPage extends StatefulWidget {
  const AdminSpotManagementPage({super.key});

  @override
  State<AdminSpotManagementPage> createState() =>
      _AdminSpotManagementPageState();
}

class _AdminSpotManagementPageState extends State<AdminSpotManagementPage> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseStorage _storage = FirebaseStorage.instance;
  String _searchQuery = '';

  // simple in-memory cache to avoid repeated aggregation queries while the page is active
  final Map<String, Future<Map<String, int>>> _metricsCache = {};

  /// Returns a map with keys 'likes' and 'views' for a spotId.
  /// First tries to read canonical fields on the spot document (likes, viewsCount, viewCount).
  /// If missing or zero, falls back to aggregating posts that reference the spot.
  Future<Map<String, int>> _getSpotMetrics(String spotId) async {
    try {
      int likes = 0;
      int views = 0;

      final spotDoc = await _firestore.collection('spots').doc(spotId).get();
      if (spotDoc.exists) {
        final data = spotDoc.data() as Map<String, dynamic>;
        likes =
            (data['likes'] as num? ?? data['likeCount'] as num? ?? 0).toInt();
        views = (data['viewsCount'] as num? ?? data['viewCount'] as num? ?? 0)
            .toInt();

        // if both values are present and non-zero, return immediately
        if (likes != 0 || views != 0) {
          return {'likes': likes, 'views': views};
        }
      }

      // fallback: aggregate across posts that reference this spot
      final postsSnap = await _firestore
          .collection('posts')
          .where('spotId', isEqualTo: spotId)
          .get();

      for (final p in postsSnap.docs) {
        final pdata = p.data();
        likes += (pdata['likes'] as num? ?? 0).toInt();
        views += (pdata['views'] as num? ?? pdata['viewsCount'] as num? ?? 0)
            .toInt();
      }

      return {'likes': likes, 'views': views};
    } catch (e) {
      debugPrint('Error computing metrics for spot $spotId: $e');
      return {'likes': 0, 'views': 0};
    }
  }

  /// Delete a spot after explicit textual confirmation ("CONFIRM").
  /// Also attempts to delete associated images from Firebase Storage and
  /// any posts that reference this spot (and their comments).
  Future<void> _deleteSpot(String spotId, String spotName) async {
    String confirmationInput = '';

    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) {
        return StatefulBuilder(builder: (context, setState) {
          return AlertDialog(
            title: const Text('Confirm Deletion'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                    'Type "CONFIRM" in the box below to permanently delete the spot "$spotName". This action cannot be undone.'),
                const SizedBox(height: 12),
                TextField(
                  autofocus: true,
                  onChanged: (v) => setState(() => confirmationInput = v),
                  decoration: const InputDecoration(
                    hintText: 'Type CONFIRM to delete',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                onPressed: confirmationInput == 'CONFIRM'
                    ? () => Navigator.of(context).pop(true)
                    : null,
                style:
                    ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
                child:
                    const Text('Delete', style: TextStyle(color: Colors.white)),
              ),
            ],
          );
        });
      },
    );

    if (confirmed != true) return;

    // Perform deletion work
    try {
      // 1) Read spot doc to obtain image PATHS (featured and gallery)
      final spotDoc = await _firestore.collection('spots').doc(spotId).get();

      final List<String> pathsToDelete = [];

      if (spotDoc.exists) {
        final data = spotDoc.data() as Map<String, dynamic>;

        // Add featured image path (stored under key 'image')
        final featuredImagePath = data['image'] as String?;
        if (featuredImagePath != null && featuredImagePath.isNotEmpty) {
          pathsToDelete.add(featuredImagePath);
        }

        // Add gallery image paths (stored under key 'imageUrls' as a list of paths)
        final List<String> galleryImagePaths =
            List<String>.from(data['imageUrls'] ?? []);
        pathsToDelete.addAll(galleryImagePaths);
      }

      // 2) Delete images from Firebase Storage using their paths
      for (final path in pathsToDelete) {
        try {
          // Use .ref().child(path) or .ref(path) since we store paths, not URLs
          final ref = _storage.ref().child(path);
          await ref.delete();
        } catch (e) {
          // It's possible the file doesn't exist anymore, log warning but continue
          debugPrint('Warning: failed to delete storage path $path: $e');
        }
      }

      // 3) Delete posts that reference this spot (and their comments)
      final postsSnap = await _firestore
          .collection('posts')
          .where('spotId', isEqualTo: spotId)
          .get();
      for (final postDoc in postsSnap.docs) {
        // delete comments subcollection if exists
        final commentsCol = _firestore
            .collection('posts')
            .doc(postDoc.id)
            .collection('comments');
        final commentsSnap = await commentsCol.get();
        for (final c in commentsSnap.docs) {
          try {
            await commentsCol.doc(c.id).delete();
          } catch (_) {}
        }
        // delete the post itself
        try {
          await _firestore.collection('posts').doc(postDoc.id).delete();
        } catch (_) {}
      }

      // 4) Finally delete the spot document
      await _firestore.collection('spots').doc(spotId).delete();

      // invalidate cache for this spot
      _metricsCache.remove(spotId);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text(
                  '✅ Spot "$spotName" and related data deleted successfully!')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('❌ Error deleting spot: $e')),
        );
      }
    }
  }

  void _navigateToAddSpot() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => const AdminAddEditSpotPage(
          action: SpotAction.add,
        ),
      ),
    );
  }

  /// Navigate to edit page using spotId (fetches the document snapshot first).
  Future<void> _navigateToEditSpotById(String spotId) async {
    try {
      final doc = await _firestore.collection('spots').doc(spotId).get();
      if (!doc.exists) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Spot not found.')),
          );
        }
        return;
      }

      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (context) => AdminAddEditSpotPage(
            action: SpotAction.edit,
            spotDoc: doc,
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to open editor: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    // Note: We use the actual 'spots' collection, not the hardcoded sampleSpots.
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _navigateToAddSpot,
        icon: const Icon(Icons.add),
        label: const Text('Add New Spot'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16.0),
            child: TextField(
              decoration: InputDecoration(
                labelText: 'Search Spots',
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
              stream: _firestore.collection('spots').snapshots(),
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Center(child: Text('Error: ${snapshot.error}'));
                }
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }

                final spotDocs = snapshot.data!.docs.where((doc) {
                  final data = doc.data() as Map<String, dynamic>;
                  final name = (data['name'] as String? ?? '').toLowerCase();
                  final category =
                      (data['category'] as String? ?? '').toLowerCase();
                  return name.contains(_searchQuery) ||
                      category.contains(_searchQuery);
                }).toList();

                if (spotDocs.isEmpty) {
                  return Center(
                      child: Text(_searchQuery.isEmpty
                          ? 'No tourist spots added yet.'
                          : 'No spots found matching "$_searchQuery".'));
                }

                return ListView.builder(
                  itemCount: spotDocs.length,
                  itemBuilder: (context, index) {
                    final doc = spotDocs[index];
                    final data = doc.data() as Map<String, dynamic>;
                    final name = data['name'] ?? 'Spot N/A';
                    final category = data['category'] ?? 'Category N/A';
                    final spotId = doc.id;

                    // metrics future (cached)
                    final metricsFuture =
                        _metricsCache[spotId] ??= _getSpotMetrics(spotId);

                    return Card(
                      margin: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 8),
                      child: ListTile(
                        leading: const Icon(Icons.location_city,
                            size: 40, color: Colors.teal),
                        title: Text(name,
                            style:
                                const TextStyle(fontWeight: FontWeight.bold)),
                        subtitle: FutureBuilder<Map<String, int>>(
                          future: metricsFuture,
                          builder: (context, snapMetrics) {
                            final likesVal = snapMetrics.data?['likes'] ??
                                (data['likes'] as num? ?? 0).toInt();
                            final viewsVal = snapMetrics.data?['views'] ??
                                (data['viewsCount'] as num? ??
                                        data['viewCount'] as num? ??
                                        0)
                                    .toInt();

                            return Text(
                                '$category\nLikes: $likesVal | Views: $viewsVal');
                          },
                        ),
                        isThreeLine: true,
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              icon: const Icon(Icons.edit, color: Colors.blue),
                              onPressed: () => _navigateToEditSpotById(doc.id),
                            ),
                            IconButton(
                              icon: const Icon(Icons.delete, color: Colors.red),
                              onPressed: () => _deleteSpot(doc.id, name),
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
