import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:http/http.dart' as http;

class NotificationService with WidgetsBindingObserver {
  static final NotificationService _instance = NotificationService._internal();
  factory NotificationService() => _instance;
  NotificationService._internal();

  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final AudioPlayer _player = AudioPlayer();
  GlobalKey<NavigatorState>? navigatorKey;
  AppLifecycleState _appState = AppLifecycleState.resumed;

  final Set<String> _displayedNotifications = {};
  final List<_NotificationEntry> _activeOverlays = [];
  bool _initialized = false;
  bool _systemReady = false;
  final int _maxNotifications = 3;

  final FlutterLocalNotificationsPlugin _flutterLocalNotificationsPlugin =
      FlutterLocalNotificationsPlugin();

  /// 🔹 Initialize notification system
  Future<void> init({required GlobalKey<NavigatorState> navigatorKey}) async {
    if (_initialized) return;
    _initialized = true;

    this.navigatorKey = navigatorKey;
    WidgetsBinding.instance.addObserver(this);

    await _initializeSystemNotifications();
    _listenToFirestoreNotifications();
  }

  /// 🔹 Create Android channel and local notification handler
  Future<void> _initializeSystemNotifications() async {
    const androidSettings =
        AndroidInitializationSettings('@mipmap/ic_launcher');
    const initSettings = InitializationSettings(android: androidSettings);

    await _flutterLocalNotificationsPlugin.initialize(
      initSettings,
      onDidReceiveNotificationResponse: (details) {
        final postId = details.payload;
        if (postId != null && navigatorKey?.currentState != null) {
          navigatorKey!.currentState!.pushNamed(
            '/post_detail',
            arguments: {'postId': postId, 'isFromNotification': true},
          );
        }
      },
    );

    final androidPlugin =
        _flutterLocalNotificationsPlugin.resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();

    try {
      final existingChannels = await androidPlugin?.getNotificationChannels();
      if (existingChannels != null) {
        for (final ch in existingChannels) {
          if (ch.id == 'pateros_channel') {
            await androidPlugin?.deleteNotificationChannel('pateros_channel');
          }
        }
      }
    } catch (_) {}

    const AndroidNotificationChannel channel = AndroidNotificationChannel(
      'pateros_channel',
      'Pateros Notifications',
      description: 'Tourist Guide Alerts and Updates',
      importance: Importance.high,
      playSound: true,
      sound: RawResourceAndroidNotificationSound('quack'),
    );

    await androidPlugin?.createNotificationChannel(channel);

    _systemReady = true;
  }

  /// 🔹 Listen for Firestore changes
  void _listenToFirestoreNotifications() {
    final currentUser = FirebaseAuth.instance.currentUser;
    if (currentUser == null) return;

    _firestore
        .collection('users')
        .doc(currentUser.uid)
        .collection('notifications')
        .orderBy('createdAt', descending: true)
        .snapshots()
        .listen((snapshot) {
      if (_displayedNotifications.isEmpty) {
        for (var doc in snapshot.docs) {
          _displayedNotifications.add(doc.id);
        }
        return;
      }

      for (var change in snapshot.docChanges) {
        if (change.type == DocumentChangeType.added &&
            !_displayedNotifications.contains(change.doc.id)) {
          _displayedNotifications.add(change.doc.id);
          _handleNotification(change.doc.data()!);
        }
      }
    });
  }

  /// 🔹 Create a new Firestore notification
  Future<void> createNotification({
    required String toUserId,
    required String fromUserId,
    required String type, // like, comment, reply, reply_on_post
    required String postId,
    String? commentId,
    String? text,
    String? spotId,
    Timestamp? createdAt,
  }) async {
    try {
      if (toUserId == fromUserId) return;

      final notifRef = _firestore
          .collection('users')
          .doc(toUserId)
          .collection('notifications');

      if (type == 'like') {
        final existingLikes = await notifRef
            .where('type', isEqualTo: 'like')
            .where('fromUserId', isEqualTo: fromUserId)
            .where('postId', isEqualTo: postId)
            .get();
        for (var doc in existingLikes.docs) {
          await doc.reference.delete();
        }
      }

      await notifRef.add({
        'fromUserId': fromUserId,
        'type': type,
        'postId': postId,
        'commentId': commentId,
        'text': text ?? '',
        'spotId': spotId ?? '',
        'createdAt': createdAt ?? Timestamp.now(),
        'isRead': false,
      });
    } catch (_) {}
  }

