import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:pateros_tourist_app/screens/admin_contact_page.dart';
import 'admin_dashboard_page.dart';
import 'admin_spot_management_page.dart';
import 'admin_user_management_page.dart';
import 'admin_content_management_page.dart';

class AdminHomePage extends StatefulWidget {
  const AdminHomePage({super.key});

  @override
  State<AdminHomePage> createState() => _AdminHomePageState();
}

class _AdminHomePageState extends State<AdminHomePage> {
  int _selectedIndex = 0;
  String _adminName = 'Admin';
  bool _isDesktop = false; // Flag for layout switching

  final List<Map<String, dynamic>> _adminMenuItems = [
    {
      'title': 'Dashboard',
      'icon': Icons.dashboard,
      'page': const AdminDashboardPage()
    },
    {
      'title': 'Tourist Spots',
      'icon': Icons.location_city,
      'page': const AdminSpotManagementPage()
    },
    {
      'title': 'User Management',
      'icon': Icons.people,
      'page': const AdminUserManagementPage()
    },
    {
      'title': 'Content Review',
      'icon': Icons.rate_review,
      'page': const AdminContentManagementPage()
    },
    {
      'title': 'Contact Support',
      'icon': Icons.chat,
      'page': const AdminChatPage()
    },
  ];

  @override
  void initState() {
    super.initState();
    _loadAdminName();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Use a breakpoint to switch between mobile/desktop view
    _isDesktop = MediaQuery.of(context).size.width > 900;
  }

  // Helper to get the admin's name from Firestore for the greeting
  Future<void> _loadAdminName() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    try {
      final userDoc = await FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .get();
      if (userDoc.exists) {
        final name = userDoc.data()?['firstName'] as String? ?? 'Admin';
        setState(() {
          _adminName = name;
        });
      }
    } catch (e) {
      debugPrint('Error loading admin name: $e');
    }
  }

  void _onItemTapped(int index) {
    setState(() {
      _selectedIndex = index;
    });
    // Close the drawer if on mobile/tablet
    if (!_isDesktop) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _logout() async {
    await FirebaseAuth.instance.signOut();
    if (mounted) {
      // Navigate back to the login page and remove all previous routes
      Navigator.of(context).pushNamedAndRemoveUntil('/', (route) => false);
    }
  }

  Widget _buildDrawer(BuildContext context) {
    return Drawer(
      child: Column(
        children: [
          // Header for the drawer/sidebar
          Container(
            height: 120,
            width: double.infinity,
            padding: const EdgeInsets.all(20),
            alignment: Alignment.centerLeft,
            color: Theme.of(context).primaryColor,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.start,
              children: [
                // LOGO: Added the logo here (Now full color)
                Image.asset(
                  'assets/icon/pateros_logo_nobg.png',
                  height: 50, // Adjusted height for aesthetics
                  // REMOVED: color: Colors.white to show the logo in full color
                ),
                const SizedBox(width: 12),
                const Text(
                  'Admin Panel',
                  style: TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView.builder(
              padding: EdgeInsets.zero,
              itemCount: _adminMenuItems.length,
              itemBuilder: (context, index) {
                final item = _adminMenuItems[index];
                return ListTile(
                  leading: Icon(item['icon']),
                  title: Text(item['title']),
                  selected: _selectedIndex == index,
                  onTap: () => _onItemTapped(index),
                );
              },
            ),
          ),
          // Logout button at the bottom
          Padding(
            padding: const EdgeInsets.all(16.0),
            child: ListTile(
              leading: const Icon(Icons.logout, color: Colors.red),
              title: const Text('Logout',
                  style: TextStyle(
                      color: Colors.red, fontWeight: FontWeight.bold)),
              onTap: _logout,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Desktop Layout (Persistent Sidebar)
    if (_isDesktop) {
      return Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: false,
          toolbarHeight: 80,
          title: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Text(
                _adminMenuItems[_selectedIndex]['title'],
                style:
                    const TextStyle(fontWeight: FontWeight.bold, fontSize: 22),
              ),
              const SizedBox(height: 4),
              Text(
                'Admin: $_adminName',
                style: const TextStyle(fontSize: 14, color: Colors.white70),
              ),
            ],
          ),
          centerTitle: true,
          actions: [
            IconButton(
              icon: const Icon(Icons.logout),
              onPressed: _logout,
            ),
            const SizedBox(width: 8),
          ],
        ),
        body: Row(
          children: [
            SizedBox(
              width: 300,
              child: _buildDrawer(context),
            ),
            const VerticalDivider(width: 1),
            Expanded(
              child: _adminMenuItems[_selectedIndex]['page'],
            ),
          ],
        ),
      );
    }

    // Mobile/Tablet Layout (Standard Drawer)
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 80,
        title: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Text(
              _adminMenuItems[_selectedIndex]['title'],
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 22),
            ),
            const SizedBox(height: 4),
            Text(
              'Admin: $_adminName',
              style: const TextStyle(fontSize: 14, color: Colors.white70),
            ),
          ],
        ),
        centerTitle: true,
        actions: [
          IconButton(
            icon: const Icon(Icons.logout),
            onPressed: _logout,
          ),
          const SizedBox(width: 8),
        ],
      ),
      drawer: _buildDrawer(context), // The navigation menu
      body: _adminMenuItems[_selectedIndex]
          ['page'], // The selected page content
    );
  }
}
