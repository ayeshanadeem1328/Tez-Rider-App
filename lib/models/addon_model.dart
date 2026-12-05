class AddonOption {
  final String id;
  final String groupId;
  final String name;
  final double price;
  final bool isAvailable;
  final String? imageUrl;

  AddonOption({
    required this.id,
    required this.groupId,
    required this.name,
    required this.price,
    this.isAvailable = true,
    this.imageUrl,
  });

  factory AddonOption.fromJson(Map<String, dynamic> json) {
    return AddonOption(
      id: (json['id'] ?? '').toString(),
      groupId: (json['group_id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      price: json['price'] is num
          ? (json['price'] as num).toDouble()
          : double.tryParse(json['price']?.toString() ?? '0') ?? 0.0,
      isAvailable: json['is_available'] ?? true,
      imageUrl: json['image_url'] as String?,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'group_id': groupId,
      'name': name,
      'price': price,
      'is_available': isAvailable,
      'image_url': imageUrl,
    };
  }

  AddonOption copyWith({
    String? id,
    String? groupId,
    String? name,
    double? price,
    bool? isAvailable,
    String? imageUrl,
  }) {
    return AddonOption(
      id: id ?? this.id,
      groupId: groupId ?? this.groupId,
      name: name ?? this.name,
      price: price ?? this.price,
      isAvailable: isAvailable ?? this.isAvailable,
      imageUrl: imageUrl ?? this.imageUrl,
    );
  }
}

class AddonGroup {
  final String id;
  final String vendorId;
  final String name;
  final String description;
  final bool isRequired;
  final int minSelections;
  final int maxSelections;
  final bool isActive;
  final List<AddonOption> options;

  AddonGroup({
    required this.id,
    required this.vendorId,
    required this.name,
    this.description = '',
    this.isRequired = false,
    this.minSelections = 0,
    this.maxSelections = 1,
    this.isActive = true,
    this.options = const [],
  });

  factory AddonGroup.fromJson(Map<String, dynamic> json, {List<AddonOption>? options}) {
    return AddonGroup(
      id: (json['id'] ?? '').toString(),
      vendorId: (json['vendor_id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      description: (json['description'] ?? '').toString(),
      isRequired: json['is_required'] ?? false,
      minSelections: (json['min_selections'] as num?)?.toInt() ?? 0,
      maxSelections: (json['max_selections'] as num?)?.toInt() ?? 1,
      isActive: json['is_active'] ?? true,
      options: options ??
          ((json['options'] as List?)
                  ?.map((o) => AddonOption.fromJson(Map<String, dynamic>.from(o)))
                  .toList() ??
              []),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'vendor_id': vendorId,
      'name': name,
      'description': description,
      'is_required': isRequired,
      'min_selections': minSelections,
      'max_selections': maxSelections,
      'is_active': isActive,
      'options': options.map((o) => o.toJson()).toList(),
    };
  }

  AddonGroup copyWith({
    String? id,
    String? vendorId,
    String? name,
    String? description,
    bool? isRequired,
    int? minSelections,
    int? maxSelections,
    bool? isActive,
    List<AddonOption>? options,
  }) {
    return AddonGroup(
      id: id ?? this.id,
      vendorId: vendorId ?? this.vendorId,
      name: name ?? this.name,
      description: description ?? this.description,
      isRequired: isRequired ?? this.isRequired,
      minSelections: minSelections ?? this.minSelections,
      maxSelections: maxSelections ?? this.maxSelections,
      isActive: isActive ?? this.isActive,
      options: options ?? this.options,
    );
  }
}

class SelectedAddon {
  final String optionId;
  final String groupId;
  final String groupName;
  final String name;
  final double price;
  int qty;

  SelectedAddon({
    required this.optionId,
    required this.groupId,
    required this.groupName,
    required this.name,
    required this.price,
    this.qty = 1,
  });

  factory SelectedAddon.fromJson(Map<String, dynamic> json) {
    return SelectedAddon(
      optionId: (json['option_id'] ?? json['id'] ?? '').toString(),
      groupId: (json['group_id'] ?? '').toString(),
      groupName: (json['group_name'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      price: json['price'] is num
          ? (json['price'] as num).toDouble()
          : double.tryParse(json['price']?.toString() ?? '0') ?? 0.0,
      qty: (json['qty'] as num?)?.toInt() ?? 1,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'option_id': optionId,
      'group_id': groupId,
      'group_name': groupName,
      'name': name,
      'price': price,
      'qty': qty,
    };
  }

  SelectedAddon copyWith({
    String? optionId,
    String? groupId,
    String? groupName,
    String? name,
    double? price,
    int? qty,
  }) {
    return SelectedAddon(
      optionId: optionId ?? this.optionId,
      groupId: groupId ?? this.groupId,
      groupName: groupName ?? this.groupName,
      name: name ?? this.name,
      price: price ?? this.price,
      qty: qty ?? this.qty,
    );
  }
}
