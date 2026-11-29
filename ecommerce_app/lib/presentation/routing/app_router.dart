import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/config/auth_redirect_config.dart';
import '../../admin/pages/admin_shell_page.dart';
import '../../admin/pages/order_details_page.dart';
import '../../admin/pages/user_details_page.dart';
import '../pages/backend_debug_page.dart';
import '../pages/catalog_page.dart';
import '../utils/storefront_category_slug.dart';
import '../pages/cart_page.dart';
import '../pages/checkout_page.dart';
import '../pages/customer_details_page.dart';
import '../pages/login_page.dart';
import '../pages/account_restricted_page.dart';
import '../pages/auth_choice_page.dart';
import '../pages/phone_login_page.dart';
import '../pages/main_shell.dart';
import '../pages/more_page.dart';
import '../pages/music_page.dart';
import '../pages/order_details_page.dart';
import '../pages/order_history_page.dart';
import '../pages/order_success_page.dart';
import '../pages/profile_page.dart';
import '../pages/notifications_page.dart';
import '../pages/product_details_page.dart';
import '../../features/search/pages/product_search_page.dart';
import '../pages/email_confirmation_callback_page.dart';
import '../pages/signup_page.dart';
import '../pages/update_password_page.dart';
import '../pages/videos_page.dart';
import '../../features/articles/pages/articles_page.dart';
import '../../features/articles/pages/article_detail_page.dart';
import '../../features/videos/pages/video_player_page.dart';
import '../../features/videos/providers/videos_providers.dart';
import '../pages/wishlist_page.dart';
import '../pages/write_review_page.dart';
import '../pages/request_return_page.dart';
import 'auth_guard.dart';
import '../pages/order_invoice_deeplink_page.dart';
import '../../features/order_history/domain/entities/order.dart';
import '../../core/web/web_seo.dart';
import 'route_query.dart';

/// Strips `?query` and a trailing `/` from route names (Flutter web passes `/auth/callback?code=...`).
String? _routePathOnly(String? name) {
  if (name == null || name.isEmpty) return name;
  final q = name.indexOf('?');
  var path = q < 0 ? name : name.substring(0, q);
  if (path.length > 1 && path.endsWith('/')) {
    path = path.substring(0, path.length - 1);
  }
  return path;
}

/// Admin routes: no interactive edge-swipe-to-pop (avoids leaving admin accidentally on iOS/macOS).
class _AdminMaterialPageRoute<T> extends MaterialPageRoute<T> {
  _AdminMaterialPageRoute({
    required super.builder,
    super.settings,
  });

  @override
  bool get popGestureEnabled => false;
}

Route<dynamic>? _tryProductsRoute(RouteSettings settings) {
  final name = settings.name;
  if (name == null) return null;
  if (name != '/products' && !name.startsWith('/products?')) {
    return null;
  }
  String? category;
  if (name.contains('?')) {
    final uri = Uri.parse('http://x$name');
    final raw = uri.queryParameters['category'];
    if (raw != null && raw.trim().isNotEmpty) {
      category = raw.trim();
    }
  }
  final args = settings.arguments;
  if (category == null && args is Map) {
    final c = args['category'];
    if (c is String && c.trim().isNotEmpty) {
      category = c.trim();
    }
  }
  category = normalizeStorefrontCategorySlug(category);
  var title = 'Products';
  if (args is Map) {
    final t = args['title'];
    if (t is String && t.trim().isNotEmpty) {
      title = t.trim();
    }
  }
  return _customerRoute(CatalogPage(title: title, category: category));
}

