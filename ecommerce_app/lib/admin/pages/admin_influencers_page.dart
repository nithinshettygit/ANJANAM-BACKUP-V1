import 'package:ecommerce_app/core/supabase/supabase_client_provider.dart';
import 'package:ecommerce_app/features/influencers/data/services/influencer_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class AdminInfluencersPage extends ConsumerWidget {
  const AdminInfluencersPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final service = InfluencerService(ref.watch(supabaseClientProvider));
    return FutureBuilder<List<InfluencerRecord>>(
      future: service.fetchInfluencers(),
      builder: (context, snapshot) {
        final items = snapshot.data ?? const <InfluencerRecord>[];
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }

        return Scaffold(
          appBar: AppBar(
            automaticallyImplyLeading: false,
            title: const Text('Influencers'),
            actions: [
              IconButton(
                tooltip: 'Add influencer',
                onPressed: () => _showCreateDialog(context, ref),
                icon: const Icon(Icons.person_add_alt_1_outlined),
              ),
              IconButton(
                tooltip: 'Refresh',
                onPressed: () => ref.invalidate(supabaseClientProvider),
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: items.isEmpty
                ? const Center(child: Text('No influencers configured yet.'))
                : ListView.builder(
                    itemCount: items.length,
                    itemBuilder: (context, index) {
                      final influencer = items[index];
                      return Card(
                        margin: const EdgeInsets.only(bottom: 12),
                        child: ListTile(
                          title: Text(influencer.name),
                          subtitle: Text(
                            '${influencer.email ?? 'No email'} • ${influencer.phone ?? 'No phone'}',
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Chip(
                                label: Text(influencer.status),
                                backgroundColor: influencer.status == 'active'
                                    ? Colors.green.shade100
                                    : Colors.grey.shade200,
                              ),
                              const SizedBox(width: 8),
                              IconButton(
                                tooltip: 'Edit influencer',
                                onPressed: () => _showCreateDialog(
                                  context,
                                  ref,
                                  existing: influencer,
                                ),
                                icon: const Icon(Icons.edit_outlined),
                              ),
                              IconButton(
                                tooltip: 'Delete influencer',
                                onPressed: () => _confirmDeleteInfluencer(
                                  context,
                                  ref,
                                  influencer,
                                ),
                                icon: const Icon(Icons.delete_outline),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        );
      },
    );
  }

  Future<void> _confirmDeleteInfluencer(
    BuildContext context,
    WidgetRef ref,
    InfluencerRecord influencer,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete influencer'),
        content: Text('Delete ${influencer.name}? This cannot be undone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    try {
      await InfluencerService(ref.read(supabaseClientProvider))
          .deleteInfluencer(influencer.id);
      if (!context.mounted) return;
      ref.invalidate(supabaseClientProvider);
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString())),
      );
    }
  }

  Future<void> _showCreateDialog(
    BuildContext context,
    WidgetRef ref, {
    InfluencerRecord? existing,
  }) async {
    final service = InfluencerService(ref.read(supabaseClientProvider));
    final formKey = GlobalKey<FormState>();
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final emailCtrl = TextEditingController(text: existing?.email ?? '');
    final phoneCtrl = TextEditingController(text: existing?.phone ?? '');
    final statusCtrl = ValueNotifier<String>(existing?.status ?? 'active');

    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(existing == null ? 'Add influencer' : 'Edit influencer'),
          content: SizedBox(
            width: 420,
            child: Form(
              key: formKey,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextFormField(
                      controller: nameCtrl,
                      decoration: const InputDecoration(labelText: 'Name'),
                      validator: (value) => (value ?? '').trim().isEmpty ? 'Enter a name' : null,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: emailCtrl,
                      decoration: const InputDecoration(labelText: 'Email (optional)'),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: phoneCtrl,
                      decoration: const InputDecoration(labelText: 'Phone (optional)'),
                    ),
                    const SizedBox(height: 12),
                    ValueListenableBuilder<String>(
                      valueListenable: statusCtrl,
                      builder: (context, status, _) {
                        return DropdownButtonFormField<String>(
                          initialValue: status,
                          decoration: const InputDecoration(labelText: 'Status'),
                          items: const [
                            DropdownMenuItem(value: 'active', child: Text('Active')),
                            DropdownMenuItem(value: 'inactive', child: Text('Inactive')),
                            DropdownMenuItem(value: 'blocked', child: Text('Blocked')),
                          ],
                          onChanged: (value) => statusCtrl.value = value ?? status,
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () async {
                if (!formKey.currentState!.validate()) return;

                try {
                  if (existing != null) {
                    await service.updateInfluencer(
                      id: existing.id,
                      name: nameCtrl.text,
                      email: emailCtrl.text,
                      phone: phoneCtrl.text,
                      status: statusCtrl.value,
                    );
                  } else {
                    await service.saveInfluencer(
                      name: nameCtrl.text,
                      email: emailCtrl.text,
                      phone: phoneCtrl.text,
                      status: statusCtrl.value,
                    );
                  }
                  if (!dialogContext.mounted) return;
                  Navigator.of(dialogContext).pop();
                  ref.invalidate(supabaseClientProvider);
                } catch (e) {
                  if (!dialogContext.mounted) return;
                  ScaffoldMessenger.of(dialogContext).showSnackBar(
                    SnackBar(content: Text(e.toString())),
                  );
                }
              },
              child: const Text('Save'),
            ),
          ],
        );
      },
    );
  }
}
