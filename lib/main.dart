import 'setup_screen.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

void main() {
  runApp(const BitAnonApp());
}

const Color kTermBg = Color(0xFF000000);
const Color kTermPanel = Color(0xFF070C07);
const Color kTermGreen = Color(0xFF00FF41);
const Color kTermDim = Color(0xFF1F6F32);
const Color kTermBorder = Color(0xFF133A1B);

const List<Color> kAnsiPalette = [
  Color(0xFF00FF41), // Matrix Green
  Color(0xFF00E5FF), // Cyan
  Color(0xFFFFD600), // Amber
  Color(0xFFFF4081), // Magenta
  Color(0xFFB388FF), // Violet
  Color(0xFF69F0AE), // Mint
  Color(0xFFFF6E40), // Orange
  Color(0xFF40C4FF), // Ice Blue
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
        fontFamily: 'monospace',
        scaffoldBackgroundColor: kTermBg,
        colorScheme: const ColorScheme.dark(
          primary: kTermGreen,
          secondary: kTermDim,
          surface: kTermBg,
          onPrimary: Colors.black,
          onSurface: kTermGreen,
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: kTermBg,
          surfaceTintColor: Colors.transparent,
          foregroundColor: kTermGreen,
        ),
      ),
      home: AuthGate(serverClientId: '537949400855-gjj0htccs33lq063bdk2u0g1t7q268p6.apps.googleusercontent.com', child: const TerminalChatScreen()),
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
  final bool isSystem;

  ChatMessage({
    required this.id,
    required this.sender,
    required this.senderId,
    required this.text,
    required this.colorIdx,
    required this.time,
    this.isSystem = false,
  });
}

class TerminalChatScreen extends StatefulWidget {
  const TerminalChatScreen({super.key});

  @override
  State<TerminalChatScreen> createState() => _TerminalChatScreenState();
}

