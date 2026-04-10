import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:intl/intl.dart';
import 'package:fl_chart/fl_chart.dart';

// --- NEW DIALOGS FOR STAT CARDS ---

// 1. Dialog for Total Users Registered - FIXED
class _UserListDialog extends StatelessWidget {
  const _UserListDialog();

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('All Registered Users'),
      content: SizedBox(
        width: double.maxFinite,
        child: StreamBuilder<QuerySnapshot>(
          stream: FirebaseFirestore.instance.collection('users').snapshots(),
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) {
              return Center(child: Text('Error: ${snapshot.error}'));
            }
            if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
              return const Center(child: Text('No users found.'));
            }

            final users = snapshot.data!.docs;

            return ListView.builder(
              itemCount: users.length,
              itemBuilder: (context, index) {
                final userData = users[index].data() as Map<String, dynamic>;

                // FIX: Use 'isAdmin' field for status (default to false)
                final isAdmin = userData['isAdmin'] == true;
                // FIX: Use 'avatar' field for the URL
                final avatarUrl = userData['avatar'] as String?;
                final displayName =
                    '${userData['firstName'] ?? ''} ${userData['lastName'] ?? ''}';

                // --- MODIFICATION: Removed Card and adopted ListTile + Divider style ---
                return Column(
                  children: [
                    ListTile(
                      dense: true, // Use dense style like _SpotsListDialog
                      leading: CircleAvatar(
                        // FIX: Display network image if URL is present, otherwise fallback to first letter of username
                        backgroundImage:
                            (avatarUrl != null && avatarUrl.isNotEmpty)
                                ? NetworkImage(avatarUrl)
                                : null,
                        child: (avatarUrl == null || avatarUrl.isEmpty)
                            ? Text((userData['username'] as String?)
                                    ?.substring(0, 1)
                                    .toUpperCase() ??
                                '?')
                            : null,
                      ),
                      title: Text(userData['username'] ?? 'No Username'),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Name: $displayName'),
                          Text('Email: ${userData['email'] ?? 'N/A'}'),
                          Text('Status: ${isAdmin ? 'Admin' : 'User'}',
                              style: TextStyle(
                                  color: isAdmin ? Colors.red : Colors.green)),
                        ],
                      ),
                    ),
                    const Divider(height: 1), // Add divider
                  ],
                );
              },
            );
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }
}

// 2. Dialog for Total Tourist Spots
class _SpotsListDialog extends StatelessWidget {
  const _SpotsListDialog();

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('All Tourist Spots by Category'),
      content: SizedBox(
        width: double.maxFinite,
        child: StreamBuilder<QuerySnapshot>(
          // Fetch all spots and order them by category, then name
          stream: FirebaseFirestore.instance
              .collection('spots')
              .orderBy('category', descending: false)
              .orderBy('name', descending: false)
              .snapshots(),
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) {
              return Center(child: Text('Error: ${snapshot.error}'));
            }
            if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
              return const Center(child: Text('No spots found.'));
            }

            final spots = snapshot.data!.docs;
            String? currentCategory;

            return ListView.builder(
              itemCount: spots.length,
              itemBuilder: (context, index) {
                final spotData = spots[index].data() as Map<String, dynamic>;
                final category =
                    spotData['category'] as String? ?? 'Uncategorized';
                final spotName = spotData['name'] as String? ?? 'No Name';
                final likes = (spotData['likes'] as num? ?? 0).toInt();
                final views = (spotData['viewCount'] as num? ?? 0).toInt();

                final bool isNewCategory = category != currentCategory;
                currentCategory = category;

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (isNewCategory)
                      Padding(
                        padding: const EdgeInsets.only(top: 12.0, bottom: 4.0),
                        child: Text(
                          category,
                          style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: Colors.teal),
                        ),
                      ),
                    ListTile(
                      dense: true,
                      title: Text(spotName,
                          style: const TextStyle(fontWeight: FontWeight.w500)),
                      subtitle: Text(
                          'Likes: ${NumberFormat.compact().format(likes)} | Views: ${NumberFormat.compact().format(views)}'),
                    ),
                    const Divider(height: 1),
                  ],
                );
              },
            );
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }
}

// 3. Dialog for Total Posts (User Posts Count)
class _UserPostsCountDialog extends StatelessWidget {
  const _UserPostsCountDialog();

