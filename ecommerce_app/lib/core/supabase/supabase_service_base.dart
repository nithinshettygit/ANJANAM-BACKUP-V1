import 'package:supabase_flutter/supabase_flutter.dart';

import '../errors/app_exception.dart' as app_exceptions;

/// Base class for all services that perform Supabase calls.
abstract class SupabaseServiceBase {
  final SupabaseClient client;

  const SupabaseServiceBase(this.client);

  String? normalizeRole(Object? value) {
    return value?.toString().trim().toLowerCase();
  }

  Future<void> requireAdminAccess() async {
    final user = client.auth.currentUser;
    if (user == null) {
      throw const app_exceptions.AuthException(
        'Sign in required to access admin features.',
      );
    }

    try {
      final profile = await client
          .from('profiles')
          .select('role')
          .eq('id', user.id)
          .maybeSingle();
      final role = normalizeRole(profile?['role']);
      if (role != 'admin' && role != 'super_admin') {
        throw const app_exceptions.AuthException('Admin role required.');
      }
    } catch (e) {
      if (e is app_exceptions.AuthException) {
        rethrow;
      }
      throw const app_exceptions.AuthException('Admin role required.');
    }
  }

  Future<void> requireSuperAdminAccess() async {
    final user = client.auth.currentUser;
    if (user == null) {
      throw const app_exceptions.AuthException(
        'Sign in required to access super admin features.',
      );
    }

    try {
      final profile = await client
          .from('profiles')
          .select('role')
          .eq('id', user.id)
          .maybeSingle();
      final role = normalizeRole(profile?['role']);
      if (role != 'super_admin') {
        throw const app_exceptions.AuthException('Super admin role required.');
      }
    } catch (e) {
      if (e is app_exceptions.AuthException) {
        rethrow;
      }
      throw const app_exceptions.AuthException('Super admin role required.');
    }
  }

  Future<T> guard<T>(Future<T> Function() action) async {
    try {
      return await action();
    } catch (e) {
      // Keep error handling centralized; controllers/UI should never inspect raw Supabase errors.
      throw app_exceptions.RepositoryException(e.toString());
    }
  }
}