class _TerminalChatScreenState extends State<TerminalChatScreen> {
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
    _rerollIdentity(silent: true);
    _connectToRoom(_currentRoom);
  }

  void _addSystemLog(String text) {
    if (!mounted) return;
    setState(() {
      _messages.add(ChatMessage(
        id: 'sys_${DateTime.now().microsecondsSinceEpoch}',
        sender: 'SYS',
        senderId: 'sys',
        text: text,
        colorIdx: 0,
        time: DateTime.now(),
        isSystem: true,
      ));
    });
    _scrollToBottom();
  }

  void _rerollIdentity({bool silent = false}) {
    final rng = Random();
    final numTag = 1000 + rng.nextInt(9000);
    _userId = '${DateTime.now().millisecondsSinceEpoch}_${rng.nextInt(99999)}';
    _username = 'anon_$numTag';
    _colorIdx = rng.nextInt(kAnsiPalette.length);
    if (!silent && mounted) {
      setState(() {});
      _addSystemLog('identity_rerolled -> $_username');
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

    _addSystemLog('bitAnon v1.1 // global anonymous relay');
    _addSystemLog('dialing #$_currentRoom as $_username ...');

    final topic = _topicForRoom(room);
    final url = Uri.parse('https://ntfy.sh/$topic/json?since=12h');

    try {
      final request = http.Request('GET', url);
      final response = await _streamClient!.send(request);

      if (myGen != _connGen || !mounted) return;
      setState(() => _isConnected = true);
      _addSystemLog('link established [#$_currentRoom] // type /help for cmds');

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
    _addSystemLog('connection dropped. retrying in 3s...');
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

      String sender = 'anon';
      String senderId = '';
      String text = bodyStr;
      int colorIdx = 0;

      try {
        final payload = jsonDecode(bodyStr);
        if (payload is Map<String, dynamic> && payload.containsKey('t')) {
          sender = (payload['u'] ?? 'anon').toString();
          senderId = (payload['uid'] ?? '').toString();
          text = (payload['t'] ?? '').toString();
          colorIdx = (payload['c'] is int)
              ? (payload['c'] as int) % kAnsiPalette.length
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
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOut,
        );
      }
    });
  }

  bool _handleSlashCommand(String input) {
    if (!input.startsWith('/')) return false;
    final parts = input.split(RegExp(r'\s+'));
    final cmd = parts[0].toLowerCase();

    switch (cmd) {
      case '/help':
        _addSystemLog('cmds: /nick <name> | /join <room> | /reroll | /clear');
        return true;
      case '/clear':
        setState(() => _messages.clear());
        _addSystemLog('screen cleared [#$_currentRoom]');
        return true;
      case '/reroll':
        _rerollIdentity();
        return true;
      case '/nick':
        if (parts.length < 2) {
          _addSystemLog('usage: /nick <new_handle>');
        } else {
          final next = parts.sublist(1).join('_').replaceAll(RegExp(r'[^a-zA-Z0-9_.-]'), '');
          if (next.isNotEmpty) {
            setState(() => _username = next.substring(0, min(next.length, 20)));
            _addSystemLog('handle updated -> $_username');
          }
        }
        return true;
      case '/join':
        if (parts.length < 2) {
          _addSystemLog('usage: /join <room_name>');
        } else {
          final room = parts[1].toLowerCase().replaceAll(RegExp(r'[^a-z0-9_-]'), '');
          if (room.isNotEmpty) {
            _connectToRoom(room);
          }
        }
        return true;
      default:
        _addSystemLog('unknown command: $cmd (try /help)');
        return true;
    }
  }

  Future<void> _sendMessage() async {
    final text = _msgController.text.trim();
    if (text.isEmpty || _isSending) return;

    _msgController.clear();
    if (_handleSlashCommand(text)) return;

    setState(() => _isSending = true);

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
      _addSystemLog('ERR: packet failed to transmit');
    } finally {
      if (mounted) setState(() => _isSending = false);
    }
  }

  void _showIdentityDialog() {
    final nameCtrl = TextEditingController(text: _username);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kTermPanel,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(4),
          side: const BorderSide(color: kTermGreen, width: 1),
        ),
        title: const Text('> SET_HANDLE', style: TextStyle(color: kTermGreen, fontSize: 15)),
        content: TextField(
          controller: nameCtrl,
          maxLength: 20,
          style: const TextStyle(color: kTermGreen),
          cursorColor: kTermGreen,
          decoration: const InputDecoration(
            prefixText: '@ ',
            prefixStyle: TextStyle(color: kTermDim),
            enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: kTermBorder)),
            focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: kTermGreen)),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              _rerollIdentity();
            },
            child: const Text('[REROLL]', style: TextStyle(color: kTermDim)),
          ),
          TextButton(
            onPressed: () {
              final clean = nameCtrl.text.trim();
              if (clean.isNotEmpty) {
                setState(() => _username = clean);
                _addSystemLog('handle updated -> $_username');
              }
              Navigator.pop(ctx);
            },
            child: const Text('[SAVE]', style: TextStyle(color: kTermGreen)),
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
        backgroundColor: kTermPanel,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(4),
          side: const BorderSide(color: kTermGreen, width: 1),
        ),
        title: const Text('> JOIN_CHANNEL', style: TextStyle(color: kTermGreen, fontSize: 15)),
        content: TextField(
          controller: roomCtrl,
          maxLength: 24,
          style: const TextStyle(color: kTermGreen),
          cursorColor: kTermGreen,
          decoration: const InputDecoration(
            prefixText: '#',
            prefixStyle: TextStyle(color: kTermDim),
            hintText: 'channel-name',
            hintStyle: TextStyle(color: kTermBorder),
            enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: kTermBorder)),
            focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: kTermGreen)),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('[ABORT]', style: TextStyle(color: kTermDim)),
          ),
          TextButton(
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
            child: const Text('[CONNECT]', style: TextStyle(color: kTermGreen)),
          ),
        ],
      ),
    );
  }

  String _formatTime(DateTime dt) {
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    final s = dt.second.toString().padLeft(2, '0');
    return '$h:$m:$s';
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
        toolbarHeight: 58,
        titleSpacing: 12,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Text(
                  '>_ bitAnon',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 17,
                    color: kTermGreen,
                    letterSpacing: 0.8,
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    border: Border.all(
                      color: _isConnected ? kTermGreen : const Color(0xFFFFB300),
                      width: 0.8,
                    ),
                    borderRadius: BorderRadius.circular(2),
                  ),
                  child: Text(
                    _isConnected ? 'ONLINE' : 'SYNC...',
                    style: TextStyle(
                      fontSize: 9,
                      fontWeight: FontWeight.bold,
                      color: _isConnected ? kTermGreen : const Color(0xFFFFB300),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              '$_username@world:~/#$_currentRoom',
              style: const TextStyle(fontSize: 11, color: kTermDim),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Join Channel',
            icon: const Icon(Icons.tag, size: 20, color: kTermGreen),
            onPressed: _showCustomRoomDialog,
          ),
          IconButton(
            tooltip: 'Identity',
            icon: Icon(Icons.terminal, size: 20, color: kAnsiPalette[_colorIdx]),
            onPressed: _showIdentityDialog,
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(38),
          child: Container(
            height: 38,
            decoration: const BoxDecoration(
              border: Border(
                top: BorderSide(color: kTermBorder, width: 0.8),
                bottom: BorderSide(color: kTermBorder, width: 0.8),
              ),
            ),
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              children: _defaultRooms.map((room) {
                final selected = _currentRoom == room;
                return Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: InkWell(
                    onTap: () {
                      if (!selected) _connectToRoom(room);
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: selected ? const Color(0xFF0A2610) : kTermBg,
                        border: Border.all(
                          color: selected ? kTermGreen : kTermBorder,
                          width: 0.9,
                        ),
                        borderRadius: BorderRadius.circular(2),
                      ),
                      child: Text(
                        '[#$room]',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: selected ? FontWeight.bold : FontWeight.normal,
                          color: selected ? kTermGreen : kTermDim,
                        ),
                      ),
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
            child: ListView.builder(
              controller: _scrollController,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              itemCount: _messages.length,
              itemBuilder: (context, index) {
                final msg = _messages[index];

                if (msg.isSystem) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Text(
                      '[${_formatTime(msg.time)}] :: ${msg.text}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: kTermDim,
                        height: 1.35,
                      ),
                    ),
                  );
                }

                final isMe = msg.senderId == _userId;
                final accent = kAnsiPalette[msg.colorIdx];

                return Container(
                  margin: const EdgeInsets.symmetric(vertical: 3),
                  padding: const EdgeInsets.fromLTRB(8, 5, 8, 5),
                  decoration: BoxDecoration(
                    color: isMe ? const Color(0xFF061709) : Colors.transparent,
                    border: Border(
                      left: BorderSide(
                        color: isMe ? kTermGreen : accent,
                        width: 2,
                      ),
                    ),
                  ),
                  child: SelectableText.rich(
                    TextSpan(
                      style: const TextStyle(fontSize: 13.5, height: 1.35),
                      children: [
                        TextSpan(
                          text: '[${_formatTime(msg.time)}] ',
                          style: const TextStyle(fontSize: 11, color: kTermDim),
                        ),
                        TextSpan(
                          text: '<${msg.sender}> ',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: accent,
                          ),
                        ),
                        TextSpan(
                          text: msg.text,
                          style: const TextStyle(color: Color(0xFFD8FFE0)),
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
              padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
              decoration: const BoxDecoration(
                color: kTermPanel,
                border: Border(top: BorderSide(color: kTermBorder, width: 1)),
              ),
              child: Row(
                children: [
                  const Text(
                    '\$ ',
                    style: TextStyle(
                      color: kTermGreen,
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                    ),
                  ),
                  Expanded(
                    child: TextField(
                      controller: _msgController,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _sendMessage(),
                      maxLength: 400,
                      cursorColor: kTermGreen,
                      style: const TextStyle(color: kTermGreen, fontSize: 14),
                      buildCounter: (_, {required currentLength, required isFocused, maxLength}) =>
                          null,
                      decoration: InputDecoration(
                        isDense: true,
                        hintText: 'transmit to #$_currentRoom (or /help)...',
                        hintStyle: const TextStyle(color: kTermBorder, fontSize: 13),
                        border: InputBorder.none,
                        contentPadding: const EdgeInsets.symmetric(vertical: 8),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  InkWell(
                    onTap: _isSending ? null : _sendMessage,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0A2610),
                        border: Border.all(color: kTermGreen, width: 1),
                        borderRadius: BorderRadius.circular(2),
                      ),
                      child: const Text(
                        'TX',
                        style: TextStyle(
                          color: kTermGreen,
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                        ),
                      ),
                    ),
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