  // Helper method to aggregate posts per user
  Future<List<Map<String, dynamic>>> _fetchUserPostCounts() async {
    final firestore = FirebaseFirestore.instance;
    final usersSnapshot = await firestore.collection('users').get();
    usersSnapshot.docs.map((doc) => doc.data()).toList();

    // Fetch all posts to count them per user
    final postsSnapshot = await firestore.collection('posts').get();
    final Map<String, int> postCounts = {};

    for (var doc in postsSnapshot.docs) {
      final data = doc.data();
      final userId = data['user'] as String?; // Field is 'user'
      if (userId != null && userId.isNotEmpty) {
        postCounts[userId] = (postCounts[userId] ?? 0) + 1;
      }
    }

    // Merge user data with post counts and sort
    final List<Map<String, dynamic>> userPostList = [];
    for (var user in usersSnapshot.docs) {
      final data = user.data();
      final userId = user.id;

      userPostList.add({
        'firstName': data['firstName'] ?? '',
        'lastName': data['lastName'] ?? '',
        'username': data['username'] ?? 'N/A',
        'totalPosts': postCounts[userId] ?? 0,
      });
    }

    // Sort by total posts descending
    userPostList.sort((a, b) => b['totalPosts'].compareTo(a['totalPosts']));

    return userPostList;
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Users by Total Posts'),
      content: SizedBox(
        width: double.maxFinite,
        child: FutureBuilder<List<Map<String, dynamic>>>(
          future: _fetchUserPostCounts(),
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) {
              return Center(child: Text('Error: ${snapshot.error}'));
            }
            if (!snapshot.hasData || snapshot.data!.isEmpty) {
              return const Center(child: Text('No users or posts found.'));
            }

            final userPosts = snapshot.data!;

            return ListView.builder(
              itemCount: userPosts.length,
              itemBuilder: (context, index) {
                final data = userPosts[index];
                final displayName = '${data['firstName']} ${data['lastName']}';

                return ListTile(
                  title: Text(displayName),
                  subtitle: Text(data['username'] as String),
                  trailing: Text('${data['totalPosts']} Posts',
                      style: const TextStyle(
                          fontWeight: FontWeight.bold, fontSize: 16)),
                );
              },
            );
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }
}

// 4. Dialog for Total Reports (Reports by Category)
class _ReportsByCategoryDialog extends StatelessWidget {
  const _ReportsByCategoryDialog();

  // Helper method to aggregate reports by reason (category)
  Future<Map<String, int>> _fetchReportsByCategory() async {
    final firestore = FirebaseFirestore.instance;
    final reportsSnapshot = await firestore.collection('reports').get();
    final Map<String, int> categoryCounts = {};

    for (var doc in reportsSnapshot.docs) {
      final data = doc.data();
      final reason = data['reason'] as String? ?? 'Other';
      categoryCounts[reason] = (categoryCounts[reason] ?? 0) + 1;
    }

    // Sort by count descending
    final sortedEntries = categoryCounts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    return Map.fromEntries(sortedEntries);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Reports Sorted by Category'),
      content: SizedBox(
        width: double.maxFinite,
        child: FutureBuilder<Map<String, int>>(
          future: _fetchReportsByCategory(),
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) {
              return Center(child: Text('Error: ${snapshot.error}'));
            }
            if (!snapshot.hasData || snapshot.data!.isEmpty) {
              return const Center(child: Text('No reports found.'));
            }

            final reportCategories = snapshot.data!;

            return ListView.builder(
              itemCount: reportCategories.length,
              itemBuilder: (context, index) {
                final category = reportCategories.keys.elementAt(index);
                final count = reportCategories.values.elementAt(index);

                return ListTile(
                  leading: Text('#${index + 1}',
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                  title: Text(category,
                      style: const TextStyle(fontWeight: FontWeight.w500)),
                  trailing: Text(NumberFormat.compact().format(count),
                      style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                          color: Colors.red)),
                );
              },
            );
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }
}

// 5. Dialog for Contact Messages (Conversations)
class _ConversationsListDialog extends StatelessWidget {
  const _ConversationsListDialog();

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('All Conversations'),
      content: SizedBox(
        width: double.maxFinite,
        // FIX: Replaced FutureBuilder with StreamBuilder for real-time updates
        child: StreamBuilder<QuerySnapshot>(
          stream: FirebaseFirestore.instance
              .collection('conversations')
              .snapshots(),
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) {
              return Center(child: Text('Error: ${snapshot.error}'));
            }
            if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
              return const Center(child: Text('No conversations found.'));
            }

            final conversations = snapshot.data!.docs;

            return ListView.builder(
              itemCount: conversations.length,
              itemBuilder: (context, index) {
                final data =
                    conversations[index].data() as Map<String, dynamic>;

                final lastMessage =
                    data['lastMessage'] as String? ?? 'No previous message.';
                final isClosed = data['isClosed'] as bool? ?? false;
                final isRecycled = data['isRecycled'] as bool? ?? false;
                final userName = data['userName'] as String? ?? 'Unknown User';
                final userEmail = data['userEmail'] as String? ?? 'N/A';

                final statusText = isClosed
                    ? 'Admin Closed'
                    : isRecycled
                        ? 'User Recycled'
                        : 'Open';

                // --- MODIFICATION: Adopted ListTile + Divider style ---
                return Column(
                  children: [
                    ListTile(
                      dense: true, // Use dense style like the others
                      title: Text(
                          userName.trim().isEmpty ? 'Unknown User' : userName,
                          style: const TextStyle(fontWeight: FontWeight.w500)),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Email: $userEmail'),
                          Text(
                            'Last Message: $lastMessage',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontStyle: FontStyle.italic,
                                color: Colors.grey),
                          ),
                        ],
                      ),
                      trailing: Text(statusText,
                          style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 12,
                              color: isClosed || isRecycled
                                  ? Colors.grey
                                  : Colors.green)),
                    ),
                    const Divider(height: 1), // Add divider
                  ],
                );
              },
            );
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }
}

