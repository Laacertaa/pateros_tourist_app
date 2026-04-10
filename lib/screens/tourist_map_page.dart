import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'timeline_page.dart';
import 'profile_page.dart';
import 'spot_detail_page.dart';
import 'create_post_page.dart';
import 'home_page.dart';

class TouristMapPage extends StatefulWidget {
  const TouristMapPage({super.key});

  @override
  State<TouristMapPage> createState() => _TouristMapPageState();
}

class _TouristMapPageState extends State<TouristMapPage> {
  static const CameraPosition _kPaterosCenter = CameraPosition(
    target: LatLng(14.5450, 121.0680),
    zoom: 15.0,
  );

  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final Set<Marker> _markers = {};
  List<Map<String, dynamic>> _spots = [];
  int _selectedIndex = 1; // Map is the second tab

  @override
  void initState() {
    super.initState();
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

      setState(() {
        _spots = spots.cast<Map<String, dynamic>>();
      });

      _loadSpotsAsMarkers();
    } catch (e) {
      debugPrint('Error loading spots from Firestore: $e');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to load spots: $e')),
      );
    }
  }

  void _loadSpotsAsMarkers() {
    _markers.clear();
    for (var spot in _spots) {
      final marker = Marker(
        markerId: MarkerId(spot['id'] as String),
        position: LatLng(spot['lat'] as double, spot['lng'] as double),
        onTap: () => _showSpotDetails(context, spot),
        infoWindow: InfoWindow(
          title: spot['name'] as String,
          snippet: 'Tap for details...',
        ),
      );
      _markers.add(marker);
    }
    setState(() {});
  }

  void _showSpotDetails(BuildContext context, Map<String, dynamic> spot) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) {
        return Container(
          padding: const EdgeInsets.all(16.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                spot['name'] as String,
                style:
                    const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              Text(
                spot['desc'] as String,
                style: const TextStyle(fontSize: 16, color: Colors.grey),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  icon: const Icon(Icons.arrow_forward),
                  label: const Text('View Full Details'),
                  onPressed: () {
                    Navigator.pop(sheetContext);
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => SpotDetailPage(spot: spot),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  void _onItemTapped(int index) {
    if (_selectedIndex == index) return;

    switch (index) {
      case 0:
        Navigator.pushReplacement(
            context, MaterialPageRoute(builder: (_) => const HomePage()));
        break;
      case 1:
        // Already Map, do nothing
        break;
      case 2:
        Navigator.pushReplacement(
            context, MaterialPageRoute(builder: (_) => const TimelinePage()));
        break;
      case 3:
        Navigator.pushReplacement(
            context, MaterialPageRoute(builder: (_) => const ProfilePage()));
        break;
    }
    setState(() => _selectedIndex = index);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Tourist Map'),
        backgroundColor: Theme.of(context).primaryColor,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _loadSpotsFromFirestore,
            tooltip: 'Refresh spots',
          ),
        ],
      ),
      body: GoogleMap(
        mapType: MapType.normal,
        initialCameraPosition: _kPaterosCenter,
        markers: _markers,
        onMapCreated: (GoogleMapController controller) {},
      ),
      // --- FAB like HomePage ---
      floatingActionButton: Transform.translate(
        offset: const Offset(0, 10),
        child: FloatingActionButton(
          onPressed: () {
            if (_spots.isNotEmpty) {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => CreatePostPage(spot: _spots.first),
                ),
              );
            } else {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('No tourist spots available to create a post.'),
                ),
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