Route<dynamic>? _tryAdminOrderDetailsPathRoute(RouteSettings settings) {
  final name = settings.name;
  if (name == null || name.isEmpty) return null;
  final pathOnly = _routePathOnly(name);
  if (pathOnly == null || !pathOnly.startsWith('/admin/orders/details/'))
    return null;
  final tail = pathOnly.substring('/admin/orders/details/'.length).trim();
  if (tail.isEmpty) return null;
  final orderId = Uri.decodeComponent(tail);
  if (orderId.isEmpty) return null;
  final uri = Uri.parse('http://placeholder$name');
  final focus = uri.queryParameters['focusShipment'] == '1' ||
      uri.queryParameters['focusShipment'] == 'true';
  return _AdminMaterialPageRoute<void>(
    settings: settings,
    builder: (_) => AdminOrderDetailsPage(
      orderId: orderId,
      focusShipmentDetails: focus,
    ),
  );
}

Route<dynamic>? _tryAdminUserDetailsPathRoute(RouteSettings settings) {
  final name = settings.name;
  if (name == null || name.isEmpty) return null;
  final pathOnly = _routePathOnly(name);
  if (pathOnly == null || !pathOnly.startsWith('/admin/users/details/'))
    return null;
  final tail = pathOnly.substring('/admin/users/details/'.length).trim();
  if (tail.isEmpty) return null;
  final userId = Uri.decodeComponent(tail);
  if (userId.isEmpty) return null;
  return _AdminMaterialPageRoute<void>(
    settings: settings,
    builder: (_) => AdminUserDetailsPage(userId: userId),
  );
}

