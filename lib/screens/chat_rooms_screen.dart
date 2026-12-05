import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../theme/theme_colors.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'chat_screen.dart';
import '../widgets/user_avatar.dart';
import '../data/mock_data.dart';
import '../controllers/notification_controller.dart';

class ChatRoomsScreen extends StatefulWidget {
  const ChatRoomsScreen({super.key});

  static Future<void> openDirectChat({
    required dynamic otherUserId,
    required String title,
  }) async {
    final supabase = Supabase.instance.client;
    try {
      final authUser = supabase.auth.currentUser;
      if (authUser == null) {
        Get.snackbar('Sign in required'.tr, 'Please sign in to open chat.'.tr);
        return;
      }

      final user = await supabase
          .from('users')
          .select('id')
          .eq('email', authUser.email!)
          .maybeSingle();
      final currentId = user?['id'];
      final otherId =
          int.tryParse(otherUserId?.toString() ?? '') ?? otherUserId;
      if (currentId == null || otherId == null) {
        Get.snackbar('Chat unavailable'.tr, 'Could not identify the rider.'.tr);
        return;
      }

      final rooms =
          await supabase
                  .from('chat_rooms')
                  .select('id, user1_id, user2_id')
                  .or('user1_id.eq.$currentId,user2_id.eq.$currentId')
              as List;

      dynamic roomId;
      for (final room in rooms) {
        final u1 = room['user1_id'];
        final u2 = room['user2_id'];
        if ((u1 == currentId && u2 == otherId) ||
            (u2 == currentId && u1 == otherId)) {
          roomId = room['id'];
          break;
        }
      }

      if (roomId == null) {
        final room = await supabase
            .from('chat_rooms')
            .insert({'user1_id': currentId, 'user2_id': otherId})
            .select('id')
            .single();
        roomId = room['id'];

        try {
          await supabase.from('chat_participants').insert([
            {'room_id': roomId, 'user_id': currentId},
            {'room_id': roomId, 'user_id': otherId},
          ]);
        } catch (_) {}
      }

      Get.to(
        () => ChatScreen(
          roomId: roomId is int ? roomId : int.parse(roomId.toString()),
          title: title,
        ),
        preventDuplicates: true,
      );
    } catch (_) {
      Get.snackbar(
        'Chat unavailable'.tr,
        'Could not open chat. Please try again.'.tr,
        backgroundColor: const Color(0xFF1B5E20),
        colorText: Colors.white,
      );
    }
  }

  @override
  State<ChatRoomsScreen> createState() => _ChatRoomsScreenState();
}

class _ChatRoomsScreenState extends State<ChatRoomsScreen> {
  final _supabase = Supabase.instance.client;
  List<Map<String, dynamic>> _enrichedRooms = [];
  bool isLoading = true;
  int? currentUserId;
  String _myRole = 'customer';

  @override
  void initState() {
    super.initState();
    _fetchRooms();
  }