// 6. Dialog for Top Liked Spots (All Spots by Likes)
class _AllSpotsByLikesDialog extends StatelessWidget {
  const _AllSpotsByLikesDialog();

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('All Spots Sorted by Likes'),
      content: SizedBox(
        width: double.maxFinite,
        child: StreamBuilder<QuerySnapshot>(
          // Fetch all spots and order them by likes, descending
          stream: FirebaseFirestore.instance
              .collection('spots')
              .orderBy('likes', descending: true)
              .orderBy('viewCount', descending: true)
              .snapshots(),
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) {
              return Center(child: Text('Error: ${snapshot.error}'));
            }
            if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
              return const Center(child: Text('No spots found.'));
            }

            final spots = snapshot.data!.docs;

            return ListView.builder(
              itemCount: spots.length,
              itemBuilder: (context, index) {
                final spotData = spots[index].data() as Map<String, dynamic>;
                final category =
                    spotData['category'] as String? ?? 'Uncategorized';
                final spotName = spotData['name'] as String? ?? 'No Name';
                final likes = (spotData['likes'] as num? ?? 0).toInt();
                final views = (spotData['viewCount'] as num? ?? 0).toInt();

                return ListTile(
                  dense: true,
                  leading: Text('#${index + 1}',
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                  title: Text(spotName,
                      style: const TextStyle(fontWeight: FontWeight.w500)),
                  subtitle: Text(
                      'Category: $category | Views: ${NumberFormat.compact().format(views)}'),
                  trailing: Text(
                      '${NumberFormat.compact().format(likes)} Likes',
                      style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: Colors.pink[700])),
                );
              },
            );
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }
}

// Helper Widget for the Dashboard Cards - MODIFIED TO BE CLICKABLE
// Helper Widget for the Dashboard Cards - MODIFIED FOR UNIFORM ICON PLACEMENT
class _StatCard extends StatelessWidget {
  final String title;
  final String value;
  final IconData icon;
  final Color color;
  final VoidCallback onTap; // Added onTap

  const _StatCard({
    required this.title,
    required this.value,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 4,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: InkWell(
        // Added InkWell for tap detection and visual feedback
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(16.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.start,
            children: [
              // 1. TOP ROW: Icon, Title, and Info Icon (for uniform spacing)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(icon, color: color, size: 30),
                  const SizedBox(width: 8),
                  Expanded(
                    // Use Expanded to give the title max space
                    child: Text(
                      title,
                      style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: Colors.grey[700]),
                      maxLines: 2,
                      overflow: TextOverflow.clip,
                    ),
                  ),
                  // The info icon, now placed consistently in the top right
                  Icon(Icons.info_outline, color: Colors.grey[400]),
                ],
              ),
              const SizedBox(height: 16), // Increased space for clarity

              // 2. VALUE
              Text(
                value,
                style: TextStyle(
                  fontSize: 34,
                  fontWeight: FontWeight.bold,
                  color: color,
                ),
              ),

              // 3. FIXED SPACE (Replaces Spacer() for uniformity)
              const SizedBox(height: 10),
            ],
          ),
        ),
      ),
    );
  }
}

// ✅ CONVERTED TO STATEFUL WIDGET: Renders the Pie Chart using fl_chart
class _ViewsPieChart extends StatefulWidget {
  final List<Map<String, dynamic>> spotsData;

  const _ViewsPieChart({required this.spotsData});

  @override
  State<_ViewsPieChart> createState() => _ViewsPieChartState();
}

class _ViewsPieChartState extends State<_ViewsPieChart> {
  int _touchedIndex = -1;
  bool _showAllSpots = false;

  /// Generate a unique, deterministic color based on spot name hash
  Color _getColorFromSpotName(String spotName) {
    final hash = spotName.hashCode.abs();
    final hue = (hash % 360).toDouble();

    // HSV color space for vibrant, distinct colors
    // Saturation: 0.7-0.9 (vibrant)
    // Value: 0.85-0.95 (bright but not washed out)
    final saturation = 0.75 + ((hash ~/ 360) % 25) / 100.0;
    final value = 0.90;

    return HSVColor.fromAHSV(1.0, hue, saturation, value).toColor();
  }

