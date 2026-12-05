import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../controllers/current_user_controller.dart';
import 'app_network_image.dart';

class UserAvatar extends StatelessWidget {
  final String? imageUrl;
  final String name;
  final double size;
  final Color background;
  final Color foreground;
  final BoxBorder? border;

  const UserAvatar({
    super.key,
    required this.imageUrl,
    required this.name,
    this.size = 44,
    this.background = const Color(0xFFE6F2E8),
    this.foreground = const Color(0xFF1B5E20),
    this.border,
  });

  static String initialOf(String name) {
    final t = name.trim();
    return t.isEmpty ? '?' : t.characters.first.toUpperCase();
  }

  static bool isUsableUrl(String? url) {
    final u = (url ?? '').trim();
    return u.startsWith('http://') || u.startsWith('https://');
  }

  @override
  Widget build(BuildContext context) {
    final fallback = Container(
      color: background,
      alignment: Alignment.center,
      child: Text(
        initialOf(name),
        style: TextStyle(color: foreground, fontWeight: FontWeight.w800, fontSize: size * 0.42),
      ),
    );
    final url = (imageUrl ?? '').trim();
    return Semantics(
      image: true,
      label: name.trim().isEmpty ? 'Profile picture' : '$name profile picture',
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(shape: BoxShape.circle, border: border),
        child: ClipOval(
          child: isUsableUrl(url)
              ? AppNetworkImage(
                  key: ValueKey('avatar_$url'),
                  imageUrl: url,
                  width: size,
                  height: size,
                  memCacheWidth: (size * 3).round(),
                  fit: BoxFit.cover,
                  placeholder: (_, __) => fallback,
                  errorWidget: (_, __, ___) => fallback,
                )
              : fallback,
        ),
      ),
    );
  }
}

class MyAvatar extends StatelessWidget {
  final double size;
  final String fallbackName;
  final Color background;
  final Color foreground;
  final BoxBorder? border;

  const MyAvatar({
    super.key,
    this.size = 44,
    this.fallbackName = '',
    this.background = const Color(0xFFE6F2E8),
    this.foreground = const Color(0xFF1B5E20),
    this.border,
  });

  @override
  Widget build(BuildContext context) {
    final me = CurrentUserController.to;
    Future.microtask(me.ensureLoaded);
    return Obx(() => UserAvatar(
          imageUrl: me.profileImage.value,
          name: me.name.value.isNotEmpty ? me.name.value : fallbackName,
          size: size,
          background: background,
          foreground: foreground,
          border: border,
        ));
  }
}
