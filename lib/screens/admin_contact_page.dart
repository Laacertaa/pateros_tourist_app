import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:intl/intl.dart';

class AdminChatPage extends StatefulWidget {
  const AdminChatPage({super.key});

  @override
  State<AdminChatPage> createState() => _AdminChatPageState();
}

class _AdminChatPageState extends State<AdminChatPage> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  void _openConversation(String conversationId, String userName) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => AdminConversationPage(
          conversationId: conversationId,
          userName: userName,
        ),
      ),
    );
  }

  Future<void> _closeConversation(String conversationId) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Close Chat?'),
        content: const Text(
            'This will close the chat for the user. The admin will no longer see it.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel')),
          TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Close')),
        ],
      ),
    );

    if (confirm != true) return;

    await _firestore
        .collection('conversations')
        .doc(conversationId)
        .set({'isClosed': true}, SetOptions(merge: true));
  }

  // New method to handle the deletion logic
  Future<void> _handleAutoDeletion(
      String convoId, bool isClosed, bool isRecycled) async {
    if (isClosed && isRecycled) {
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
        debugPrint(
            'Error auto-deleting conversation $convoId from admin list: $e');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: StreamBuilder<QuerySnapshot>(
        stream: _firestore
            .collection('conversations')
            .orderBy('timestamp', descending: true)
            .snapshots(),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const Center(child: Text('Something went wrong'));
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }

          final allConversations = snapshot.data!.docs;

          // --- UPDATED LOGIC HERE ---
          // Filter out conversations that are both closed AND recycled (because they will be deleted)
          final conversations = allConversations.where((doc) {
            final data = doc.data() as Map<String, dynamic>;
            final isClosed = data['isClosed'] as bool? ?? false;
            final isRecycled = data['isRecycled'] as bool? ?? false;

            // Trigger deletion check for every document
            // Note: A Future call here is generally fine because it's a list view build.
            _handleAutoDeletion(doc.id, isClosed, isRecycled);

            // Only display conversations that are NOT marked for deletion (not closed AND not recycled)
            return !(isClosed && isRecycled);
          }).toList();
          // --- END UPDATED LOGIC ---

          if (conversations.isEmpty) {
            return const Center(child: Text('No conversations yet.'));
          }

          return ListView.builder(
            itemCount: conversations.length,
            itemBuilder: (context, index) {
              final convo = conversations[index];
              final data = convo.data() as Map<String, dynamic>;
              final userName = data['userName'] ?? 'Unknown';
              final userEmail = data['userEmail'] ?? 'Unknown';
              final timestamp = data['timestamp'] as Timestamp?;
              final formattedDate = timestamp != null
                  ? DateFormat('MM/dd HH:mm').format(timestamp.toDate())
                  : 'Unknown date';
              final lastMessage = data['lastMessage'] ?? 'No messages yet.';
              final isClosed = data['isClosed'] as bool? ?? false;
              final isRecycled = data['isRecycled'] as bool? ?? false;

              return Card(
                margin: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
                child: ListTile(
                  title: Row(
                    children: [
                      Text(userName),
                      if (isRecycled)
                        Container(
                          margin: const EdgeInsets.only(left: 8),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: Colors.orange,
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: const Text(
                            'Recycled',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      if (isClosed)
                        Container(
                          margin: const EdgeInsets.only(left: 8),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: Colors.red,
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: const Text(
                            'Closed',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                    ],
                  ),
                  subtitle: Text(
                    '$userEmail\n$formattedDate\nLast: $lastMessage',
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
                  isThreeLine: true,
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (!isClosed && !isRecycled)
                        IconButton(
                          icon: const Icon(Icons.chat),
                          onPressed: () =>
                              _openConversation(convo.id, userName),
                        ),
                      if (!isClosed) // Only allow closing if it's not already closed
                        IconButton(
                          icon: const Icon(Icons.close),
                          tooltip: 'Close chat',
                          onPressed: () => _closeConversation(convo.id),
                        ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class AdminConversationPage extends StatefulWidget {
  final String conversationId;
  final String userName;

  const AdminConversationPage({
    super.key,
    required this.conversationId,
    required this.userName,
  });

  @override
  State<AdminConversationPage> createState() => _AdminConversationPageState();
}

class _AdminConversationPageState extends State<AdminConversationPage> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final TextEditingController _replyController = TextEditingController();
  bool isClosed = false;
  bool isRecycled = false;

  @override
  void initState() {
    super.initState();
    _listenForConversationStatus();
  }

  Future<void> _sendReply(String message) async {
    if (message.trim().isEmpty || isClosed || isRecycled) return;

    await _firestore
        .collection('conversations')
        .doc(widget.conversationId)
        .collection('messages')
        .add({
      'sender': 'admin',
      'content': message.trim(),
      'timestamp': Timestamp.now(),
    });

    await _firestore
        .collection('conversations')
        .doc(widget.conversationId)
        .update({
      'timestamp': Timestamp.now(),
      'lastMessage': message.trim(),
    });

    _replyController.clear();
  }

  Future<void> _closeConversation() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Close Chat?'),
        content: const Text(
            'This will close the chat for the user. The admin will no longer see it.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel')),
          TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Close')),
        ],
      ),
    );

    if (confirm != true) return;

    await _firestore
        .collection('conversations')
        .doc(widget.conversationId)
        .set({'isClosed': true}, SetOptions(merge: true));
  }

  // Renamed and simplified listener: It only listens for status and closes the page if deleted.
  void _listenForConversationStatus() {
    _firestore
        .collection('conversations')
        .doc(widget.conversationId)
        .snapshots()
        .listen((snapshot) async {
      final data = snapshot.data() ?? {};
      final closed = data['isClosed'] as bool? ?? false;
      final recycled = data['isRecycled'] as bool? ?? false;

      setState(() {
        isClosed = closed;
        isRecycled = recycled;
      });

      // If the conversation is deleted by the list view logic (in _AdminChatPageState),
      // we must close this specific page immediately.
      if (!snapshot.exists) {
        if (mounted) Navigator.pop(context);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Chat with ${widget.userName}'),
        actions: [
          if (!isClosed && !isRecycled)
            IconButton(
              icon: const Icon(Icons.close),
              tooltip: 'Close Chat',
              onPressed: _closeConversation,
            ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: StreamBuilder<QuerySnapshot>(
              stream: _firestore
                  .collection('conversations')
                  .doc(widget.conversationId)
                  .collection('messages')
                  .orderBy('timestamp')
                  .snapshots(),
              builder: (context, snapshot) {
                if (!snapshot.hasData) return const SizedBox();
                final messages = snapshot.data!.docs;

                return ListView.builder(
                  padding: const EdgeInsets.all(8),
                  itemCount:
                      messages.length + (isRecycled && !isClosed ? 1 : 0),
                  itemBuilder: (context, index) {
                    if (isRecycled && !isClosed && index == messages.length) {
                      return Center(
                        child: Container(
                          margin: const EdgeInsets.symmetric(vertical: 8),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 6),
                          decoration: BoxDecoration(
                            color: Colors.orange[200],
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Text(
                            'This chat has already been recycled by the user.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Colors.black87,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      );
                    }

                    final msg = messages[index];
                    final data = msg.data() as Map<String, dynamic>;
                    final isAdmin = data['sender'] == 'admin';
                    final timestamp = data['timestamp'] as Timestamp?;
                    final timeString = timestamp != null
                        ? DateFormat('HH:mm').format(timestamp.toDate())
                        : '';

                    return Align(
                      alignment: isAdmin
                          ? Alignment.centerRight
                          : Alignment.centerLeft,
                      child: Column(
                        crossAxisAlignment: isAdmin
                            ? CrossAxisAlignment.end
                            : CrossAxisAlignment.start,
                        children: [
                          Container(
                            margin: const EdgeInsets.symmetric(vertical: 4),
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: isAdmin ? Colors.green : Colors.grey[300],
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              data['content'] ?? '',
                              style: TextStyle(
                                color: isAdmin ? Colors.white : Colors.black,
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
            ),
          ),
          if (!isClosed && !isRecycled)
            Padding(
              padding: const EdgeInsets.all(8.0),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _replyController,
                      decoration:
                          const InputDecoration(hintText: 'Type your reply…'),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.send),
                    onPressed: () => _sendReply(_replyController.text),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
