// ignore_for_file: deprecated_member_use

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:pateros_tourist_app/screens/admin_home_page.dart';
import 'firebase_options.dart';
import 'screens/home_page.dart';
import 'screens/login_page.dart';
import 'services/notification_service.dart';
import 'services/fcm_token_service.dart'; // ✅ NEW: import the FCM token service
import 'package:pateros_tourist_app/screens/post_detail_page.dart';

// Colors
const Color primaryTealDark = Color(0xFF004D40);
const Color secondaryTealMedium = Color(0xFF00897B);
const Color accentOrange = Color(0xFFFFB300);
const Color lightBackgroundSurface = Color(0xFFE0F2F1);

// Global navigator key for NotificationService
final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

// Background message handler (runs when app is in background/terminated)
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );
  debugPrint("Handling background message: ${message.messageId}");
  await NotificationService().handleRemoteMessage(message);
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );

  // 🔹 App Check activation
  if (kDebugMode) {
    await FirebaseAppCheck.instance
        .activate(androidProvider: AndroidProvider.debug);
  } else if (kReleaseMode) {
    await FirebaseAppCheck.instance
        .activate(androidProvider: AndroidProvider.playIntegrity);
  } else {
    await FirebaseAppCheck.instance
        .activate(androidProvider: AndroidProvider.debug);
  }

  // 🔹 Request permission for notifications
  final messaging = FirebaseMessaging.instance;
  NotificationSettings settings = await messaging.requestPermission(
    alert: true,
    badge: true,
    sound: true,
  );
  debugPrint("Notification permission: ${settings.authorizationStatus}");

  // 🔹 Background handler
  FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);

  // 🔹 Foreground message listener
  FirebaseMessaging.onMessage.listen((RemoteMessage message) {
    debugPrint("Foreground message received: ${message.notification?.title}");
    NotificationService().handleRemoteMessage(message);
  });

  // 🔹 Handle notification taps
  await NotificationService().setupInteractedMessages();

  // 🔹 Initialize overlay notification system
  NotificationService().init(navigatorKey: navigatorKey);

  // ✅ NEW: Save and refresh FCM token
  await FcmTokenService.saveUserFcmToken();
  FcmTokenService.listenForTokenRefresh();

  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Pateros Travel Guide',
      debugShowCheckedModeBanner: false,
      navigatorKey: navigatorKey, // for overlay + navigation from notifications
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: primaryTealDark,
          primary: primaryTealDark,
          onPrimary: Colors.white,
          secondary: secondaryTealMedium,
          onSecondary: Colors.white,
          tertiary: accentOrange,
          surface: lightBackgroundSurface,
        ),
        scaffoldBackgroundColor: lightBackgroundSurface,
        appBarTheme: const AppBarTheme(
          backgroundColor: primaryTealDark,
          foregroundColor: Colors.white,
          elevation: 4,
          centerTitle: true,
          titleTextStyle: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.bold,
            color: Colors.white,
          ),
        ),
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
            backgroundColor: secondaryTealMedium,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 24),
            textStyle: const TextStyle(fontSize: 16),
          ),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: Colors.white,
          contentPadding:
              const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide.none,
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: accentOrange, width: 2),
          ),
          hintStyle: TextStyle(color: Colors.grey[600]),
        ),
        cardTheme: CardThemeData(
          color: Colors.white,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          elevation: 4,
          margin: const EdgeInsets.symmetric(vertical: 8, horizontal: 0),
        ),
        snackBarTheme: SnackBarThemeData(
          behavior: SnackBarBehavior.floating,
          backgroundColor: primaryTealDark,
          contentTextStyle: const TextStyle(color: Colors.white),
        ),
        textTheme: const TextTheme(
          bodyMedium: TextStyle(fontSize: 16, color: Colors.black87),
          bodyLarge: TextStyle(fontSize: 18, color: Colors.black87),
        ),
        useMaterial3: true,
      ),
      home: LoginPage(),
      routes: {
        '/home': (_) => const HomePage(),
        '/admin_home': (_) => const AdminHomePage(),
        '/post_detail': (context) {
          final args = ModalRoute.of(context)!.settings.arguments
              as Map<String, dynamic>;
          return PostDetailPage(
            postId: args['postId'],
            isFromNotification: args['isFromNotification'] ?? false,
          );
        },
      },
    );
  }
}
