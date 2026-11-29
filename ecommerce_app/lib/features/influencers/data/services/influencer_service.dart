import 'package:ecommerce_app/core/supabase/supabase_service_base.dart';

class InfluencerRecord {
  final String id;
  final String name;
  final String? email;
  final String? phone;
  final String status;

  const InfluencerRecord({
    required this.id,
    required this.name,
    this.email,
    this.phone,
    required this.status,
  });

  factory InfluencerRecord.fromJson(Map<String, dynamic> json) {
    return InfluencerRecord(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      email: (json['email'] ?? '').toString().trim().isEmpty
          ? null
          : (json['email'] ?? '').toString().trim(),
      phone: (json['phone'] ?? '').toString().trim().isEmpty
          ? null
          : (json['phone'] ?? '').toString().trim(),
      status: (json['status'] ?? 'active').toString(),
    );
  }
}

class InfluencerService extends SupabaseServiceBase {
  InfluencerService(super.client);

  Future<void> _requireAdminAccess() async {
    await requireAdminAccess();
  }

  Future<void> _logAdminActivity({
    required String action,
    required String entity,
    required String entityId,
    String? message,
  }) async {
    final adminId = client.auth.currentUser?.id;
    if (adminId == null) return;

    try {
      await client.from('admin_logs').insert({
        'admin_id': adminId,
        'action': action,
        'entity': entity,
        'entity_id': entityId,
        if (message != null && message.trim().isNotEmpty) 'message': message,
      });
    } catch (_) {
      // Logging must never break the primary influencer flow.
    }
  }

  Future<List<InfluencerRecord>> fetchInfluencers() async {
    await _requireAdminAccess();
    try {
      final rows = await client
          .from('influencers')
          .select()
          .order('created_at', ascending: false);
      return (rows as List)
          .map((row) => InfluencerRecord.fromJson(Map<String, dynamic>.from(row as Map)))
          .toList();
    } catch (_) {
      return const <InfluencerRecord>[];
    }
  }

  Future<void> saveInfluencer({
    required String name,
    String? email,
    String? phone,
    String status = 'active',
  }) async {
    await _requireAdminAccess();
    final normalizedName = name.trim();
    if (normalizedName.isEmpty) {
      throw const FormatException('Influencer name is required.');
    }

    if (!['active', 'inactive', 'blocked'].contains(status)) {
      throw const FormatException('Invalid influencer status.');
    }

    final inserted = await client
        .from('influencers')
        .insert({
          'name': normalizedName,
          'email': email?.trim().isNotEmpty == true ? email!.trim() : null,
          'phone': phone?.trim().isNotEmpty == true ? phone!.trim() : null,
          'status': status,
        })
        .select('id')
        .single();
    final createdId = (inserted['id'] ?? '').toString();
    if (createdId.isNotEmpty) {
      await _logAdminActivity(
        action: 'influencer_created',
        entity: 'influencer',
        entityId: createdId,
        message: 'Created influencer $normalizedName',
      );
    }
  }

  Future<void> updateInfluencer({
    required String id,
    required String name,
    String? email,
    String? phone,
    String status = 'active',
  }) async {
    await _requireAdminAccess();
    final normalizedName = name.trim();
    if (normalizedName.isEmpty) {
      throw const FormatException('Influencer name is required.');
    }

    if (!['active', 'inactive', 'blocked'].contains(status)) {
      throw const FormatException('Invalid influencer status.');
    }

    final updated = await client
        .from('influencers')
        .update({
          'name': normalizedName,
          'email': email?.trim().isNotEmpty == true ? email!.trim() : null,
          'phone': phone?.trim().isNotEmpty == true ? phone!.trim() : null,
          'status': status,
        })
        .eq('id', id)
        .select('id')
        .single();
    final updatedId = (updated['id'] ?? id).toString();
    await _logAdminActivity(
      action: 'influencer_updated',
      entity: 'influencer',
      entityId: updatedId,
      message: 'Updated influencer $normalizedName',
    );
  }

  Future<void> deleteInfluencer(String id) async {
    await _requireAdminAccess();
    await client.from('influencers').delete().eq('id', id);
    await _logAdminActivity(
      action: 'influencer_deleted',
      entity: 'influencer',
      entityId: id,
      message: 'Deleted influencer $id',
    );
  }
}
