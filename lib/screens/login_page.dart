import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'register_page.dart';
import 'forgot_password_page.dart';
import 'verify_email_page.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> with TickerProviderStateMixin {
  // --- Splash Animation State ---
  late final AnimationController _splashController;
  double _dragOffset = 0.0;
  bool _isDismissed = false;

  // --- Logo Animation State ---
  late final AnimationController _logoAnimationController;
  late final List<Animation<double>> _logoAnimations;
  final int _logoCount = 5;
  final List<int> _logoSequence = [0, 4, 1, 3, 2];

  // --- Duck Logo Animation State ---
  late final AnimationController _duckAnimationController;
  late final Animation<double> _duckFadeAnimation;

  // --- Auth State ---
  final _emailCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  bool _loading = false;
  bool _rememberMe = false;
  bool _checkingSession = true;

  // --- Password Visibility ---
  bool _obscurePassword = true;

  @override
  void initState() {
    super.initState();
    // Splash/Swipe Animation Controller
    _splashController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
    );

    // Logo Sequence Animation Controller
    _logoAnimationController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 4),
    );
    _logoAnimationController.repeat(reverse: true);

    _logoAnimations = List.generate(_logoCount, (index) {
      final int sequencePosition = _logoSequence.indexOf(index);
      const double stepDuration = 1.0 / 5.0; // 0.2
      final double start = sequencePosition * stepDuration;
      final double end = start + stepDuration;
      final double finalEnd = end > 1.0 ? 1.0 : end;

      return Tween<double>(begin: 0.0, end: 1.0).animate(
        CurvedAnimation(
          parent: _logoAnimationController,
          curve: Interval(start, finalEnd, curve: Curves.easeOut),
        ),
      );
    });

    // --- Duck Logo Animation Controller ---
    _duckAnimationController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2), // Adjust duration as desired
    );
    _duckFadeAnimation = Tween<double>(begin: 0.5, end: 1.0).animate(
      // Fades from 50% to 100% opacity
      CurvedAnimation(
        parent: _duckAnimationController,
        curve: Curves.easeInOut,
      ),
    );
    _duckAnimationController.repeat(
        reverse: true); // Make it repeat and alternate

    _checkSession();
  }

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passCtrl.dispose();
    _splashController.dispose();
    _logoAnimationController.dispose();
    _duckAnimationController.dispose(); // Dispose the new controller
    super.dispose();
  }

  // --- Remember Me Logic ---
  Future<void> _checkSession() async {
    final prefs = await SharedPreferences.getInstance();
    final remember = prefs.getBool('remember_me') ?? false;
    final user = FirebaseAuth.instance.currentUser;

    if (remember && user != null) {
      await user.reload();

      // Email is verified
      if (user.emailVerified) {
        if (!mounted) return;

        // Small delay for smoother transition
        await Future.delayed(const Duration(milliseconds: 500));
        if (!mounted) return;

        // Fetch Firestore user document
        final userDoc = await FirebaseFirestore.instance
            .collection('users')
            .doc(user.uid)
            .get();

        // Check for either role == 'admin' or isAdmin == true
        final isAdmin = userDoc.data()?['role'] == 'admin' ||
            userDoc.data()?['isAdmin'] == true;

        if (!mounted) return;

        // Redirect to correct home
        Navigator.pushReplacementNamed(
          context,
          isAdmin ? '/admin_home' : '/home',
        );
      }
      // Email NOT verified
      else {
        if (!mounted) return;
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(builder: (_) => const VerifyEmailPage()),
        );
      }
    }
    // No remembered session
    else {
      if (!remember && user != null) {
        await FirebaseAuth.instance.signOut();
      }
      setState(() {
        _checkingSession = false;
      });
    }
  }

  Future<void> _toggleRememberMe(bool? newValue) async {
    setState(() => _rememberMe = newValue ?? false);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('remember_me', _rememberMe);
  }

  // --- Firebase Login ---
  Future<void> _login() async {
    setState(() => _loading = true);
    try {
      final credential = await FirebaseAuth.instance.signInWithEmailAndPassword(
        email: _emailCtrl.text.trim(),
        password: _passCtrl.text.trim(),
      );

      final user = credential.user;
      if (user != null) {
        await user.reload(); // refresh user info

        if (!user.emailVerified) {
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                "Your email is not verified yet. Please check your inbox.",
              ),
            ),
          );
          Navigator.pushReplacement(
            context,
            MaterialPageRoute(builder: (_) => const VerifyEmailPage()),
          );
          return;
        }

        // Email verified → continue login
        final prefs = await SharedPreferences.getInstance();
        await prefs.setBool('remember_me', _rememberMe);

        // 🔥 Fetch Firestore user document
        final doc = await FirebaseFirestore.instance
            .collection('users')
            .doc(user.uid)
            .get();

        final isAdmin = doc.data()?['isAdmin'] == true;

        if (!mounted) return;

        if (isAdmin) {
          Navigator.pushNamedAndRemoveUntil(
            context,
            '/admin_home',
            (route) => false,
          );
        } else {
          Navigator.pushNamedAndRemoveUntil(
            context,
            '/home',
            (route) => false,
          );
        }
      }
    } on FirebaseAuthException catch (e) {
      if (!mounted) return;

      String message;
      if (e.code == 'wrong-password' || e.code == 'user-not-found') {
        message = 'Incorrect email or password entered. Please try again.';
      } else {
        message = 'Login failed. Please try again.';
      }

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text("⚠️ $message")),
      );
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  // --- Splash Gesture Handlers ---
  void _handleDragUpdate(DragUpdateDetails details) {
    if (_isDismissed) return;
    setState(() {
      _dragOffset += details.delta.dx;
      if (_dragOffset > 0) _dragOffset = 0;
    });
  }

  void _handleDragEnd(DragEndDetails details) {
    if (_isDismissed) return;
    final screenWidth = MediaQuery.of(context).size.width;
    const double threshold = 0.35;
    bool shouldDismiss = false;

    if (_dragOffset < -screenWidth * threshold ||
        details.velocity.pixelsPerSecond.dx < -1000) {
      shouldDismiss = true;
    }

    if (shouldDismiss) {
      _splashController.value = 0;
      _splashController.addListener(() {
        if (!mounted) return;
        setState(() {
          _dragOffset = Tween<double>(
            begin: _dragOffset,
            end: -screenWidth,
          ).evaluate(_splashController);
        });
      });
      _splashController.forward().then((_) {
        if (mounted) setState(() => _isDismissed = true);
      });
    } else {
      _splashController.value = 0;
      _splashController.addListener(() {
        if (!mounted) return;
        setState(() {
          _dragOffset = Tween<double>(
            begin: _dragOffset,
            end: 0.0,
          ).evaluate(_splashController);
        });
      });
      _splashController.forward().then((_) => _splashController.reset());
    }
  }

  void _dismissOnTap() {
    _handleDragEnd(DragEndDetails(primaryVelocity: -1001.0));
  }

  // --- Animated Logos Widget (Positioned at Bottom) ---
  Widget _buildAnimatedLogos() {
    return Positioned(
      bottom: 20, // Position at the bottom with some padding
      left: 0,
      right: 0,
      child: AnimatedBuilder(
        animation: _logoAnimationController,
        builder: (context, child) {
          return Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(_logoCount, (index) {
              return FadeTransition(
                opacity: _logoAnimations[index],
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4.0),
                  child: Image.asset(
                    'assets/icon/logo_${index + 1}.png',
                    height: 40,
                  ),
                ),
              );
            }),
          );
        },
      ),
    );
  }

  // --- Splash Screen Content (Swipe to Start) ---
  Widget _buildSwipeToStartContent() {
    return GestureDetector(
      onTap: _dismissOnTap,
      onPanUpdate: _handleDragUpdate,
      onPanEnd: _handleDragEnd,
      child: Transform.translate(
        offset: Offset(_dragOffset, 0),
        child: Container(
          width: MediaQuery.of(context).size.width,
          height: MediaQuery.of(context).size.height,
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF004D40), Color(0xFF009688)],
            ),
          ),
          child: SafeArea(
            child: Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  // --- Duck Logo with Fade Animation ---
                  AnimatedBuilder(
                    animation: _duckFadeAnimation,
                    builder: (context, child) {
                      return Opacity(
                        opacity: _duckFadeAnimation.value,
                        child: Image.asset('assets/icon/pateros_logo_text.png',
                            height: 240),
                      );
                    },
                  ),
                  const SizedBox(height: 24),
                  const SizedBox(height: 8),
                  const Text(
                    'Swipe left to start',
                    style: TextStyle(
                      fontSize: 16,
                      color: Colors.white,
                      decoration: TextDecoration.none,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  // --- Login Form ---
  Widget _buildLoginForm(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Login')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Image.asset('assets/icon/pateros_logo_foreground.png',
                  height: 140),
            ),
            const SizedBox(height: 32),
            TextField(
              controller: _emailCtrl,
              decoration: const InputDecoration(labelText: 'Email'),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _passCtrl,
              obscureText: _obscurePassword,
              decoration: InputDecoration(
                labelText: 'Password',
                suffixIcon: IconButton(
                  icon: Icon(
                    _obscurePassword ? Icons.visibility : Icons.visibility_off,
                    color: Colors.grey,
                  ),
                  onPressed: () {
                    setState(() {
                      _obscurePassword = !_obscurePassword;
                    });
                  },
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Checkbox(
                      value: _rememberMe,
                      onChanged: _toggleRememberMe,
                      activeColor: Colors.teal,
                    ),
                    GestureDetector(
                      onTap: () => _toggleRememberMe(!_rememberMe),
                      child: const Text('Remember Me',
                          style: TextStyle(fontSize: 14)),
                    ),
                  ],
                ),
                GestureDetector(
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                        builder: (_) => const ForgotPasswordPage()),
                  ),
                  child: const Text(
                    "Forgot password?",
                    style: TextStyle(fontSize: 14, color: Colors.teal),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 24),
            ElevatedButton(
              onPressed: _loading ? null : _login,
              child: _loading
                  ? const CircularProgressIndicator(color: Colors.white)
                  : const Text('Login'),
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Text("Don't have an account? "),
                GestureDetector(
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const RegisterPage()),
                  ),
                  child: const Text(
                    "Register here",
                    style: TextStyle(
                      fontSize: 14,
                      color: Colors.teal,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            )
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_checkingSession) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    return Stack(
      children: [
        _buildLoginForm(context),
        if (!_isDismissed) ...[
          _buildSwipeToStartContent(),
          _buildAnimatedLogos(),
        ],
      ],
    );
  }
}
