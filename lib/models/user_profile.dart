import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// بيانات صفحة المستخدم
class UserProfile {
  const UserProfile({
    required this.id,
    required this.name,
    required this.handle,
    required this.bio,
    required this.followers,
    required this.following,
    required this.posts,
    this.avatarUrl,
    this.coverUrl,
    this.location,
    this.website,
    this.joined,
    this.verified = false,
    this.followsYou = false,
    this.isFollowing = false,
    this.isBlocked = false,
    this.blockedMe = false,
    this.rating = 1000,
    this.matchesCount = 0,
    this.wins = 0,
    this.losses = 0,
    this.countryCode,
    this.regionCode,
    this.isTester = false,
  });

  final String id;
  final String name;
  final String handle;
  final String bio;
  final int followers;
  final int following;
  final int posts;
  final String? avatarUrl;
  final String? coverUrl;
  final String? location;
  final String? website;
  final String? joined;
  final bool verified;
  final bool followsYou;
  final bool isFollowing;
  final bool isBlocked;
  final bool blockedMe;

  /// المواجهات
  final int rating;
  final int matchesCount;
  final int wins;
  final int losses;

  /// الدولة والمنطقة
  final String? countryCode;
  final String? regionCode;

  /// حساب اختبار — بلا حد يومي
  final bool isTester;

  /// علم الدولة من رمزها (SA ← 🇸🇦)
  String get flag {
    final c = countryCode;
    if (c == null || c.length != 2) return '🏳️';
    return String.fromCharCodes(
      c.toUpperCase().codeUnits.map((u) => 0x1F1E6 + u - 65),
    );
  }

  String get initial => name.isEmpty ? '؟' : name.characters.first;

  String? get websiteUrl {
    final w = website?.trim();
    if (w == null || w.isEmpty) return null;
    if (w.startsWith('http://') || w.startsWith('https://')) return w;
    return 'https://$w';
  }

  String? get websiteLabel {
    final w = website?.trim();
    if (w == null || w.isEmpty) return null;
    return w
        .replaceFirst('https://', '')
        .replaceFirst('http://', '')
        .replaceFirst(RegExp(r'/$'), '');
  }

  Color get avatarSeed {
    const palette = [
      AppColors.brand,
      AppColors.reshare,
      AppColors.blue,
      AppColors.like,
    ];
    return palette[handle.hashCode.abs() % palette.length];
  }

  static String formatCount(int n) {
    if (n < 1000) return '$n';
    if (n < 10000) {
      final s = n.toString();
      return '${s.substring(0, s.length - 3)},${s.substring(s.length - 3)}';
    }
    final v = (n / 1000).toStringAsFixed(1).replaceAll('.0', '');
    return '$v ألف';
  }

  UserProfile copyWith({
    String? name,
    String? handle,
    String? bio,
    String? location,
    String? website,
    String? avatarUrl,
    String? coverUrl,
    bool? isFollowing,
    bool? isBlocked,
    bool? blockedMe,
    int? followers,
    int? rating,
  }) =>
      UserProfile(
        id: id,
        name: name ?? this.name,
        handle: handle ?? this.handle,
        bio: bio ?? this.bio,
        followers: followers ?? this.followers,
        following: following,
        posts: posts,
        avatarUrl: avatarUrl ?? this.avatarUrl,
        coverUrl: coverUrl ?? this.coverUrl,
        location: location ?? this.location,
        website: website ?? this.website,
        joined: joined,
        verified: verified,
        followsYou: followsYou,
        isFollowing: isFollowing ?? this.isFollowing,
        isBlocked: isBlocked ?? this.isBlocked,
        blockedMe: blockedMe ?? this.blockedMe,
        rating: rating ?? this.rating,
        matchesCount: matchesCount,
        wins: wins,
        losses: losses,
        countryCode: countryCode,
        regionCode: regionCode,
        isTester: isTester,
      );

  factory UserProfile.fromMap(Map<String, dynamic> map) => UserProfile(
        id: map['id']?.toString() ?? '',
        name: map['name'] as String? ?? '',
        handle: map['handle'] as String? ?? '',
        bio: map['bio'] as String? ?? '',
        followers: (map['followers'] as num?)?.toInt() ?? 0,
        following: (map['following'] as num?)?.toInt() ?? 0,
        posts: (map['posts'] as num?)?.toInt() ?? 0,
        avatarUrl: map['avatar_url'] as String?,
        coverUrl: map['cover_url'] as String?,
        location: map['location'] as String?,
        website: map['website'] as String?,
        joined: map['joined'] as String?,
        verified: map['verified'] as bool? ?? false,
        followsYou: map['follows_you'] as bool? ?? false,
        isFollowing: map['is_following'] as bool? ?? false,
        isBlocked: map['is_blocked'] as bool? ?? false,
        blockedMe: map['blocked_me'] as bool? ?? false,
        rating: (map['rating'] as num?)?.toInt() ?? 1000,
        matchesCount: (map['matches_count'] as num?)?.toInt() ?? 0,
        wins: (map['wins'] as num?)?.toInt() ?? 0,
        losses: (map['losses'] as num?)?.toInt() ?? 0,
        countryCode: map['country_code']?.toString(),
        regionCode: map['region_code']?.toString(),
        isTester: map['is_tester'] as bool? ?? false,
      );
}