  /// 🔹 Handle new notification
  Future<void> _handleNotification(Map<String, dynamic> data) async {
    final isInForeground = _appState == AppLifecycleState.resumed ||
        _appState == AppLifecycleState.inactive;

    if (isInForeground) {
      _showOverlayNotification(data);
    } else {
      _showSystemNotification(data);
    }
  }

  /// 🔹 Foreground overlay notification
  Future<void> _showOverlayNotification(Map<String, dynamic> data) async {
    try {
      await _player.play(AssetSource('sounds/quack.mp3'));
    } catch (_) {}

    String message = 'You have a new notification';
    String avatarUrl = '';

    try {
      final type = data['type'] ?? 'notification';
      final fromUserId = data['fromUserId'] as String?;
      String username = 'Someone';

      if (fromUserId != null) {
        final userDoc =
            await _firestore.collection('users').doc(fromUserId).get();
        username = userDoc.data()?['username'] ?? 'Someone';
        avatarUrl = userDoc.data()?['avatar'] ?? '';
      }

      switch (type) {
        case 'like':
          message = '@$username liked your post';
          break;
        case 'comment':
          message = '@$username commented on your post';
          break;
        case 'reply':
          message = '@$username replied to your comment';
          break;
        case 'reply_on_post':
          message = '@$username replied to a comment on your post';
          break;
        default:
          message = 'You have a notification from @$username';
      }
    } catch (_) {}

    WidgetsBinding.instance.addPostFrameCallback((_) {
      final overlay = navigatorKey?.currentState?.overlay;
      if (overlay == null) return;

      late OverlayEntry entry;
      entry = OverlayEntry(
        builder: (context) {
          final index = _activeOverlays.indexWhere((e) => e.entry == entry);
          final topOffset = 16.0 + index * 70.0;
          return Positioned(
            top: topOffset,
            left: 16,
            right: 16,
            child: GestureDetector(
              onTap: () {
                entry.remove();
                _activeOverlays.removeWhere((e) => e.entry == entry);
                _repositionOverlays();

                final postId = data['postId'] as String?;
                if (postId != null) {
                  navigatorKey!.currentState!.pushNamed(
                    '/post_detail',
                    arguments: {'postId': postId, 'isFromNotification': true},
                  );
                }
              },
              child: _AnimatedDismissibleNotification(
                message: message,
                avatarUrl: avatarUrl,
                onDismiss: () {
                  entry.remove();
                  _activeOverlays.removeWhere((e) => e.entry == entry);
                  _repositionOverlays();
                },
              ),
            ),
          );
        },
      );

      if (_activeOverlays.length >= _maxNotifications) {
        _activeOverlays.first.entry.remove();
        _activeOverlays.removeAt(0);
      }

      overlay.insert(entry);
      _activeOverlays.add(_NotificationEntry(entry: entry));

      Future.delayed(const Duration(seconds: 3), () {
        if (_activeOverlays.any((e) => e.entry == entry)) {
          entry.remove();
          _activeOverlays.removeWhere((e) => e.entry == entry);
          _repositionOverlays();
        }
      });
    });
  }