  Future<void> _fetchRooms() async {
    try {
      final email = _supabase.auth.currentUser?.email;
      if (email == null) return;

      final userRes = await _supabase
          .from('users')
          .select('id, role')
          .eq('email', email)
          .maybeSingle();
      if (userRes == null) return;
      currentUserId = userRes['id'];
      _myRole = (userRes['role'] ?? 'customer').toString();

      final directRooms =
          await _supabase
                  .from('chat_rooms')
                  .select('id, user1_id, user2_id')
                  .or('user1_id.eq.$currentUserId,user2_id.eq.$currentUserId')
              as List;

      final participantRooms =
          await _supabase
                  .from('chat_participants')
                  .select('room_id')
                  .eq('user_id', currentUserId!)
              as List;

      final Set<dynamic> allRoomIds = {
        ...directRooms.map((r) => r['id']),
        ...participantRooms.map((p) => p['room_id']),
      };

      if (allRoomIds.isEmpty) {
        if (mounted) {
          setState(() {
            _enrichedRooms = MockData.chatRooms;
            isLoading = false;
          });
        }
        return;
      }

      final List<Map<String, dynamic>> enriched = [];
      for (final roomId in allRoomIds) {
        int? otherId;
        final directRoom = directRooms
            .cast<Map<String, dynamic>>()
            .where((r) => r['id'] == roomId)
            .firstOrNull;
        if (directRoom != null) {
          final u1 = directRoom['user1_id'] as int?;
          final u2 = directRoom['user2_id'] as int?;
          otherId = (u1 != currentUserId) ? u1 : u2;
        }

        if (otherId == null) {
          final parts =
              await _supabase
                      .from('chat_participants')
                      .select('user_id')
                      .eq('room_id', roomId)
                  as List;
          otherId = parts
              .map((p) => p['user_id'] as int?)
              .firstWhere((id) => id != currentUserId, orElse: () => null);
        }

        String otherName = 'Unknown';
        String otherPhoto = '';
        String otherRole = '';
        if (otherId != null) {
          final otherUser = await _supabase
              .from('users')
              .select('name, profile_image, role')
              .eq('id', otherId)
              .maybeSingle();
          otherName = otherUser?['name'] ?? 'User';
          otherPhoto = (otherUser?['profile_image'] ?? '').toString();
          otherRole = (otherUser?['role'] ?? '').toString();
        }

        final msgs =
            await _supabase
                    .from('chat_messages')
                    .select('message, created_at')
                    .eq('room_id', roomId)
                    .order('created_at', ascending: false)
                    .limit(1)
                as List;

        enriched.add({
          'room_id': roomId,
          'other_name': otherName,
          'other_photo': otherPhoto,
          'other_role': otherRole,
          'has_messages': msgs.isNotEmpty,
          'last_message': msgs.isNotEmpty
              ? (msgs.first['message'] ?? '')
              : 'No messages yet',
          'last_time': msgs.isNotEmpty ? (msgs.first['created_at'] ?? '') : '',
        });
      }

      if (mounted) {
        setState(() {
          _enrichedRooms = enriched;
          isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _enrichedRooms = MockData.chatRooms;
          isLoading = false;
        });
      }
    }
  }