class AppRouter {
  static Route<dynamic> onGenerateRoute(RouteSettings settings) {
    final productsRoute = _tryProductsRoute(settings);
    if (productsRoute != null) return productsRoute;
    final adminOrderDetailsRoute = _tryAdminOrderDetailsPathRoute(settings);
    if (adminOrderDetailsRoute != null) return adminOrderDetailsRoute;
    final adminUserDetailsRoute = _tryAdminUserDetailsPathRoute(settings);
    if (adminUserDetailsRoute != null) return adminUserDetailsRoute;
    final path = _routePathOnly(settings.name);
    // Shareable storefront URLs: {STOREFRONT_SHARE_BASE_URL}/product/<id> (default: anjanam.store)
    if (path != null && path.startsWith('/product/')) {
      final raw = path.substring('/product/'.length);
      final productId = Uri.decodeComponent(raw);
      if (productId.isNotEmpty) {
        // Public share URLs: do not wrap in [_AdminAwareCustomerRoute] — signed-in admins
        // on web would otherwise be sent to /admin and never see the product.
        return MaterialPageRoute(
          settings: settings,
          builder: (_) => ProductDetailsPage(productId: productId),
        );
      }
      return MaterialPageRoute(
        builder: (_) => const _RouteErrorPage(
          message: 'Missing product id for product link.',
        ),
      );
    }
    if (path != null && path.startsWith('/video/')) {
      final raw = path.substring('/video/'.length);
      final videoId = Uri.decodeComponent(raw);
      if (videoId.isNotEmpty) {
        return MaterialPageRoute(
          settings: settings,
          builder: (_) => _SharedVideoRoutePage(videoId: videoId),
        );
      }
      return MaterialPageRoute(
        builder: (_) => const _RouteErrorPage(
          message: 'Missing video id for video link.',
        ),
      );
    }
    if (path != null && path.startsWith('/article/')) {
      final raw = path.substring('/article/'.length);
      final articleId = Uri.decodeComponent(raw);
      if (articleId.isNotEmpty) {
        return MaterialPageRoute(
          settings: settings,
          builder: (_) => ArticleDetailPage(articleId: articleId),
        );
      }
      return MaterialPageRoute(
        builder: (_) => const _RouteErrorPage(
          message: 'Missing article id for article link.',
        ),
      );
    }
    if (path != null && path.startsWith('/order/')) {
      final raw = path.substring('/order/'.length);
      final orderId = Uri.decodeComponent(raw);
      if (orderId.isNotEmpty) {
        return MaterialPageRoute(
          settings: settings,
          builder: (_) => OrderInvoiceDeepLinkPage(orderId: orderId),
        );
      }
      return MaterialPageRoute(
        builder: (_) => const _RouteErrorPage(
          message: 'Missing order id for order link.',
        ),
      );
    }
    switch (path) {
      case '/':
      case null:
        return _customerRoute(const MainShell());
      case '/debug/backend':
        if (kDebugMode) {
          return MaterialPageRoute(builder: (_) => const BackendDebugPage());
        }
        return MaterialPageRoute(
          builder: (_) => const _RouteErrorPage(
            message: 'This route is unavailable in release builds.',
          ),
        );
      case '/account-restricted':
        final args = settings.arguments;
        String? message;
        String? blockedReason;
        String? errorCode;
        if (args is Map) {
          message = args['message']?.toString();
          blockedReason = args['blockedReason']?.toString();
          errorCode = args['errorCode']?.toString();
        }
        return MaterialPageRoute(
          builder: (_) => AccountRestrictedPage(
            message: message,
            blockedReason: blockedReason,
            errorCode: errorCode,
          ),
        );
      case '/login':
        final args = settings.arguments;
        final fromLogout = args is Map && args['fromLogout'] == true;
        return MaterialPageRoute(
          builder: (_) => AuthChoicePage(
            fromLogout: fromLogout,
            returnRoute: args is Map ? args['returnRoute']?.toString() : null,
            returnArguments: args is Map && args['returnArguments'] is Map
                ? Map<String, dynamic>.from(args['returnArguments'] as Map)
                : null,
            authReturnArguments: _authReturnArguments(args),
          ),
        );
      case '/login/email':
        return MaterialPageRoute(
          builder: (_) => LoginPage(
            authReturnArguments: _authReturnArguments(settings.arguments),
          ),
        );
      case '/login/phone':
        return MaterialPageRoute(
          builder: (_) => PhoneLoginPage(
            authReturnArguments: _authReturnArguments(settings.arguments),
          ),
        );
      case '/signup':
        return MaterialPageRoute(
          builder: (_) => SignupPage(
            authReturnArguments: _authReturnArguments(settings.arguments),
          ),
        );
      // Email confirmation (PKCE). Supabase establishes session from `code` in the URL (web + App Links).
      case AuthRedirectConfig.webAuthCallbackPath:
      case AuthRedirectConfig.webCallbackPathLegacy:
        return _customerRoute(const EmailConfirmationCallbackPage());
      case AuthRedirectConfig.webAuthPasswordResetPath:
      case AuthRedirectConfig.webPasswordResetPathLegacy:
        return MaterialPageRoute(builder: (_) => const UpdatePasswordPage());
      case '/profile':
        return _authCustomerRoute(const ProfilePage());
      case '/customer-details':
        return _authCustomerRoute(const CustomerDetailsPage());
      case '/search':
        final searchArgs = settings.arguments;
        final initialQuery = searchArgs is String
            ? searchArgs
          : routeQueryParameter(settings.name, 'q') ??
            routeQueryParameter(Uri.base.toString(), 'q');
        return _customerRoute(
          ProductSearchPage(
            initialQuery: initialQuery,
          ),
        );
      case '/catalog':
        return _customerRoute(const CatalogPage());
      case '/books':
        return _customerRoute(
          const CatalogPage(
            title: 'Books',
            category: 'books',
          ),
        );
      case '/more':
        return _customerRoute(const MorePage());
      case '/videos':
        return _customerRoute(const VideosPage());
      case '/articles':
        return _customerRoute(const ArticlesPage());
      case '/music':
        return _customerRoute(const MusicPage());
      case '/wishlist':
        return _customerRoute(const WishlistPage());
      case '/cart':
        return _authCustomerRoute(const CartPage());
      case '/checkout':
        String? buyNowProductId;
        String? buyNowVariantId;
        var buyNowQuantity = 1;
        final checkoutArgs = settings.arguments;
        if (checkoutArgs is String) {
          buyNowProductId = checkoutArgs;
        } else if (checkoutArgs is Map) {
          final id = checkoutArgs['productId'];
          if (id is String && id.isNotEmpty) {
            buyNowProductId = id;
          }
          final vid = checkoutArgs['variantId'];
          if (vid is String && vid.isNotEmpty) {
            buyNowVariantId = vid;
          }
          final q = checkoutArgs['quantity'];
          if (q is int && q > 0) {
            buyNowQuantity = q;
          } else if (q is num && q > 0) {
            buyNowQuantity = q.toInt();
          }
        }
        return _authCustomerRoute(
          CheckoutPage(
            buyNowProductId: buyNowProductId,
            buyNowVariantId: buyNowVariantId,
            buyNowQuantity: buyNowQuantity,
          ),
          loginArguments: <String, dynamic>{
            'returnRoute': '/checkout',
            'returnArguments': checkoutArgs is Map
                ? Map<String, dynamic>.from(checkoutArgs)
                : <String, dynamic>{
                    if (buyNowProductId != null) 'productId': buyNowProductId,
                    if (buyNowVariantId != null) 'variantId': buyNowVariantId,
                    'quantity': buyNowQuantity,
                  },
          },
        );
      case '/orders':
        return _authCustomerRoute(const OrderHistoryPage());
      case '/order-details':
        final args = settings.arguments;
        final orderId = args is Order
            ? args.id
            : args is String
                ? args
                : null;
        if (orderId != null && orderId.isNotEmpty) {
          return MaterialPageRoute(
            builder: (_) => _AdminAwareCustomerRoute(
              child: OrderDetailsPage(orderId: orderId),
            ),
          );
        }
        return MaterialPageRoute(
          builder: (_) => const _RouteErrorPage(
            message: 'Missing order details route arguments.',
          ),
        );
      case '/order-success':
        final args = settings.arguments;
        if (args is Map<String, dynamic>) {
          final orderId = args['orderId'];
          final total = args['total'];
          final currency = args['currency'];
          if (orderId is String && total is num && currency is String) {
            final paymentId = args['razorpayPaymentId'];
            final showPaid = args['showOnlinePaymentConfirmed'] == true;
            return MaterialPageRoute(
              builder: (_) => _AdminAwareCustomerRoute(
                child: OrderSuccessPage(
                  orderId: orderId,
                  total: total.toDouble(),
                  currency: currency,
                  razorpayPaymentId: paymentId is String && paymentId.isNotEmpty
                      ? paymentId
                      : null,
                  showOnlinePaymentConfirmed: showPaid,
                ),
              ),
            );
          }
        }
        return MaterialPageRoute(
          builder: (_) => const _RouteErrorPage(
            message: 'Missing order details for success route.',
          ),
        );
      case '/notifications':
        return _customerRoute(const NotificationsPage());
      case '/catalog/browse':
        final browseArgs = settings.arguments;
        if (browseArgs is Map) {
          final mode = browseArgs['mode']?.toString() ?? 'all';
          switch (mode) {
            case 'home_popular':
              return _customerRoute(
                const CatalogPage(
                  title: 'Popular Products',
                  popularOnly: true,
                ),
              );
            case 'home_recommended':
              return _customerRoute(
                const CatalogPage(
                  title: 'Recommended For You',
                  recommendedOnly: true,
                ),
              );
            case 'home_festival':
              return _customerRoute(
                const CatalogPage(
                  title: 'Festival Specials',
                  festivalSpecialOnly: true,
                ),
              );
            case 'home_new_arrivals':
              return _customerRoute(
                const CatalogPage(title: 'New Arrivals'),
              );
            case 'all':
            default:
              return _customerRoute(const CatalogPage());
          }
        }
        return _customerRoute(const CatalogPage());
      case '/catalog/details':
        final productId = settings.arguments;
        if (productId is String && productId.isNotEmpty) {
          return MaterialPageRoute(
            builder: (_) => _AdminAwareCustomerRoute(
              child: ProductDetailsPage(productId: productId),
            ),
          );
        }
        return MaterialPageRoute(
          builder: (_) => const _RouteErrorPage(
            message: 'Missing product id for details route.',
          ),
        );
      case '/orders/request-return':
        final ra = settings.arguments;
        if (ra is RequestReturnPageArgs) {
          return _authCustomerRoute(RequestReturnPage(args: ra));
        }
        return MaterialPageRoute(
          builder: (_) => const _RouteErrorPage(
            message: 'Missing return request arguments.',
          ),
        );
      case '/reviews/write':
        final args = settings.arguments;
        String? productId;
        String? productTitle;
        if (args is Map) {
          final id = args['productId'];
          final title = args['productTitle'];
          if (id is String && id.isNotEmpty) productId = id;
          if (title is String && title.trim().isNotEmpty) {
            productTitle = title.trim();
          }
        } else if (args is String && args.isNotEmpty) {
          productId = args;
        }
        if (productId != null) {
          return _authCustomerRoute(
            WriteReviewPage(
              productId: productId,
              productTitle: productTitle,
            ),
          );
        }
        return MaterialPageRoute(
          builder: (_) => const _RouteErrorPage(
            message: 'Missing product id for write review route.',
          ),
        );
      case '/admin':
      case '/admin/dashboard':
      case '/admin/products':
      case '/admin/product-qa':
      case '/admin/product-questions':
      case '/admin/product-reviews':
      case '/admin/orders':
      case '/admin/users':
      case '/admin/influencers':
      case '/admin/promotions':
      case '/admin/inventory':
      case '/admin/offline-inventory':
      case '/admin/offline-billing':
      case '/admin/homepage':
      case '/admin/categories':
      case '/admin/notifications':
      case '/admin/document-settings':
      case '/admin/admin-notifications':
      case '/admin/returns':
      case '/admin/videos':
      case '/admin/articles':
      case '/admin/explore-suggestions':
        return _AdminMaterialPageRoute<void>(
          settings: settings,
          builder: (_) =>
              AdminShellPage(currentRoute: settings.name ?? '/admin'),
        );
      case '/admin/orders/details':
        final args = settings.arguments;
        String? orderId;
        var focusShipmentDetails = false;
        if (args is String && args.isNotEmpty) {
          orderId = args;
        } else if (args is Map) {
          final id = args['orderId'];
          if (id is String && id.isNotEmpty) {
            orderId = id;
          }
          focusShipmentDetails = args['focusShipmentDetails'] == true;
        }
        if (orderId != null && orderId.isNotEmpty) {
          return _AdminMaterialPageRoute<void>(
            settings: settings,
            builder: (_) => AdminOrderDetailsPage(
              orderId: orderId!,
              focusShipmentDetails: focusShipmentDetails,
            ),
          );
        }
        return _AdminMaterialPageRoute<void>(
          settings: settings,
          builder: (_) => const _RouteErrorPage(
            message: 'Missing order id for admin order details route.',
          ),
        );
      case '/admin/users/details':
        final userId = settings.arguments;
        if (userId is String && userId.isNotEmpty) {
          return _AdminMaterialPageRoute<void>(
            settings: settings,
            builder: (_) => AdminUserDetailsPage(userId: userId),
          );
        }
        return _AdminMaterialPageRoute<void>(
          settings: settings,
          builder: (_) => const _RouteErrorPage(
            message: 'Missing user id for admin user details route.',
          ),
        );
      default:
        return _customerRoute(const MainShell());
    }
  }
}

