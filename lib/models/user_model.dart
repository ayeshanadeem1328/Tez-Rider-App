class UserModel {
  final String id;
  final String name;
  final String email;
  final String? phone;
  final String role;
  final String verificationStatus;
  final String? profileImage;
  final String? cnic;
  final String? cnicImageUrl;
  final String? rejectionReason;
  final String? cnicFrontPath;
  final String? cnicBackPath;
  final bool isBlocked;
  final String? blockedReason;

  UserModel({
    required this.id,
    required this.name,
    required this.email,
    this.phone,
    required this.role,
    required this.verificationStatus,
    this.profileImage,
    this.cnic,
    this.cnicImageUrl,
    this.rejectionReason,
    this.cnicFrontPath,
    this.cnicBackPath,
    this.isBlocked = false,
    this.blockedReason,
  });

  factory UserModel.fromJson(Map<String, dynamic> json) {
    return UserModel(
      id: json['id']?.toString() ?? '',
      name: json['name'] ?? 'Unknown',
      email: json['email'] ?? '',
      phone: json['phone'],
      role: json['role'] ?? 'customer',
      verificationStatus: json['verification_status'] ?? 'pending',
      profileImage: json['profile_image'],
      cnic: json['cnic'],
      cnicImageUrl: json['cnic_image_url'],
      rejectionReason: json['rejection_reason'],
      cnicFrontPath: json['cnic_front_path'],
      cnicBackPath: json['cnic_back_path'],
      isBlocked: json['is_blocked'] == true,
      blockedReason: json['blocked_reason'],
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'email': email,
      'phone': phone,
      'role': role,
      'verification_status': verificationStatus,
      'profile_image': profileImage,
      'cnic': cnic,
      'cnic_image_url': cnicImageUrl,
      'rejection_reason': rejectionReason,
      'cnic_front_path': cnicFrontPath,
      'cnic_back_path': cnicBackPath,
      'is_blocked': isBlocked,
      'blocked_reason': blockedReason,
    };
  }

  UserModel copyWith({
    String? id,
    String? name,
    String? email,
    String? phone,
    String? role,
    String? verificationStatus,
    String? profileImage,
    String? cnic,
    String? cnicImageUrl,
    String? rejectionReason,
    String? cnicFrontPath,
    String? cnicBackPath,
    bool? isBlocked,
    String? blockedReason,
  }) {
    return UserModel(
      id: id ?? this.id,
      name: name ?? this.name,
      email: email ?? this.email,
      phone: phone ?? this.phone,
      role: role ?? this.role,
      verificationStatus: verificationStatus ?? this.verificationStatus,
      profileImage: profileImage ?? this.profileImage,
      cnic: cnic ?? this.cnic,
      cnicImageUrl: cnicImageUrl ?? this.cnicImageUrl,
      rejectionReason: rejectionReason ?? this.rejectionReason,
      cnicFrontPath: cnicFrontPath ?? this.cnicFrontPath,
      cnicBackPath: cnicBackPath ?? this.cnicBackPath,
      isBlocked: isBlocked ?? this.isBlocked,
      blockedReason: blockedReason ?? this.blockedReason,
    );
  }

  bool get hasCnicImages =>
      ((cnicFrontPath ?? '').isNotEmpty || (cnicImageUrl ?? '').isNotEmpty) &&
      (cnicBackPath ?? '').isNotEmpty;
}