import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

void main() {
  runApp(const BitAnonApp());
}

const List<Color> kAvatarPalette = [
  Color(0xFFBB86FC),
  Color(0xFF03DAC6),
  Color(0xFFFF7597),
  Color(0xFFFFB74D),
  Color(0xFF64B5F6),
  Color(0xFF81C784),
  Color(0xFFE57373),
  Color(0xFFBA68C8),
];

class BitAnonApp extends StatelessWidget {
  const BitAnonApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'bitAnon',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF000000),
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFFBB86FC),
          brightness: Brightness.dark,
          surface: const Color(0xFF000000),
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFF000000),
          surfaceTintColor: Colors.transparent,
        ),
      ),
      home: const ChatScreen(),
    );
  }
}

class ChatMessage {
  final String id;
  final String sender;
  final String senderId;
  final String text;
  final int colorIdx;
  final DateTime time;

  ChatMessage({
    required this.id,
    required this.sender,
    required this.senderId,
    required this.text,
    required this.colorIdx,
    required this.time,
  });
}

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key});

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _msgController = TextEditingController();
  final _scrollController = ScrollController();
  final List<ChatMessage> _messages = [];
  final Set<String> _seenIds = {};
  final List<String> _defaultRooms = ['global', 'tech', 'music', 'random'];

  late String _userId;
  late String _username;
  late int _colorIdx;
  String _currentRoom = 'global';
  bool _isConnected = false;
  bool _isSending = false;

  http.Client? _streamClient;
  int _connGen = 0;

  @override
  void initState() {
    super.initState();
    _rerollIdentity(initial: true);
    _connectToRoom(_currentRoom);
  }

  void _rerollIdentity({bool initial = false}) {
    final rng = Random();
    final numTag = 1000 + rng.nextInt(9000);
    _userId = '${DateTime.now().millisecondsSinceEpoch}_${rng.nextInt(99999)}';
    _username = 'Anon#$numTag';
    _colorIdx = rng.nextInt(kAvatarPalette.length);
    if (!initial && mounted) {
      setState(() {});
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('New identity: $_username'),
          duration: const Duration(seconds: 1),
          backgroundColor: const Color(0xFF1A1A1A),
        ),
      );
    }
  }

  String _topicForRoom(String room) {
    final clean = room.toLowerCase().replaceAll(RegExp(r'[^a-z0-9_-]'), '');
    return 'bitanon_worldwide_v1_${clean.isEmpty ? 'global' : clean}';
  }

  Future<void> _connectToRoom(String room) async {
    _connGen++;
    final myGen = _connGen;

    _streamClient?.close();
    _streamClient = http.Client();

    if (mounted) {
      setState(() {
        _currentRoom = room;
        _messages.clear();
        _seenIds.clear();
        _isConnected = false;
      });
    }

    final topic = _topicForRoom(room);
    final url = Uri.parse('https://ntfy.sh/$topic/json?since=12h');

    try {
      final request = http.Request('GET', url);
      final response = await _streamClient!.send(request);

      if (myGen != _connGen || !mounted) return;
      setState(() => _isConnected = true);

      response.stream
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen(
        (line) {
          if (myGen != _connGen || !mounted || line.trim().isEmpty) return;
          _handleIncomingLine(line);
        },
        onError: (_) => _scheduleReconnect(myGen, room),
        onDone: () => _scheduleReconnect(myGen, room),
        cancelOnError: true,
      );
    } catch (_) {
      _scheduleReconnect(myGen, room);
    }
  }

  void _scheduleReconnect(int gen, String room) {
    if (gen != _connGen || !mounted) return;
    setState(() => _isConnected = false);
    Future.delayed(const Duration(seconds: 3), () {
      if (gen == _connGen && mounted) {
        _connectToRoom(room);
      }
    });
  }

  void _handleIncomingLine(String line) {
    try {
      final raw = jsonDecode(line) as Map<String, dynamic>;
      if (raw['event'] != 'message') return;

      final id = (raw['id'] ?? '').toString();
      if (id.isEmpty || _seenIds.contains(id)) return;
      _seenIds.add(id);

      final timeSec = (raw['time'] is int)
          ? raw['time'] as int
          : DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final bodyStr = (raw['message'] ?? '').toString();

      String sender = 'Anon';
      String senderId = '';
      String text = bodyStr;
      int colorIdx = 0;

      try {
        final payload = jsonDecode(bodyStr);
        if (payload is Map<String, dynamic> && payload.containsKey('t')) {
          sender = (payload['u'] ?? 'Anon').toString();
          senderId = (payload['uid'] ?? '').toString();
          text = (payload['t'] ?? '').toString();
          colorIdx = (payload['c'] is int)
              ? (payload['c'] as int) % kAvatarPalette.length
              : 0;
        }
      } catch (_) {}

      if (text.trim().isEmpty) return;

      setState(() {
        _messages.add(ChatMessage(
          id: id,
          sender: sender,
          senderId: senderId,
          text: text,
          colorIdx: colorIdx,
          time: DateTime.fromMillisecondsSinceEpoch(timeSec * 1000),
        ));
      });
      _scrollToBottom();
    } catch (_) {}
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _sendMessage() async {
    final text = _msgController.text.trim();
    if (text.isEmpty || _isSending) return;

    setState(() => _isSending = true);
    _msgController.clear();

    final topic = _topicForRoom(_currentRoom);
    final payload = jsonEncode({
      'u': _username,
      'uid': _userId,
      'c': _colorIdx,
      't': text,
    });

    try {
      await http.post(
        Uri.parse('https://ntfy.sh/$topic'),
        body: payload,
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Failed to send message. Retrying...')),
        );
      }
    } finally {
      if (mounted) setState(() => _isSending = false);
    }
  }

  void _showIdentityDialog() {
    final nameCtrl = TextEditingController(text: _username);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF121212),
        title: const Text('Anonymous Identity'),
        content: TextField(
          controller: nameCtrl,
          maxLength: 20,
          decoration: const InputDecoration(
            labelText: 'Display Name',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              _rerollIdentity();
            },
            child: const Text('Reroll'),
          ),
          FilledButton(
            onPressed: () {
              final clean = nameCtrl.text.trim();
              if (clean.isNotEmpty) {
                setState(() => _username = clean);
              }
              Navigator.pop(ctx);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  void _showCustomRoomDialog() {
    final roomCtrl = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF121212),
        title: const Text('Join or Create Room'),
        content: TextField(
          controller: roomCtrl,
          maxLength: 24,
          decoration: const InputDecoration(
            prefixText: '#',
            hintText: 'room-name',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final r = roomCtrl.text
                  .trim()
                  .toLowerCase()
                  .replaceAll(RegExp(r'[^a-z0-9_-]'), '');
              if (r.isNotEmpty) {
                Navigator.pop(ctx);
                _connectToRoom(r);
              }
            },
            child: const Text('Join'),
          ),
        ],
      ),
    );
  }

  String _formatTime(DateTime dt) {
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }

  @override
  void dispose() {
    _connGen++;
    _streamClient?.close();
    _msgController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Text(
                  'bitAnon',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 19),
                ),
                const SizedBox(width: 8),
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: _isConnected ? Colors.greenAccent : Colors.orange,
                  ),
                ),
              ],
            ),
            Text(
              '#$_currentRoom • $_username',
              style: TextStyle(fontSize: 12, color: Colors.grey[400]),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Join Custom Room',
            icon: const Icon(Icons.tag),
            onPressed: _showCustomRoomDialog,
          ),
          IconButton(
            tooltip: 'Change Identity',
            icon: Icon(Icons.person_outline, color: kAvatarPalette[_colorIdx]),
            onPressed: _showIdentityDialog,
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(44),
          child: SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              children: _defaultRooms.map((room) {
                final selected = _currentRoom == room;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text('#$room'),
                    selected: selected,
                    onSelected: (_) {
                      if (!selected) _connectToRoom(room);
                    },
                    backgroundColor: const Color(0xFF141414),
                    selectedColor: const Color(0xFF2B223B),
                    side: BorderSide.none,
                    labelStyle: TextStyle(
                      fontSize: 12,
                      color: selected ? const Color(0xFFBB86FC) : Colors.grey[300],
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: _messages.isEmpty
                ? Center(
                    child: Text(
                      _isConnected
                          ? 'No messages in #$_currentRoom yet.\nSay something worldwide.'
                          : 'Connecting to #$_currentRoom...',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.grey[600], fontSize: 14),
                    ),
                  )
                : ListView.builder(
                    controller: _scrollController,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    itemCount: _messages.length,
                    itemBuilder: (context, index) {
                      final msg = _messages[index];
                      final isMe = msg.senderId == _userId;
                      final accent = kAvatarPalette[msg.colorIdx];

                      return Align(
                        alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
                        child: Container(
                          margin: const EdgeInsets.symmetric(vertical: 4),
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          constraints: BoxConstraints(
                            maxWidth: MediaQuery.of(context).size.width * 0.78,
                          ),
                          decoration: BoxDecoration(
                            color: isMe ? const Color(0xFF231934) : const Color(0xFF141414),
                            borderRadius: BorderRadius.only(
                              topLeft: const Radius.circular(18),
                              topRight: const Radius.circular(18),
                              bottomLeft: Radius.circular(isMe ? 18 : 4),
                              bottomRight: Radius.circular(isMe ? 4 : 18),
                            ),
                            border: Border.all(
                              color: isMe
                                  ? const Color(0xFFBB86FC).withOpacity(0.25)
                                  : const Color(0xFF222222),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment:
                                isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    msg.sender,
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: accent,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    _formatTime(msg.time),
                                    style: TextStyle(fontSize: 10, color: Colors.grey[600]),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                msg.text,
                                style: const TextStyle(fontSize: 15, color: Colors.white),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
          SafeArea(
            child: Container(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
              decoration: const BoxDecoration(
                color: Color(0xFF000000),
                border: Border(top: BorderSide(color: Color(0xFF1C1C1C))),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _msgController,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _sendMessage(),
                      maxLength: 400,
                      buildCounter: (_, {required currentLength, required isFocused, maxLength}) =>
                          null,
                      decoration: InputDecoration(
                        hintText: 'Message #$_currentRoom anonymously...',
                        hintStyle: TextStyle(color: Colors.grey[600]),
                        filled: true,
                        fillColor: const Color(0xFF141414),
                        contentPadding:
                            const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(24),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    onPressed: _isSending ? null : _sendMessage,
                    style: IconButton.styleFrom(
                      backgroundColor: const Color(0xFFBB86FC),
                      foregroundColor: Colors.black,
                    ),
                    icon: const Icon(Icons.arrow_upward_rounded),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