Route<dynamic> _customerRoute(Widget child) {
  return MaterialPageRoute(
    builder: (_) => _AdminAwareCustomerRoute(child: child),
  );
}

Map<String, dynamic>? _authReturnArguments(Object? arguments) {
  if (arguments is! Map) return null;
  if (arguments['returnRoute'] == null && arguments['action'] == null) {
    return null;
  }
  return <String, dynamic>{
    if (arguments['returnRoute'] != null)
      'returnRoute': arguments['returnRoute'].toString(),
    if (arguments['returnArguments'] is Map)
      'returnArguments':
          Map<String, dynamic>.from(arguments['returnArguments'] as Map),
    if (arguments['action'] != null) 'action': arguments['action'].toString(),
    if (arguments['actionArguments'] is Map)
      'actionArguments':
          Map<String, dynamic>.from(arguments['actionArguments'] as Map),
  };
}

Route<dynamic> _authCustomerRoute(
  Widget child, {
  Map<String, dynamic>? loginArguments,
}) {
  return MaterialPageRoute(
    builder: (_) => AuthGuard(
      child: _AdminAwareCustomerRoute(child: child, indexable: false),
      loginArguments: loginArguments,
    ),
  );
}

class _AdminAwareCustomerRoute extends StatefulWidget {
  final Widget child;
  final bool indexable;

