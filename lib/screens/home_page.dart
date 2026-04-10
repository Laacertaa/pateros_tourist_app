import 'dart:math';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:carousel_slider/carousel_slider.dart';
import 'package:firebase_storage/firebase_storage.dart';

import 'package:pateros_tourist_app/screens/notification_page.dart';
import 'package:pateros_tourist_app/screens/profile_page.dart';
import 'package:pateros_tourist_app/screens/timeline_page.dart';
import 'package:pateros_tourist_app/screens/tourist_map_page.dart';
import 'spot_detail_page.dart';
import 'create_post_page.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int _selectedIndex = 0; // active tab index
  String _firstName = 'Traveler';
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  List<String> _slideshowImages = [];
  List<Map<String, dynamic>> _allSpots = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadUserData();
    _loadSpotsFromFirestore();
  }

  Future<void> _loadSpotsFromFirestore() async {
    try {
      final snapshot = await _firestore.collection('spots').get();
      final spots = snapshot.docs.map((doc) {
        final data = doc.data();
        data['id'] = doc.id;
        return data;
      }).toList();

      if (mounted) {
        setState(() => _allSpots = spots.cast<Map<String, dynamic>>());
      }

      await _generateSlideshowImagesParallel();

      if (mounted) setState(() => _isLoading = false);
    } catch (e) {
      debugPrint('Error loading spots from Firestore: $e');
      if (mounted) {
        setState(() => _isLoading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to load spots: $e')),
        );
      }
    }
  }

  Future<String> _getImageUrl(String storagePath) async {
    try {
      return await FirebaseStorage.instance.ref(storagePath).getDownloadURL();
    } catch (e) {
      debugPrint("Error loading image: $e");
      return '';
    }
  }

  // Load slideshow images in parallel for faster rendering
  Future<void> _generateSlideshowImagesParallel() async {
    final random = Random();
    final shuffled = List<Map<String, dynamic>>.from(_allSpots)
      ..shuffle(random);
    final selectedSpots = shuffled.take(5).toList();

    final futures = selectedSpots.map((spot) async {
      final path = (spot['image'] as String?) ?? '';
      if (path.isEmpty) return '';
      return await _getImageUrl(path);
    });

    final urls =
        (await Future.wait(futures)).where((url) => url.isNotEmpty).toList();

    if (mounted) setState(() => _slideshowImages = urls);
  }

  Future<void> _incrementViewCount(String spotId) async {
    try {
      await _firestore
          .collection('spots')
          .doc(spotId)
          .set({'viewCount': FieldValue.increment(1)}, SetOptions(merge: true));
    } catch (e) {
      debugPrint("Error incrementing view count for spot $spotId: $e");
    }
  }

  Future<void> _loadUserData() async {
    final user = _auth.currentUser;
    if (user == null) return;
    try {
      final userDoc = await _firestore.collection('users').doc(user.uid).get();
      if (userDoc.exists) {
        final name = userDoc.data()?['firstName'] as String? ?? 'Traveler';
        if (mounted) setState(() => _firstName = name);
      }
    } catch (e) {
      debugPrint('Error loading user data: $e');
    }
  }

  void _onItemTapped(int index) {
    if (_selectedIndex == index) return;
    setState(() => _selectedIndex = index);

    switch (index) {
      case 1:
        _navigateTo(const TouristMapPage());
        break;
      case 2:
        _navigateTo(const TimelinePage());
        break;
      case 3:
        _navigateTo(const ProfilePage());
        break;
    }
  }

  void _navigateTo(Widget page) {
    Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => page));
  }

  @override
  Widget build(BuildContext context) {
    final spotsByCategory = <String, List<Map<String, dynamic>>>{};
    for (var spot in _allSpots) {
      final category = (spot['category'] as String?) ?? 'Other';
      spotsByCategory.putIfAbsent(category, () => []);
      spotsByCategory[category]!.add(spot);
    }

    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        title: const Text('Pateros Travel Guide'),
        actions: [
          if (_auth.currentUser != null)
            StreamBuilder<QuerySnapshot>(
              stream: _firestore
                  .collection('users')
                  .doc(_auth.currentUser!.uid)
                  .collection('notifications')
                  .where('isRead', isEqualTo: false)
                  .snapshots(),
              builder: (context, snapshot) {
                final unreadCount = snapshot.data?.docs.length ?? 0;
                return Padding(
                  padding: const EdgeInsets.only(right: 10),
                  child: Badge(
                    isLabelVisible: unreadCount > 0,
                    alignment: Alignment.topRight,
                    offset: const Offset(-4, 4),
                    label: Text(unreadCount.toString(),
                        style:
                            const TextStyle(color: Colors.white, fontSize: 10)),
                    child: IconButton(
                      icon: const Icon(Icons.notifications),
                      onPressed: () {
                        Navigator.push(
                            context,
                            MaterialPageRoute(
                                builder: (_) => const NotificationPage()));
                      },
                    ),
                  ),
                );
              },
            ),
        ],
      ),
      floatingActionButton: Transform.translate(
        offset: const Offset(0, 10),
        child: FloatingActionButton(
          onPressed: () {
            if (_allSpots.isNotEmpty) {
              Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => CreatePostPage(spot: _allSpots.first)));
            } else {
              ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('No tourist spots available.')));
            }
          },
          elevation: 2.0,
          backgroundColor: Theme.of(context).primaryColor,
          child: const Icon(Icons.add, color: Colors.white),
        ),
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerDocked,
      bottomNavigationBar: _buildBottomNavigationBar(),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Hi $_firstName!',
                          style: const TextStyle(
                              fontSize: 28, fontWeight: FontWeight.bold)),
                      Text('Where do you want to go today?',
                          style:
                              TextStyle(fontSize: 18, color: Colors.grey[600])),
                    ],
                  ),
                ),
                if (_slideshowImages.isNotEmpty)
                  CarouselSlider(
                    options: CarouselOptions(
                        height: 200, autoPlay: true, enlargeCenterPage: true),
                    items: _slideshowImages.map((imgUrl) {
                      return ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: Image.network(
                          imgUrl,
                          fit: BoxFit.cover,
                          width: double.infinity,
                          errorBuilder: (context, error, stackTrace) =>
                              Container(
                            color: Colors.grey[300],
                            child: const Center(
                              child: Icon(Icons.image_not_supported,
                                  size: 50, color: Colors.grey),
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                const SizedBox(height: 12),
                Expanded(
                  child: ListView(
                    children: spotsByCategory.entries.map((entry) {
                      return Theme(
                        data: Theme.of(context)
                            .copyWith(dividerColor: Colors.transparent),
                        child: ExpansionTile(
                          key: PageStorageKey(entry.key),
                          initiallyExpanded: true,
                          title: Text(
                            entry.key,
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.bold,
                              color: Theme.of(context).primaryColor,
                            ),
                          ),
                          shape: const Border(),
                          collapsedShape: const Border(),
                          children: [
                            GridView.builder(
                              key: PageStorageKey('${entry.key}_grid'),
                              shrinkWrap: true,
                              physics: const NeverScrollableScrollPhysics(),
                              padding: const EdgeInsets.all(12),
                              gridDelegate:
                                  const SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: 2,
                                crossAxisSpacing: 12,
                                mainAxisSpacing: 12,
                                childAspectRatio: 1.0,
                              ),
                              itemCount: entry.value.length,
                              itemBuilder: (context, i) {
                                final spot = entry.value[i];
                                return SpotCard(
                                  spot: spot,
                                  onView: (spotId) =>
                                      _incrementViewCount(spotId),
                                );
                              },
                            ),
                          ],
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ],
            ),
    );
  }

  BottomAppBar _buildBottomNavigationBar() {
    return BottomAppBar(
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
            Text(label,
                style: TextStyle(
                    fontSize: 12,
                    color:
                        isActive ? Theme.of(context).primaryColor : Colors.grey,
                    fontWeight:
                        isActive ? FontWeight.bold : FontWeight.normal)),
          ],
        ),
      ),
    );
  }
}

class SpotCard extends StatelessWidget {
  final Map<String, dynamic> spot;
  final Function(String spotId)? onView;

  const SpotCard({super.key, required this.spot, this.onView});

  Future<String> _loadImage(String path) async {
    try {
      return await FirebaseStorage.instance.ref(path).getDownloadURL();
    } catch (e) {
      return '';
    }
  }

  @override
  Widget build(BuildContext context) {
    final String imagePath = (spot['image'] as String?) ?? '';
    final String spotName = (spot['name'] as String?) ?? 'Unknown Spot';
    final String spotId = (spot['id'] as String?) ?? '';

    return Card(
      clipBehavior: Clip.antiAlias,
      elevation: 4,
      child: InkWell(
        onTap: () {
          if (spotId.isNotEmpty) onView?.call(spotId);
          Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => SpotDetailPage(spot: spot)),
          );
        },
        child: FutureBuilder<String>(
          future: _loadImage(imagePath),
          builder: (context, snapshot) {
            final String? imageUrl = snapshot.data;
            return Stack(
              fit: StackFit.expand,
              children: [
                if (snapshot.connectionState == ConnectionState.waiting)
                  Container(
                    color: Colors.grey[300],
                    child: const Center(child: CircularProgressIndicator()),
                  )
                else if (imageUrl != null && imageUrl.isNotEmpty)
                  Image.network(
                    imageUrl,
                    fit: BoxFit.cover,
                    errorBuilder: (context, error, stackTrace) => Container(
                      color: Colors.grey[300],
                      child: const Center(
                        child: Icon(Icons.image_not_supported,
                            size: 50, color: Colors.grey),
                      ),
                    ),
                  )
                else
                  Container(
                    color: Colors.grey[300],
                    child: const Center(
                      child: Icon(Icons.image_not_supported,
                          size: 50, color: Colors.grey),
                    ),
                  ),
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Colors.transparent, const Color(0xB3000000)],
                        stops: const [0.6, 1.0],
                      ),
                    ),
                  ),
                ),
                Positioned(
                  bottom: 8,
                  left: 8,
                  right: 8,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        spotName,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 18,
                          shadows: [
                            Shadow(blurRadius: 3.0, color: Colors.black)
                          ],
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 4),
                      const Icon(Icons.touch_app,
                          color: Colors.white70, size: 16),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