  Future<Map<String, String>?> _askDisputeDetails() {
    const types = [
      'Late Delivery',
      'Wrong Item',
      'Missing Item',
      'Payment Issue',
      'Rude Behaviour',
      'Other',
    ];
    String selected = types.first;
    final desc = TextEditingController();
    return showModalBottomSheet<Map<String, String>>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            20,
            20,
            20 + MediaQuery.of(ctx).viewInsets.bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'What is the problem?'.tr,
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final t in types)
                    ChoiceChip(
                      label: Text(t),
                      selected: selected == t,
                      selectedColor: const Color(0xFF1B5E20),
                      labelStyle: TextStyle(
                        color: selected == t ? Colors.white : Colors.black87,
                      ),
                      showCheckmark: false,
                      onSelected: (_) => setSheet(() => selected = t),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              TextField(
                controller: desc,
                maxLines: 3,
                decoration: InputDecoration(
                  hintText:
                      'Describe the issue (order number, what happened...)'.tr,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.redAccent,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: () => Navigator.pop(ctx, {
                    'type': selected,
                    'description': desc.text.trim(),
                  }),
                  child: Text(
                    'Open dispute'.tr,
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _startDisputeWithAdmin() async {
    if (currentUserId == null || _myRole == 'admin') return;

    try {
      final existing = await _supabase
          .from('disputes')
          .select('room_id')
          .eq('raised_by_id', currentUserId!)
          .neq('status', 'Resolved')
          .not('room_id', 'is', null)
          .limit(1);
      if ((existing as List).isNotEmpty) {
        final rid = existing.first['room_id'];
        Get.snackbar(
          'Dispute already open'.tr,
          'You already have an open dispute. Continue in that chat.'.tr,
        );
        Get.to(
          () => ChatScreen(
            roomId: rid is int ? rid : int.parse(rid.toString()),
            title: 'Dispute with Admin'.tr,
          ),
        );
        return;
      }
    } catch (_) {
    }

    final details = await _askDisputeDetails();
    if (details == null) return;

    final adminRows =
        await _supabase.from('users').select('id').eq('role', 'admin').limit(1)
            as List;
    if (adminRows.isEmpty) {
      Get.snackbar('Error'.tr, 'No admin found.'.tr);
      return;
    }
    final adminId = adminRows.first['id'];

    try {
      final room = await _supabase
          .from('chat_rooms')
          .insert({'user1_id': currentUserId, 'user2_id': adminId})
          .select('id')
          .single();

      await _supabase.from('chat_participants').insert([
        {'room_id': room['id'], 'user_id': currentUserId},
        {'room_id': room['id'], 'user_id': adminId},
      ]);

      final roleLabel = '${_myRole[0].toUpperCase()}${_myRole.substring(1)}';
      await _supabase.from('disputes').insert({
        'type': details['type'],
        'by': roleLabel,
        'status': 'Open',
        'raised_by_id': currentUserId,
        'room_id': room['id'],
        'description': details['description'],
      });

      await NotificationController.sendNotification(
        userId: adminId,
        title: 'New dispute'.tr,
        message: '${details['type']} raised by a $roleLabel.',
      );

      Get.to(() => ChatScreen(roomId: room['id'], title: 'Dispute with Admin'.tr));
      _fetchRooms();
    } on PostgrestException catch (e) {
      Get.snackbar(
        'Could not open dispute'.tr,
        e.message.contains('room_id') || e.message.contains('raised_by_id')
            ? 'Database not updated yet. Run admin_02_disputes.sql in Supabase.'
            : e.message,
      );
    } catch (e) {
      Get.snackbar('Could not open dispute'.tr, e.toString());
    }
  }

  String _formatTime(String isoString) {
    if (isoString.isEmpty) return '';
    try {
      final dt = DateTime.parse(isoString).toLocal();
      final now = DateTime.now();
      final diff = now.difference(dt);
      if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
      if (diff.inHours < 24) return '${diff.inHours}h ago';
      return '${diff.inDays}d ago';
    } catch (_) {
      return '';
    }
  }

  // ── Look: same light mint/peach scheme as the customer home page ──
  static const _green = Color(0xFF1E7A4C);
  static const _red = Color(0xFFD64545);
  static const _avatarTints = [Color(0xFFFFDCC8), Color(0xFFD3EEDC), Color(0xFFFBDCE0), Color(0xFFDDF0E5)];

  bool get _dark => Get.isDarkMode;
  Color get _text => _dark ? const Color(0xFFE5EEE8) : const Color(0xFF10231A);
  Color get _sub => _dark ? const Color(0xFFADBCB1) : const Color(0xFF5F6F66);
  Color get _card => _dark ? ThemeColors.card : Colors.white.withValues(alpha: 0.88);

  BoxDecoration _cardDeco({double radius = 18}) => BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: _dark ? Colors.white10 : Colors.white),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: _dark ? 0.20 : 0.05),
            blurRadius: 14,
            offset: const Offset(0, 5),
          ),
        ],
      );

  Widget _header() {
    final canPop = Navigator.of(context).canPop();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: SizedBox(
        height: 44,
        child: Stack(
          alignment: Alignment.center,
          children: [
            if (canPop)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: Material(
                  color: _card,
                  borderRadius: BorderRadius.circular(14),
                  elevation: 0,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () => Navigator.of(context).maybePop(),
                    child: SizedBox(
                      width: 40,
                      height: 40,
                      child: Icon(Icons.arrow_back_ios_new_rounded, size: 17, color: _text),
                    ),
                  ),
                ),
              ),
            Text(
              'Inbox'.tr,
              style: TextStyle(color: _text, fontWeight: FontWeight.w800, fontSize: 19),
            ),
          ],
        ),
      ),
    );
  }

  Widget _helpCard() {
    final isAdmin = _myRole == 'admin';
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      padding: const EdgeInsets.all(14),
      decoration: _cardDeco(radius: 22),
      child: Column(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: _green.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(Icons.headset_mic_outlined, size: 20, color: _green),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isAdmin ? 'Conversations'.tr : 'Need help?'.tr,
                      style: TextStyle(color: _text, fontWeight: FontWeight.w800, fontSize: 15),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      isAdmin
                          ? 'Your conversations with users are listed below.'.tr
                          : 'Open a dispute with the Admin or view your active chats below.'.tr,
                      style: TextStyle(color: _sub, fontSize: 12.5, height: 1.35),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (!isAdmin) ...[
            const SizedBox(height: 12),
            Material(
              color: _red.withValues(alpha: _dark ? 0.18 : 0.08),
              borderRadius: BorderRadius.circular(14),
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: _startDisputeWithAdmin,
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: _red.withValues(alpha: 0.22)),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.gavel_rounded, size: 18, color: _red),
                      const SizedBox(width: 8),
                      Text(
                        'Open Dispute with Admin'.tr,
                        style: const TextStyle(color: _red, fontWeight: FontWeight.w700, fontSize: 14),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _chatsHeader() {
    final n = _enrichedRooms.length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
      child: Row(
        children: [
          Text('Chats'.tr, style: TextStyle(color: _text, fontWeight: FontWeight.w800, fontSize: 17)),
          const Spacer(),
          if (!isLoading)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: _green.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                n == 1 ? '1 chat' : '$n chats',
                style: const TextStyle(color: _green, fontWeight: FontWeight.w700, fontSize: 12),
              ),
            ),
        ],
      ),
    );
  }

  Widget _roomTile(Map<String, dynamic> room, int index) {
    final name = (room['other_name'] ?? 'User').toString();
    final initial = name.isNotEmpty ? name[0].toUpperCase() : '?';
    final photo = (room['other_photo'] ?? '').toString();
    final role = (room['other_role'] ?? '').toString().trim();
    final hasMessages = room['has_messages'] ?? true;
    final time = _formatTime((room['last_time'] ?? '').toString());
    final tint = _avatarTints[index % _avatarTints.length];

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () => Get.to(() => ChatScreen(roomId: room['room_id'], title: name)),
          child: Ink(
            padding: const EdgeInsets.all(12),
            decoration: _cardDeco(),
            child: Row(
              children: [
                photo.isNotEmpty
                    ? UserAvatar(imageUrl: photo, name: initial, size: 46)
                    : Container(
                        width: 46,
                        height: 46,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: _dark ? Color.lerp(tint, Colors.black, 0.6) : tint,
                          shape: BoxShape.circle,
                        ),
                        child: Text(
                          initial,
                          style: const TextStyle(color: _green, fontWeight: FontWeight.w800, fontSize: 17),
                        ),
                      ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: _text, fontWeight: FontWeight.w700, fontSize: 15),
                            ),
                          ),
                          if (role.isNotEmpty) ...[
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                              decoration: BoxDecoration(
                                color: _green.withValues(alpha: 0.10),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                role.toUpperCase(),
                                style: const TextStyle(
                                  color: _green,
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.4,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        (room['last_message'] ?? '').toString(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: _sub,
                          fontSize: 13,
                          fontStyle: hasMessages == false ? FontStyle.italic : FontStyle.normal,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    if (time.isNotEmpty)
                      Text(time, style: TextStyle(color: _sub, fontSize: 11)),
                    const SizedBox(height: 6),
                    Icon(Icons.chevron_right_rounded, size: 20, color: _sub),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _dark ? ThemeColors.bg : const Color(0xFFF4F8F5),
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: _dark
              ? null
              : const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xFFE3F3E8), Color(0xFFF8FBF8), Color(0xFFFCE7DE)],
                  stops: [0.0, 0.5, 1.0],
                ),
        ),
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _header(),
              _helpCard(),
              _chatsHeader(),
              Expanded(
                child: isLoading
                    ? const Center(child: CircularProgressIndicator(color: _green))
                    : _enrichedRooms.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.chat_bubble_outline, size: 56, color: _sub.withValues(alpha: 0.4)),
                            const SizedBox(height: 12),
                            Text('No active chats.'.tr, style: TextStyle(color: _sub)),
                          ],
                        ),
                      )
                    : RefreshIndicator(
                        color: _green,
                        onRefresh: _fetchRooms,
                        child: ListView.builder(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
                          itemCount: _enrichedRooms.length,
                          itemBuilder: (context, index) => _roomTile(_enrichedRooms[index], index),
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