  const _AdminAwareCustomerRoute({required this.child, this.indexable = true});

  @override
  State<_AdminAwareCustomerRoute> createState() =>
      _AdminAwareCustomerRouteState();
}

class _AdminAwareCustomerRouteState extends State<_AdminAwareCustomerRoute> {
  bool _loading = true;
  bool _isAdmin = false;

  @override
  void initState() {
    super.initState();
    WebSeo.resetToDefault();
    if (!widget.indexable) WebSeo.setRobots('noindex,nofollow');
    _checkRole();
  }

  Future<void> _checkRole() async {
    final client = Supabase.instance.client;
    final user = client.auth.currentUser;
    if (user == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    try {
      final profile = await client
          .from('profiles')
          .select('role')
          .eq('id', user.id)
          .maybeSingle();
      final role = profile?['role']?.toString().toLowerCase().trim();
      _isAdmin = role == 'admin' || role == 'super_admin';
    } catch (_) {
      _isAdmin = false;
    }
    if (!mounted) return;
    setState(() => _loading = false);
    if (_isAdmin) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        Navigator.of(context).pushReplacementNamed('/admin');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }
    if (_isAdmin) {
      return const Scaffold(
        body: SizedBox.shrink(),
      );
    }
    return widget.child;
  }
}

class _RouteErrorPage extends StatelessWidget {
  final String message;

