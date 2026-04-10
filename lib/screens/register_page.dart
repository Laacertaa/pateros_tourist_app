import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

class RegisterPage extends StatefulWidget {
  const RegisterPage({super.key});

  @override
  State<RegisterPage> createState() => _RegisterPageState();
}

class _RegisterPageState extends State<RegisterPage> {
  final _emailCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  final _confirmPassCtrl = TextEditingController();
  final _usernameCtrl = TextEditingController();
  final _firstNameCtrl = TextEditingController();
  final _lastNameCtrl = TextEditingController();
  final _birthdayCtrl = TextEditingController();

  DateTime? _birthday;
  bool _loading = false;
  bool _agreedToPrivacy = false;
  bool _agreedToTerms = false;

  bool _obscurePassword = true;
  bool _obscureConfirmPassword = true;

  Future<void> _register() async {
    if (!_agreedToPrivacy || !_agreedToTerms) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
              "⚠️ You must agree to both the Privacy Policy and Terms & Conditions."),
        ),
      );
      return;
    }

    if (_passCtrl.text.trim() != _confirmPassCtrl.text.trim()) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("⚠️ Passwords do not match.")),
      );
      return;
    }

    if (_birthday == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("⚠️ Please select your birthday.")),
      );
      return;
    }

    setState(() => _loading = true);

    try {
      final existing = await FirebaseFirestore.instance
          .collection('users')
          .where('username', isEqualTo: _usernameCtrl.text.trim())
          .get();

      if (existing.docs.isNotEmpty) {
        setState(() => _loading = false);
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("⚠️ Username already taken.")),
        );
        return;
      }

      final userCredential =
          await FirebaseAuth.instance.createUserWithEmailAndPassword(
        email: _emailCtrl.text.trim(),
        password: _passCtrl.text.trim(),
      );

      final user = userCredential.user!;
      await user.sendEmailVerification();

      await FirebaseFirestore.instance.collection('users').doc(user.uid).set({
        'username': _usernameCtrl.text.trim(),
        'firstName': _firstNameCtrl.text.trim(),
        'lastName': _lastNameCtrl.text.trim(),
        'birthday': _birthday,
        'email': _emailCtrl.text.trim(),
        'createdAt': FieldValue.serverTimestamp(),
      });

      await FirebaseAuth.instance.signOut();

      if (!mounted) return;
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            "✅ Account created! Please check your email for verification before logging in.",
          ),
        ),
      );
    } on FirebaseAuthException catch (e) {
      String message;
      if (e.code == 'email-already-in-use') {
        message = "⚠️ This email is already registered. Please log in instead.";
      } else if (e.code == 'invalid-email') {
        message = "⚠️ The email address is invalid.";
      } else if (e.code == 'weak-password') {
        message = "⚠️ Password is too weak. Please use at least 6 characters.";
      } else {
        message = "⚠️ Unexpected error: ${e.message}";
      }
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    } finally {
      setState(() => _loading = false);
    }
  }

  Future<void> _pickBirthday() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _birthday ?? DateTime(now.year - 18),
      firstDate: DateTime(1900),
      lastDate: now,
    );
    if (picked != null) {
      setState(() {
        _birthday = picked;
        _birthdayCtrl.text = "${picked.month}/${picked.day}/${picked.year}";
      });
    }
  }

  // ----------------------
  // Privacy Policy Dialog
  // ----------------------
  void _showPrivacyPolicyDialog() {
    final scrollController = ScrollController();
    bool hasScrolledToBottom = false;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) {
        return StatefulBuilder(builder: (context, setDialogState) {
          scrollController.addListener(() {
            if (scrollController.offset >=
                    scrollController.position.maxScrollExtent &&
                !scrollController.position.outOfRange) {
              setDialogState(() => hasScrolledToBottom = true);
            }
          });

          return AlertDialog(
            title: const Text("Privacy Policy"),
            content: SizedBox(
              width: double.maxFinite,
              height: 450,
              child: Scrollbar(
                controller: scrollController,
                thumbVisibility: true,
                child: SingleChildScrollView(
                  controller: scrollController,
                  child: const Text(
                    "Effective Date: October 7, 2025\n\n"
                    "Pateros Travel Guide values your privacy. This Privacy Policy explains how we collect, "
                    "use, and protect your personal data, such as your name, email, and birthday, "
                    "to improve your experience.\n\n"
                    "We collect only the necessary information to provide personalized recommendations "
                    "and ensure the proper functionality of the app. We do not sell or share your personal data "
                    "with third parties without your consent.\n\n"
                    "By agreeing, you consent to the collection and processing of your information as described.",
                    style: TextStyle(height: 1.5),
                  ),
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text("Cancel"),
              ),
              ElevatedButton(
                onPressed: hasScrolledToBottom
                    ? () {
                        setState(() => _agreedToPrivacy = true);
                        Navigator.pop(context);
                      }
                    : null,
                child: const Text("I Agree"),
              ),
            ],
          );
        });
      },
    );
  }

  // ----------------------
  // Terms and Conditions Dialog
  // ----------------------
  void _showTermsDialog() {
    final scrollController = ScrollController();
    bool hasScrolledToBottom = false;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) {
        return StatefulBuilder(builder: (context, setDialogState) {
          scrollController.addListener(() {
            if (scrollController.offset >=
                    scrollController.position.maxScrollExtent &&
                !scrollController.position.outOfRange) {
              setDialogState(() => hasScrolledToBottom = true);
            }
          });

          return AlertDialog(
            title: const Text("Terms and Conditions"),
            content: SizedBox(
              width: double.maxFinite,
              height: 450,
              child: Scrollbar(
                controller: scrollController,
                thumbVisibility: true,
                child: SingleChildScrollView(
                  controller: scrollController,
                  child: const Text(
                    "Effective Date: October 7, 2025\n\n"
                    "By using the Pateros Travel Guide app, you agree to the following terms:\n\n"
                    "1. You will use the app responsibly and only for lawful purposes.\n"
                    "2. You are responsible for maintaining your account security.\n"
                    "3. You agree not to share harmful, misleading, or offensive content.\n"
                    "4. We reserve the right to suspend accounts violating our policies.\n"
                    "5. The app is provided 'as is' without warranties of any kind.\n\n"
                    "Please read carefully before proceeding. By agreeing, you accept these terms.",
                    style: TextStyle(height: 1.5),
                  ),
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text("Cancel"),
              ),
              ElevatedButton(
                onPressed: hasScrolledToBottom
                    ? () {
                        setState(() => _agreedToTerms = true);
                        Navigator.pop(context);
                      }
                    : null,
                child: const Text("I Agree"),
              ),
            ],
          );
        });
      },
    );
  }

  @override
  void dispose() {
    _birthdayCtrl.dispose();
    super.dispose();
  }

  // ----------------------
  // UI
  // ----------------------
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Register')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            TextField(
              controller: _usernameCtrl,
              decoration: const InputDecoration(labelText: 'Username'),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _firstNameCtrl,
              decoration: const InputDecoration(labelText: 'First Name'),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _lastNameCtrl,
              decoration: const InputDecoration(labelText: 'Last Name'),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _birthdayCtrl,
              decoration: const InputDecoration(
                labelText: 'Birthday',
                suffixIcon: Icon(Icons.calendar_today),
              ),
              readOnly: true,
              onTap: _pickBirthday,
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _emailCtrl,
              decoration: const InputDecoration(labelText: 'Email'),
              keyboardType: TextInputType.emailAddress,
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
                  ),
                  onPressed: () =>
                      setState(() => _obscurePassword = !_obscurePassword),
                ),
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _confirmPassCtrl,
              obscureText: _obscureConfirmPassword,
              decoration: InputDecoration(
                labelText: 'Confirm Password',
                suffixIcon: IconButton(
                  icon: Icon(
                    _obscureConfirmPassword
                        ? Icons.visibility
                        : Icons.visibility_off,
                  ),
                  onPressed: () => setState(
                      () => _obscureConfirmPassword = !_obscureConfirmPassword),
                ),
              ),
            ),
            const SizedBox(height: 24),

            // --- Privacy Policy Checkbox ---
            Row(
              children: [
                Checkbox(
                  shape: const CircleBorder(),
                  value: _agreedToPrivacy,
                  onChanged: (val) {
                    if (val == true) {
                      _showPrivacyPolicyDialog();
                    } else {
                      setState(() => _agreedToPrivacy = false);
                    }
                  },
                ),
                Expanded(
                  child: RichText(
                    text: TextSpan(
                      text: 'I agree to the ',
                      style: const TextStyle(color: Colors.black),
                      children: [
                        TextSpan(
                          text: 'Privacy Policy',
                          style: const TextStyle(
                            color: Colors.blue,
                            decoration: TextDecoration.underline,
                          ),
                          recognizer: TapGestureRecognizer()
                            ..onTap = _showPrivacyPolicyDialog,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),

            // --- Terms Checkbox ---
            Row(
              children: [
                Checkbox(
                  shape: const CircleBorder(),
                  value: _agreedToTerms,
                  onChanged: (val) {
                    if (val == true) {
                      _showTermsDialog();
                    } else {
                      setState(() => _agreedToTerms = false);
                    }
                  },
                ),
                Expanded(
                  child: RichText(
                    text: TextSpan(
                      text: 'I agree to the ',
                      style: const TextStyle(color: Colors.black),
                      children: [
                        TextSpan(
                          text: 'Terms and Conditions',
                          style: const TextStyle(
                            color: Colors.blue,
                            decoration: TextDecoration.underline,
                          ),
                          recognizer: TapGestureRecognizer()
                            ..onTap = _showTermsDialog,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),

            const SizedBox(height: 20),
            ElevatedButton(
              onPressed: _loading ? null : _register,
              style: ElevatedButton.styleFrom(
                minimumSize: const Size(double.infinity, 48),
              ),
              child: _loading
                  ? const CircularProgressIndicator(color: Colors.white)
                  : const Text('Create account'),
            ),
          ],
        ),
      ),
    );
  }
}