  /// 🔹 Background/system tray notification
  Future<void> _showSystemNotification(Map<String, dynamic> data) async {
    if (!_systemReady) return;

    String title = "Pateros App";
    String body = "You have a new notification";
    String? avatarUrl;

    try {
      final type = data['type'] ?? 'notification';
      final fromUserId = data['fromUserId'] as String?;
      String username = 'Someone';

      if (fromUserId != null) {
        final userDoc =
            await _firestore.collection('users').doc(fromUserId).get();
        username = userDoc.data()?['username'] ?? 'Someone';
        avatarUrl = userDoc.data()?['avatar'];
      }

      switch (type) {
        case 'like':
          body = '@$username liked your post';
          break;
        case 'comment':
          body = '@$username commented on your post';
          break;
        case 'reply':
          body = '@$username replied to your comment';
          break;
        case 'reply_on_post':
          body = '@$username replied to a comment on your post';
          break;
        default:
          body = 'You have a notification from @$username';
      }
    } catch (_) {}

    BigPictureStyleInformation? bigPictureStyle;

    try {
      Uint8List? imageBytes;

      if (avatarUrl != null && avatarUrl.isNotEmpty) {
        final response = await http.get(Uri.parse(avatarUrl));
        if (response.statusCode == 200) {
          imageBytes = response.bodyBytes;
        }
      }

      if (imageBytes == null) {
        final byteData = await DefaultAssetBundle.of(
          navigatorKey!.currentContext!,
        ).load("assets/icon/pateros_default_profile.png");
        imageBytes = byteData.buffer.asUint8List();
      }

      final bitmap = ByteArrayAndroidBitmap(imageBytes);
      bigPictureStyle = BigPictureStyleInformation(bitmap);
    } catch (_) {}

    final androidDetails = AndroidNotificationDetails(
      'pateros_channel',
      'Pateros Notifications',
      channelDescription: 'App notifications',
      importance: Importance.high,
      priority: Priority.high,
      playSound: true,
      sound: RawResourceAndroidNotificationSound('quack'),
      styleInformation: bigPictureStyle,
    );

    final details = NotificationDetails(android: androidDetails);

    await _flutterLocalNotificationsPlugin.show(
      DateTime.now().millisecondsSinceEpoch ~/ 1000,
      title,
      body,
      details,
      payload: data['postId'],
    );
  }

  Future<void> setupInteractedMessages() async {
    final initialMessage = await FirebaseMessaging.instance.getInitialMessage();
    if (initialMessage != null) {
      await handleRemoteMessage(initialMessage);
    }

    FirebaseMessaging.onMessageOpenedApp.listen((message) async {
      await handleRemoteMessage(message);
    });
  }

  Future<void> handleRemoteMessage(RemoteMessage message) async {
    final postId = message.data['postId'];
    if (postId != null) {
      navigatorKey?.currentState?.pushNamed(
        '/post_detail',
        arguments: {'postId': postId, 'isFromNotification': true},
      );
    } else {
      navigatorKey?.currentState?.pushNamed('/home');
    }
  }

  void _repositionOverlays() {
    for (final e in _activeOverlays) {
      e.entry.markNeedsBuild();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _appState = state;
  }

  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _player.dispose();
  }
}

class _NotificationEntry {
  final OverlayEntry entry;
  _NotificationEntry({required this.entry});
}

class _AnimatedDismissibleNotification extends StatefulWidget {
  final String message;
  final String avatarUrl;
  final VoidCallback onDismiss;

  const _AnimatedDismissibleNotification({
    required this.message,
    required this.avatarUrl,
    required this.onDismiss,
  });

  @override
  State<_AnimatedDismissibleNotification> createState() =>
      _AnimatedDismissibleNotificationState();
}

class _AnimatedDismissibleNotificationState
    extends State<_AnimatedDismissibleNotification>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<Offset> _offset;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 300));
    _offset = Tween(begin: const Offset(0, -1), end: Offset.zero)
        .animate(CurvedAnimation(parent: _controller, curve: Curves.easeOut));
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SlideTransition(
      position: _offset,
      child: Dismissible(
        key: UniqueKey(),
        direction: DismissDirection.horizontal,
        onDismissed: (_) => widget.onDismiss(),
        child: Material(
          color: Colors.transparent,
          child: Card(
            color: Colors.grey[900],
            elevation: 6,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            child: Padding(
              padding: const EdgeInsets.all(12.0),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 20,
                    backgroundImage: widget.avatarUrl.isNotEmpty
                        ? NetworkImage(widget.avatarUrl)
                        : null,
                    child: widget.avatarUrl.isEmpty
                        ? const Icon(Icons.person, color: Colors.white)
                        : null,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(widget.message,
                        style: const TextStyle(color: Colors.white)),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