  @override
  Widget build(BuildContext context) {
    final List<Map<String, dynamic>> visibleSpotsData = widget.spotsData
        .where((spot) => (spot['viewCount'] as int) > 0)
        .toList();

    if (visibleSpotsData.isEmpty) {
      return const Center(child: Text('No spots data available to chart.'));
    }

    final totalViews = visibleSpotsData.fold<int>(
        0, (viewSum, spot) => viewSum + (spot['viewCount'] as int));

    final pieSections = visibleSpotsData.asMap().entries.map((entry) {
      final index = entry.key;
      final spot = entry.value;
      final spotName = spot['spotName'] as String;
      final views = spot['viewCount'] as int;
      final color = _getColorFromSpotName(spotName);

      final isTouched = index == _touchedIndex;
      final radius = isTouched ? 120.0 : 100.0;

      const titleText = '';

      return PieChartSectionData(
        color: color,
        value: views.toDouble(),
        title: titleText,
        radius: radius,
        titleStyle: TextStyle(
          fontSize: isTouched ? 16 : 12,
          fontWeight: FontWeight.bold,
          color: Colors.white,
          shadows: [Shadow(color: Colors.black, blurRadius: 2)],
        ),
      );
    }).toList();

    List<Map<String, dynamic>> reorderedSpotsData = List.from(visibleSpotsData);

    if (_touchedIndex != -1 && _touchedIndex < visibleSpotsData.length) {
      final touchedSpot = visibleSpotsData[_touchedIndex];
      reorderedSpotsData.removeAt(_touchedIndex);
      reorderedSpotsData.insert(0, touchedSpot);
    }

    final displayedSpots = _showAllSpots
        ? reorderedSpotsData
        : reorderedSpotsData.take(3).toList();
    final hasMoreSpots = reorderedSpotsData.length > 3;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 320,
          width: double.infinity,
          child: PieChart(
            PieChartData(
              pieTouchData: PieTouchData(
                touchCallback: (FlTouchEvent event, pieTouchResponse) {
                  setState(() {
                    if (!event.isInterestedForInteractions ||
                        pieTouchResponse == null ||
                        pieTouchResponse.touchedSection == null) {
                      _touchedIndex = -1;
                      return;
                    }
                    _touchedIndex =
                        pieTouchResponse.touchedSection!.touchedSectionIndex;
                  });
                },
              ),
              sections: pieSections,
              centerSpaceRadius: 40,
              sectionsSpace: 2,
            ),
          ),
        ),
        const SizedBox(height: 24),
        Text(
          'View Distribution Data (Total: ${NumberFormat.compact().format(totalViews)} Views):',
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
        const Divider(),
        ...displayedSpots.map((spot) {
          final originalIndex = visibleSpotsData.indexOf(spot);
          final spotName = spot['spotName'] as String;
          final views = spot['viewCount'] as int;
          final percentage = totalViews > 0 ? (views / totalViews) * 100 : 0.0;
          final color = _getColorFromSpotName(spotName);
          final isHighlighted = originalIndex == _touchedIndex;

          return Container(
            decoration: BoxDecoration(
              color:
                  isHighlighted ? color.withOpacity(0.2) : Colors.transparent,
              borderRadius: BorderRadius.circular(4),
              border: isHighlighted ? Border.all(color: color, width: 2) : null,
            ),
            padding: const EdgeInsets.symmetric(vertical: 4.0, horizontal: 8.0),
            margin: const EdgeInsets.only(bottom: 2),
            child: Row(
              children: [
                Container(
                  width: 16,
                  height: 16,
                  color: color,
                  margin: const EdgeInsets.only(right: 8),
                ),
                Expanded(
                  child: Text(
                    spotName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontWeight: isHighlighted
                            ? FontWeight.bold
                            : FontWeight.normal),
                  ),
                ),
                Text(
                  '${NumberFormat.compact().format(views)} views (${percentage.toStringAsFixed(1)}%)',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ],
            ),
          );
        }),
        if (hasMoreSpots)
          Padding(
            padding: const EdgeInsets.only(top: 12.0),
            child: TextButton(
              onPressed: () {
                setState(() {
                  _showAllSpots = !_showAllSpots;
                });
              },
              child: Text(
                _showAllSpots ? 'See Less' : 'See More',
                style: const TextStyle(
                  color: Colors.blue,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class AdminDashboardPage extends StatefulWidget {
  const AdminDashboardPage({super.key});

  @override
  State<AdminDashboardPage> createState() => _AdminDashboardPageState();
}

class _AdminDashboardPageState extends State<AdminDashboardPage> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  // REMOVED: late Future<Map<String, dynamic>> _statsFuture;
  final ScrollController _scrollController = ScrollController();
  // Key is kept to force the FutureBuilder inside _CategoryBarChartSection to rebuild
  Key _categoryChartKey = UniqueKey();

  @override
  void initState() {
    super.initState();
    // REMOVED: _statsFuture initialization
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  // --- ADDED HELPER METHODS TO FIX ERRORS ---

  // 1. Method to show dialogs when stat cards are tapped
  void _showStatsDialog(Widget dialogContent) {
    showDialog(
      context: context,
      builder: (context) => dialogContent,
    );
  }

  // 2. Method to scroll to the Pie Chart when the analytics card is tapped
  void _scrollToPieChart() {
    // Scrolls to the top of the SingleChildScrollView (where the charts are)
    _scrollController.animateTo(
      0.0,
      duration: const Duration(milliseconds: 500),
      curve: Curves.easeInOut,
    );
  }

  // --- REVISED STREAMING METHODS FOR REAL-TIME STATS ---

  // 1. Total Users
  Stream<int> _getTotalUsersStream() {
    return _firestore
        .collection('users')
        .snapshots()
        .map((snapshot) => snapshot.size);
  }

  // 2. Total Tourist Spots
  Stream<int> _getTotalSpotsStream() {
    return _firestore
        .collection('spots')
        .snapshots()
        .map((snapshot) => snapshot.size);
  }

  // 3. Total Reports
  Stream<int> _getTotalReportsStream() {
    return _firestore
        .collection('reports')
        .snapshots()
        .map((snapshot) => snapshot.size);
  }

  // 4. Open Conversations
  Stream<int> _getOpenConversationsCountStream() {
    return _firestore.collection('conversations').snapshots().map((snapshot) {
      final openConversations = snapshot.docs.where((doc) {
        final data = doc.data();
        final isClosed = data['isClosed'] == true;
        final isRecycled = data['isRecycled'] == true;
        return !isClosed && !isRecycled;
      }).length;
      return openConversations;
    });
  }

  // 5. Total Posts
  Stream<int> _getTotalPostsStream() {
    // Requires a collection group index for 'posts'.
    return _firestore
        .collectionGroup('posts')
        .snapshots()
        .map((snapshot) => snapshot.size);
  }

  // 6. Most Visited Spot (Stream for Analytics Card)
  Stream<Map<String, dynamic>> _getAnalyticsStream() {
    return _firestore
        .collection('spots')
        .orderBy('viewCount', descending: true)
        .limit(1)
        .snapshots()
        .map((snapshot) {
      final mostVisitedSpotDoc =
          snapshot.docs.isNotEmpty ? snapshot.docs.first : null;
      final mostVisitedSpotName = mostVisitedSpotDoc?.data()['name'] ?? 'N/A';
      final mostVisitedSpotViews =
          (mostVisitedSpotDoc?.data()['viewCount'] as num? ?? 0).toInt();

      return {
        'mostVisitedSpotName': mostVisitedSpotName,
        'mostVisitedSpotViews': mostVisitedSpotViews,
      };
    });
  }

  // 7. Top Liked Spots (Stream for Analytics Card)
  Stream<List<String>> _getTopLikedSpotsStream() {
    return _firestore
        .collection('spots')
        .orderBy('likes', descending: true)
        .limit(3)
        .snapshots()
        .map((snapshot) {
      return snapshot.docs.map((doc) {
        final spotData = doc.data();
        final spotName = spotData['name'] ?? 'Unknown Spot';
        final likes = (spotData['likes'] as num? ?? 0).toInt();
        return '$spotName (${NumberFormat.compact().format(likes)} Likes)';
      }).toList();
    });
  }

  // --- RETAINED METHODS FOR GRAPHS/CHARTS ---

  /// Stream all spots, sorted by viewCount (highest first) - used by Pie Chart
  Stream<QuerySnapshot> _getSpotsByViews() {
    return _firestore
        .collection('spots')
        .orderBy('viewCount', descending: true)
        .snapshots();
  }

  /// Compute per-category stats from Firestore - used by Bar Chart
  Future<Map<String, Map<String, int>>> _computeCategoryStats(
      List<String> categoriesOfInterest) async {
    final Map<String, Map<String, int>> stats = {
      for (var c in categoriesOfInterest) c: {'views': 0, 'posts': 0}
    };

    // 1) Aggregate views per category from 'spots' collection
    final spotsSnap = await _firestore.collection('spots').get();
    for (var doc in spotsSnap.docs) {
      final data = doc.data();
      final viewCount = (data['viewCount'] as num? ?? 0).toInt();
      final category = (data['category'] as String?)?.trim() ?? 'Uncategorized';

      if (stats.containsKey(category)) {
        stats[category]!['views'] = stats[category]!['views']! + viewCount;
      }
    }

    // 2) Aggregate posts per category using collectionGroup('posts')
    try {
      final postsSnap = await _firestore.collectionGroup('posts').get();
      for (var postDoc in postsSnap.docs) {
        final postData = postDoc.data();
        final spotId = (postData['spotId'] as String?) ?? '';

        String category = 'Uncategorized';
        if (spotId.isNotEmpty) {
          try {
            final spotDoc =
                await _firestore.collection('spots').doc(spotId).get();
            if (spotDoc.exists) {
              category = (spotDoc.data()?['category'] as String?)?.trim() ??
                  'Uncategorized';
            }
          } catch (_) {
            // ignore errors, use default category
          }
        }

        if (stats.containsKey(category)) {
          stats[category]!['posts'] = stats[category]!['posts']! + 1;
        }
      }
    } catch (e) {
      debugPrint('Warning: failed to compute posts by category: $e');
    }

    return stats;
  }

  // NEW METHOD: Function to re-fetch the dashboard stats and reset chart key
  Future<void> _refreshData() async {
    // Stat cards update via StreamBuilder, so we only need to force the Bar Chart to rebuild
    setState(() {
      // Changing the key forces _CategoryBarChartSection's FutureBuilder to rebuild
      _categoryChartKey = UniqueKey();
    });
  }

  // --- BUILD METHOD: NOW WITHOUT THE OUTER FUTUREBUILDER ---

  @override
  Widget build(BuildContext context) {
    // REMOVED: Outer FutureBuilder, content is now directly under SingleChildScrollView
    return Scaffold(
      body: RefreshIndicator(
        onRefresh: _refreshData, // THE PULL-TO-REFRESH LOGIC
        child: SingleChildScrollView(
          controller: _scrollController,
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // ------------------------------------------------
              // REAL-TIME SPOT VIEWS PIE CHART RANKING (RESTORED)
              // ------------------------------------------------
              const Text('Real-time Spot View Ranking (Pie Chart)',
                  style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
              const Divider(),
              const SizedBox(height: 16),
              StreamBuilder<QuerySnapshot>(
                stream: _getSpotsByViews(),
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  if (snapshot.hasError) {
                    return Center(
                        child: Text(
                            'Error loading spot views: ${snapshot.error}'));
                  }
                  if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
                    return const Center(child: Text('No spots found.'));
                  }

                  final spots = snapshot.data!.docs;

                  // Prepare data for the Pie Chart
                  final spotsData = spots.map((doc) {
                    final data = doc.data() as Map<String, dynamic>;
                    final spotName = data['name'] ?? 'Unknown Spot';
                    final viewCount = (data['viewCount'] as num? ?? 0).toInt();
                    return {'spotName': spotName, 'viewCount': viewCount};
                  }).toList();

                  // Use the fl_chart-based widget with interactivity
                  return _ViewsPieChart(spotsData: spotsData);
                },
              ),

              // ------------------------------------------------
              // GROUPED BAR CHART: Views vs Posts per Category (RESTORED)
              // ------------------------------------------------
              const SizedBox(height: 40),
              const Text('Views vs Posts per Category',
                  style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
              const Divider(),
              const SizedBox(height: 12),

              _CategoryBarChartSection(
                key: _categoryChartKey, // Key for explicit refresh
                categories: const [
                  'Tourist & Heritage Spots',
                  'Local Cuisine & Products',
                  'Barangay Halls',
                  'Schools',
                ],
                computeStatsCallback: (categories) =>
                    _computeCategoryStats(categories),
              ),

              const SizedBox(height: 40),

              // ------------------------------------------------
              // OVERALL APP STATISTICS (NOW USING STREAMS)
              // ------------------------------------------------
              const Text('Overall App Statistics',
                  style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
              const SizedBox(height: 20),

              GridView.count(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                crossAxisCount: 2,
                childAspectRatio: 1.0,
                crossAxisSpacing: 16,
                mainAxisSpacing: 16,
                children: [
                  // 1. Total Users Registered - StreamBuilder
                  StreamBuilder<int>(
                    stream: _getTotalUsersStream(),
                    builder: (context, snapshot) {
                      final totalUsers =
                          NumberFormat.compact().format(snapshot.data ?? 0);
                      return _StatCard(
                        title: 'Total Users Registered',
                        value: totalUsers,
                        icon: Icons.people_alt,
                        color: Colors.blue.shade700,
                        onTap: () => _showStatsDialog(const _UserListDialog()),
                      );
                    },
                  ),
                  // 2. Total Tourist Spots - StreamBuilder
                  StreamBuilder<int>(
                    stream: _getTotalSpotsStream(),
                    builder: (context, snapshot) {
                      final totalSpots =
                          NumberFormat.compact().format(snapshot.data ?? 0);
                      return _StatCard(
                        title: 'Total Tourist Spots',
                        value: totalSpots,
                        icon: Icons.map,
                        color: Colors.teal.shade700,
                        onTap: () => _showStatsDialog(const _SpotsListDialog()),
                      );
                    },
                  ),
                  // 3. Total Posts - StreamBuilder
                  StreamBuilder<int>(
                    stream: _getTotalPostsStream(),
                    builder: (context, snapshot) {
                      final totalPosts =
                          NumberFormat.compact().format(snapshot.data ?? 0);
                      return _StatCard(
                        title: 'Total Posts',
                        value: totalPosts,
                        icon: Icons.forum,
                        color: Colors.orange.shade700,
                        onTap: () =>
                            _showStatsDialog(const _UserPostsCountDialog()),
                      );
                    },
                  ),
                  // 4. Total Reports - StreamBuilder
                  StreamBuilder<int>(
                    stream: _getTotalReportsStream(),
                    builder: (context, snapshot) {
                      final totalReports =
                          NumberFormat.compact().format(snapshot.data ?? 0);
                      return _StatCard(
                        title: 'Total Reports Received',
                        value: totalReports,
                        icon: Icons.flag,
                        color: Colors.red.shade700,
                        onTap: () =>
                            _showStatsDialog(const _ReportsByCategoryDialog()),
                      );
                    },
                  ),
                  // 5. Open Conversations - StreamBuilder
                  StreamBuilder<int>(
                    stream: _getOpenConversationsCountStream(),
                    builder: (context, snapshot) {
                      final totalMessages =
                          NumberFormat.compact().format(snapshot.data ?? 0);
                      return _StatCard(
                        title: 'Open Conversations',
                        value: totalMessages,
                        icon: Icons.email,
                        color: Colors.purple.shade700,
                        onTap: () =>
                            _showStatsDialog(const _ConversationsListDialog()),
                      );
                    },
                  ),
                ],
              ),
              const SizedBox(height: 40),

              // --- Analytics Section (Now using dedicated StreamBuilders) ---
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Most Visited Tourist Spot - StreamBuilder
                  Expanded(
                    child: StreamBuilder<Map<String, dynamic>>(
                      stream: _getAnalyticsStream(),
                      builder: (context, snapshot) {
                        final mostVisitedSpotName =
                            snapshot.data?['mostVisitedSpotName'] ?? 'N/A';
                        final mostVisitedSpotViews =
                            snapshot.data?['mostVisitedSpotViews'] ?? 0;

                        final mostVisitedDisplay = mostVisitedSpotName == 'N/A'
                            ? 'N/A'
                            : '$mostVisitedSpotName (${NumberFormat.compact().format(mostVisitedSpotViews)} Views)';

                        return InkWell(
                          onTap: _scrollToPieChart, // Calls the helper method
                          child: Card(
                            elevation: 4,
                            child: Padding(
                              padding: const EdgeInsets.all(16.0),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                      'Most Visited Tourist Spot (Tap to view Pie Chart)',
                                      style: TextStyle(
                                          fontSize: 18,
                                          fontWeight: FontWeight.bold)),
                                  const SizedBox(height: 10),
                                  Text(
                                    mostVisitedDisplay,
                                    style: TextStyle(
                                        fontSize: 22,
                                        fontWeight: FontWeight.w600,
                                        color: Colors.blueGrey[800]),
                                  ),
                                  const SizedBox(height: 10),
                                  Text(
                                    mostVisitedSpotName == 'N/A'
                                        ? 'Spot data missing or index required. Ensure spots have a \'viewCount\' field and required index is set in Firestore for the query to work.'
                                        : 'Based on the highest accumulated viewCount in Firestore.',
                                    style: const TextStyle(color: Colors.grey),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(width: 16),
                  // Top 3 Liked Spots - StreamBuilder
                  Expanded(
                    child: StreamBuilder<List<String>>(
                      stream: _getTopLikedSpotsStream(),
                      builder: (context, snapshot) {
                        final topLikedSpotsList = snapshot.data ?? [];
                        // Check if list is empty before joining (prevents error)
                        final topLikedSpotsText = topLikedSpotsList.isEmpty
                            ? 'N/A'
                            : topLikedSpotsList
                                .asMap()
                                .entries
                                .map((entry) =>
                                    '${entry.key + 1}. ${entry.value}')
                                .join('\n');

                        return InkWell(
                          onTap: () => _showStatsDialog(
                              const _AllSpotsByLikesDialog()), // Calls the helper method
                          child: Card(
                            elevation: 4,
                            child: Padding(
                              padding: const EdgeInsets.all(16.0),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                      'Top 3 Liked Spots (Tap to view All)',
                                      style: TextStyle(
                                          fontSize: 18,
                                          fontWeight: FontWeight.bold)),
                                  const SizedBox(height: 10),
                                  Text(
                                    topLikedSpotsText,
                                    style: TextStyle(
                                        fontSize: 16, color: Colors.pink[700]),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 40),
            ],
          ),
        ),
      ),
    );
  }
}

/// Widget that displays the grouped bar chart for categories.
class _CategoryBarChartSection extends StatefulWidget {
  final List<String> categories;
  final Future<Map<String, Map<String, int>>> Function(List<String>)
      computeStatsCallback;

  const _CategoryBarChartSection({
    super.key, // Ensure key is passed to super
    required this.categories,
    required this.computeStatsCallback,
  });

  @override
  State<_CategoryBarChartSection> createState() =>
      _CategoryBarChartSectionState();
}

class _CategoryBarChartSectionState extends State<_CategoryBarChartSection> {
  late Future<Map<String, Map<String, int>>> _statsFuture;

  @override
  void initState() {
    super.initState();
    // This will re-run when the widget is rebuilt with a new key
    _statsFuture = widget.computeStatsCallback(widget.categories);
  }

  // OPTIONAL: If the widget is updated with a new callback/categories,
  // you might want to re-run the future. Since the key handles it here,
  // didUpdateWidget is less critical but good for completeness if key wasn't used.
  @override
  void didUpdateWidget(covariant _CategoryBarChartSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.categories != oldWidget.categories ||
        widget.computeStatsCallback != oldWidget.computeStatsCallback) {
      _statsFuture = widget.computeStatsCallback(widget.categories);
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Map<String, Map<String, int>>>(
      future: _statsFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const SizedBox(
              height: 220, child: Center(child: CircularProgressIndicator()));
        }
        if (snapshot.hasError) {
          return Text('Error loading chart data: ${snapshot.error}');
        }
        if (!snapshot.hasData) {
          return const Text('No chart data available.');
        }

        final stats = snapshot.data!;

        final categories = widget.categories;
        final viewsList = categories
            .map((c) =>
                stats.containsKey(c) ? stats[c]!['views']!.toDouble() : 0.0)
            .toList();
        final postsList = categories
            .map((c) =>
                stats.containsKey(c) ? stats[c]!['posts']!.toDouble() : 0.0)
            .toList();

        final rawMax = <double>[...viewsList, ...postsList]
            .fold<double>(0.0, (prev, el) => el > prev ? el : prev);
        final maxY = (rawMax <= 5) ? 5.0 : (rawMax * 1.2);

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              height: 320,
              child: BarChart(
                BarChartData(
                  alignment: BarChartAlignment.spaceAround,
                  maxY: maxY,
                  groupsSpace: 24,
                  barTouchData: BarTouchData(
                    enabled: true,
                    touchTooltipData: BarTouchTooltipData(
                      getTooltipItem: (group, groupIndex, rod, rodIndex) {
                        final category = categories[group.x.toInt()];
                        final label = rodIndex == 0 ? 'Views' : 'Posts';
                        final value = rod.toY;
                        return BarTooltipItem(
                          '$category\n$label: ${NumberFormat.compact().format(value)}',
                          const TextStyle(color: Colors.white),
                        );
                      },
                    ),
                  ),
                  titlesData: FlTitlesData(
                    leftTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        getTitlesWidget: (value, meta) {
                          if (value % (maxY / 4) == 0) {
                            return Text(NumberFormat.compact().format(value));
                          }
                          return const SizedBox();
                        },
                      ),
                    ),
                    bottomTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 60,
                        getTitlesWidget: (value, meta) {
                          final idx = value.toInt();
                          if (idx < 0 || idx >= categories.length) {
                            return const SizedBox();
                          }
                          final label = categories[idx];
                          final words = label.split(' ');
                          final mid = (words.length / 2).ceil();
                          final line1 = words.sublist(0, mid).join(' ');
                          final line2 = words.sublist(mid).join(' ');

                          return SizedBox(
                            width: 80,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  line1,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(fontSize: 10),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                if (line2.isNotEmpty)
                                  Text(
                                    line2,
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(fontSize: 10),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                    topTitles:
                        AxisTitles(sideTitles: SideTitles(showTitles: false)),
                    rightTitles:
                        AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  ),
                  gridData: FlGridData(show: true),
                  borderData: FlBorderData(show: false),
                  barGroups: List.generate(categories.length, (i) {
                    return BarChartGroupData(
                      x: i,
                      barsSpace: 6,
                      barRods: [
                        BarChartRodData(
                          toY: viewsList[i],
                          width: 18,
                          borderRadius: BorderRadius.circular(4),
                          rodStackItems: [],
                          color: Colors.blue.shade700,
                        ),
                        BarChartRodData(
                          toY: postsList[i],
                          width: 18,
                          borderRadius: BorderRadius.circular(4),
                          rodStackItems: [],
                          color: Colors.orange.shade700,
                        ),
                      ],
                    );
                  }),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Row(
                  children: [
                    Container(
                        width: 14, height: 14, color: Colors.blue.shade700),
                    const SizedBox(width: 6),
                    const Text('Views',
                        style: TextStyle(fontWeight: FontWeight.bold)),
                  ],
                ),
                const SizedBox(width: 24),
                Row(
                  children: [
                    Container(
                        width: 14, height: 14, color: Colors.orange.shade700),
                    const SizedBox(width: 6),
                    const Text('Posts',
                        style: TextStyle(fontWeight: FontWeight.bold)),
                  ],
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}