  const _RouteErrorPage({required this.message});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Navigation Error')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Text(message),
        ),
      ),
    );
  }
}

class _SharedVideoRoutePage extends ConsumerWidget {
  final String videoId;

  const _SharedVideoRoutePage({required this.videoId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(videoByIdProvider(videoId));
    return async.when(
      loading: () =>
          const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (e, _) =>
          Scaffold(body: Center(child: Text('Video load failed: $e'))),
      data: (video) {
        if (video == null) {
          return const Scaffold(body: Center(child: Text('Video not found.')));
        }
        return VideoPlayerPage(video: video);
      },
    );
  }
}

class _OrderDeepLinkResolver extends StatefulWidget {
  final String orderId;

  const _OrderDeepLinkResolver({required this.orderId});

  @override
  State<_OrderDeepLinkResolver> createState() => _OrderDeepLinkResolverState();
}

class _OrderDeepLinkResolverState extends State<_OrderDeepLinkResolver> {
  late final Future<bool> _isAdminFuture = _checkIsAdmin();

  Future<bool> _checkIsAdmin() async {
    final client = Supabase.instance.client;
    final user = client.auth.currentUser;
    if (user == null) return false;
    try {
      final profile = await client
          .from('profiles')
          .select('role')
          .eq('id', user.id)
          .maybeSingle();
      final role = profile?['role']?.toString().toLowerCase().trim();
      return role == 'admin' || role == 'super_admin';
    } catch (_) {
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<bool>(
      future: _isAdminFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        final isAdmin = snapshot.data == true;
        if (isAdmin) {
          return AdminOrderDetailsPage(orderId: widget.orderId);
        }
        return OrderDetailsPage(orderId: widget.orderId);
      },
    );
  }
}
