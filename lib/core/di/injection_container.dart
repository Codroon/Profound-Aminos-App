import 'package:get_it/get_it.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:woo_management_app/core/network/network_info.dart';
import 'package:woo_management_app/core/services/crediential_storage_service.dart';
import 'package:woo_management_app/core/services/wordpress_service.dart';
import 'package:woo_management_app/core/storage/cache_manager.dart';
import 'package:woo_management_app/core/storage/local_storage.dart';
import 'package:woo_management_app/features/analytics/bloc/analytics_bloc.dart';
import 'package:woo_management_app/features/analytics/repository/analytics_repository.dart';
import 'package:woo_management_app/features/products/bloc/product_bloc.dart';
import 'package:woo_management_app/features/products/bloc/product_performance/product_performance_bloc.dart';
import 'package:woo_management_app/features/products/repository/product_repository.dart';
import 'package:woo_management_app/features/shipping/bloc/shipping_bloc.dart';
import 'package:woo_management_app/features/support/bloc/support_overview_cubit.dart';
import 'package:woo_management_app/features/support/data/reply_identity_store.dart';
import 'package:woo_management_app/features/support/data/richpanel_api_client.dart';
import 'package:woo_management_app/features/support/data/richpanel_repository.dart';
import 'package:woo_management_app/features/support/data/macro_repository.dart';
import 'package:woo_management_app/features/support/data/mention_notifier.dart';
import 'package:woo_management_app/features/support/data/ticket_repository.dart';
import 'package:woo_management_app/features/notifications/bloc/notifications_bloc.dart';
import 'package:woo_management_app/features/notifications/repository/notification_repository.dart';
import 'package:woo_management_app/features/onboarding/data/tour_store.dart';
import 'package:woo_management_app/features/store/data/store_notice_repository.dart';
import 'package:woo_management_app/features/orders/data/order_repository.dart';
import 'package:woo_management_app/features/audit/data/audit_log.dart';
import 'package:woo_management_app/features/store/data/woo_api_client.dart';

final sl = GetIt.instance;

Future<void> init() async {
  // External
  final sharedPreferences = await SharedPreferences.getInstance();
  sl.registerLazySingleton(() => sharedPreferences);

  // Core
  sl.registerLazySingleton<NetworkInfo>(() => NetworkInfoImpl());
  sl.registerLazySingleton<CacheManager>(() => CacheManager(sl()));
  sl.registerLazySingleton<LocalStorage>(() => LocalStorageImpl(sl()));

  // Credential services — registered only, never called during init
  sl.registerLazySingleton<CredentialStorageService>(
    () => CredentialStorageService(),
  );

  // Services
  sl.registerLazySingleton<WordpressService>(() => WordpressService());
  // Who changed what, from every write in the app.
  sl.registerLazySingleton<AuditLog>(() => FirestoreAuditLog());
  sl.registerLazySingleton<NotificationRepository>(
    () => NotificationRepository(),
  );

  // Repositories
  sl.registerLazySingleton<AnalyticsRepository>(
    () => AnalyticsRepositoryImpl(networkInfo: sl(), cacheManager: sl()),
  );
  sl.registerLazySingleton<ProductRepository>(
    () => ProductRepositoryImpl(networkInfo: sl(), cacheManager: sl()),
  );
  // Richpanel. The client takes a key *provider* rather than
  // a key, so rotating the credential takes effect without re-registering the
  // singleton — the unregister/re-register dance the Gorgias layer used meant
  // consumers could hold a stale instance forever.
  sl.registerLazySingleton<RichpanelApiClient>(
    () => RichpanelApiClient(
      keyProvider: () => CredentialStorageService().getRichpanelKey(),
    ),
  );
  sl.registerLazySingleton<SupportDirectoryRepository>(
    () => RichpanelDirectoryRepository(sl<RichpanelApiClient>()),
  );
  sl.registerLazySingleton<SupportTicketRepository>(
    () => RichpanelTicketRepository(sl<RichpanelApiClient>()),
  );
  sl.registerLazySingleton<MacroRepository>(() => FirestoreMacroRepository());
  sl.registerLazySingleton<MentionNotifier>(() => FirestoreMentionNotifier());
  sl.registerLazySingleton<ReplyIdentityStore>(() => ReplyIdentityStore(sl()));
  sl.registerLazySingleton<TourStore>(() => TourStore(sl()));

  // WooCommerce REST with the store keys, Basic auth over HTTPS; credentials
  // are read per request so a change in Settings applies at once.
  sl.registerLazySingleton<WooApiClient>(
    () => WooApiClient(
      credentials: () async {
        final c = await sl<CredentialStorageService>().getCredentials();
        return (
          baseUrl: c['wooUrl'] ?? '',
          key: c['wooKey'] ?? '',
          secret: c['wooSecret'] ?? '',
        );
      },
    ),
  );
  // WordPress core and the site's own `pa/v1` endpoints sit behind the
  // application password rather than the WooCommerce keys.
  WooApiClient siteClient(String namespace) => WooApiClient(
    namespace: namespace,
    credentials: () async {
      final c = await sl<CredentialStorageService>().getCredentials();
      return (
        baseUrl: c['wooUrl'] ?? '',
        key: c['wpUser'] ?? '',
        secret: c['wpPass'] ?? '',
      );
    },
  );
  sl.registerLazySingleton<OrderRepository>(
    () => WooOrderRepository(
      sl<WooApiClient>(),
      site: siteClient('/wp-json/pa/v1'),
    ),
  );
  // The store notice lives in WordPress core settings, behind the
  // application password rather than the WooCommerce keys.
  sl.registerLazySingleton<StoreNoticeRepository>(
    () => WpStoreNoticeRepository(siteClient('/wp-json/wp/v2')),
  );
  // One overview for the dashboard card and the Support tab's header, so the
  // two never show different numbers and one fetch serves both.
  sl.registerLazySingleton<SupportOverviewCubit>(
    () => SupportOverviewCubit(sl<SupportTicketRepository>()),
  );

  // BLoCs
  sl.registerFactory(() => AnalyticsBloc(repository: sl()));
  sl.registerFactory(() => ProductBloc(repository: sl(), audit: sl()));
  sl.registerFactory(() => ProductPerformanceBloc(repository: sl()));
  // The dashboard's shipping overview, provided once by the app shell. The
  // Shipping tab builds its own instance on purpose (see bottom_nav_page): the
  // two show different date windows and must not share state. The dashboard's
  // intermittent 0/0/0 was a timezone race fixed in HomePage, not something
  // sharing a bloc cures.
  sl.registerLazySingleton(() => ShippingBloc());
  sl.registerLazySingleton(() => NotificationsBloc(sl()));
}
