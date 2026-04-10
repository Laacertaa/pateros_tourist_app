import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:intl/intl.dart';

class ContactUsPage extends StatefulWidget {
  const ContactUsPage({super.key});

  @override
  State<ContactUsPage> createState() => _ContactUsPageState();
}

class _ContactUsPageState extends State<ContactUsPage> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final TextEditingController _messageController = TextEditingController();
  String? conversationId;
  String userName = 'Traveler';
  bool isClosed = false;

  @override
  void initState() {
    super.initState();
    _initUserData();
  }

  Future<void> _initUserData() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    try {
      final userDoc = await _firestore.collection('users').doc(user.uid).get();
      userName = userDoc.data()?['firstName'] as String? ?? 'Traveler';

      // Load the most recent conversation with messages
      final query = await _firestore
          .collection('conversations')
          .where('userEmail', isEqualTo: user.email)
          .orderBy('timestamp', descending: true)
          .limit(1)
          .get();

      if (query.docs.isNotEmpty) {
        final convoId = query.docs.first.id;

        final messagesSnap = await _firestore
            .collection('conversations')
            .doc(convoId)
            .collection('messages')
            .limit(1)
            .get();

        if (messagesSnap.docs.isNotEmpty) {
          conversationId = convoId;
          isClosed = query.docs.first.data()['isClosed'] as bool? ?? false;
          _listenForAutoDeletion(conversationId!);
        }
      }

      setState(() {});
    } catch (e) {
      debugPrint('Error initializing chat: $e');
    }
  }

  Future<void> _sendMessage(String message) async {
    if (message.trim().isEmpty) return;

    // Create conversation ONLY when first message is sent
    if (conversationId == null) {
      final docRef = await _firestore.collection('conversations').add({
        'userName': userName,
        'userEmail': FirebaseAuth.instance.currentUser?.email,
        'timestamp': Timestamp.now(),
        'lastMessage': '',
        'isClosed': false,
        'isRecycled': false,
      });

      conversationId = docRef.id;
      isClosed = false;

      _listenForAutoDeletion(conversationId!);
      setState(() {});
    }

    if (isClosed) return;

    await _firestore
        .collection('conversations')
        .doc(conversationId)
        .collection('messages')
        .add({
      'sender': 'user',
      'content': message.trim(),
      'timestamp': Timestamp.now(),
    });

    await _firestore.collection('conversations').doc(conversationId).update({
      'timestamp': Timestamp.now(),
      'lastMessage': message.trim(),
    });

    _messageController.clear();
  }

  Future<void> _recycleChat() async {
    if (conversationId != null) {
      await _firestore.collection('conversations').doc(conversationId).set({
        'isRecycled': true,
      }, SetOptions(merge: true));

      conversationId = null;
      isClosed = false;
      _messageController.clear();
      setState(() {});
    }
  }

  void _listenForAutoDeletion(String convoId) {
    _firestore.collection('conversations').doc(convoId).snapshots().listen(
      (snapshot) async {
        final data = snapshot.data() ?? {};
        final closed = data['isClosed'] as bool? ?? false;
        final recycled = data['isRecycled'] as bool? ?? false;

        setState(() {
          isClosed = closed;
        });

        if (closed && recycled) {
          try {
            final messagesSnap = await _firestore
                .collection('conversations')
                .doc(convoId)
                .collection('messages')
                .get();

            for (var msg in messagesSnap.docs) {
              await msg.reference.delete();
            }

            await _firestore.collection('conversations').doc(convoId).delete();
          } catch (e) {
            debugPrint('Error auto-deleting conversation $convoId: $e');
          }
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Chat with Support'),
        backgroundColor: Theme.of(context).primaryColor,
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Recycle Chat',
            onPressed: _recycleChat,
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: conversationId == null
                ? Center(
                    child: Text(
                      'Start typing below to create a new chat with support.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.grey,
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  )
                : StreamBuilder<DocumentSnapshot>(
                    stream: _firestore
                        .collection('conversations')
                        .doc(conversationId)
                        .snapshots(),
                    builder: (context, convoSnapshot) {
                      final convoData =
                          convoSnapshot.data?.data() as Map<String, dynamic>? ??
                              {};
                      isClosed = convoData['isClosed'] as bool? ?? false;

                      return StreamBuilder<QuerySnapshot>(
                        stream: _firestore
                            .collection('conversations')
                            .doc(conversationId)
                            .collection('messages')
                            .orderBy('timestamp')
                            .snapshots(),
                        builder: (context, snapshot) {
                          if (!snapshot.hasData) return const SizedBox();
                          final messages = snapshot.data!.docs;

                          return ListView.builder(
                            padding: const EdgeInsets.all(8),
                            itemCount: messages.length + (isClosed ? 1 : 0),
                            itemBuilder: (context, index) {
                              // Closed chat message placed LAST
                              if (isClosed && index == messages.length) {
                                return Padding(
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 16),
                                  child: Center(
                                    child: Text(
                                      'This chat has been closed by the admin.',
                                      textAlign: TextAlign.center,
                                      style: const TextStyle(
                                        color: Colors.grey,
                                        fontSize: 16,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                );
                              }

                              final msg = messages[index];
                              final data = msg.data() as Map<String, dynamic>;
                              final isUser = data['sender'] == 'user';
                              final timestamp = data['timestamp'] as Timestamp?;
                              final timeString = timestamp != null
                                  ? DateFormat('HH:mm')
                                      .format(timestamp.toDate())
                                  : '';

                              return Align(
                                alignment: isUser
                                    ? Alignment.centerRight
                                    : Alignment.centerLeft,
                                child: Column(
                                  crossAxisAlignment: isUser
                                      ? CrossAxisAlignment.end
                                      : CrossAxisAlignment.start,
                                  children: [
                                    Container(
                                      margin: const EdgeInsets.symmetric(
                                          vertical: 4),
                                      padding: const EdgeInsets.all(12),
                                      constraints: BoxConstraints(
                                        maxWidth:
                                            MediaQuery.of(context).size.width *
                                                0.7,
                                      ),
                                      decoration: BoxDecoration(
                                        color: isUser
                                            ? Colors.blue
                                            : Colors.grey[300],
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      child: Text(
                                        data['content'] ?? '',
                                        style: TextStyle(
                                          color: isUser
                                              ? Colors.white
                                              : Colors.black,
                                        ),
                                      ),
                                    ),
                                    Padding(
                                      padding: const EdgeInsets.only(
                                          bottom: 4, left: 4, right: 4),
                                      child: Text(
                                        timeString,
                                        style: const TextStyle(
                                          fontSize: 10,
                                          color: Colors.grey,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            },
                          );
                        },
                      );
                    },
                  ),
          ),
          if (!isClosed)
            Padding(
              padding: const EdgeInsets.all(8.0),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _messageController,
                      decoration:
                          const InputDecoration(hintText: 'Type a message…'),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.send),
                    onPressed: () => _sendMessage(_messageController.text),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
