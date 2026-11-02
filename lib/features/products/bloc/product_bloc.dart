import 'dart:developer' as developer;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'product_event.dart';
import 'product_state.dart';
import '../../audit/data/audit_log.dart';
import '../../audit/domain/audit_entry.dart';
import '../repository/product_repository.dart';

class ProductBloc extends Bloc<ProductEvent, ProductState> {
  final ProductRepository repository;
  final AuditLog _audit;
  List<dynamic>? _cachedProducts;

  ProductBloc({required this.repository, AuditLog? audit})
    : _audit = audit ?? MemoryAuditLog(),
      super(ProductInitial()) {
    on<FetchProducts>(_onFetchProducts);
    on<CreateProduct>(_onCreateProduct);
    on<UpdateProduct>(_onUpdateProduct);
    on<DeleteProduct>(_onDeleteProduct);
  }

  void _logError(String operation, dynamic error, StackTrace? stackTrace) {
    developer.log(
      'ERROR in ProductBloc.',
      name: 'ProductBloc',
      error: error.toString(),
      stackTrace: stackTrace,
    );
  }

  Future<void> _onFetchProducts(
    FetchProducts event,
    Emitter<ProductState> emit,
  ) async {
    if (_cachedProducts != null &&
        event.searchTerm == null &&
        !event.forceRefresh) {
      emit(ProductLoaded(_cachedProducts!));
      return;
    }

    emit(ProductLoading());
    try {
      final products = await repository.getProducts(
        page: event.page,
        perPage: event.perPage,
        searchTerm: event.searchTerm,
      );
      _cachedProducts = products;
      emit(ProductLoaded(products));
    } catch (e, stackTrace) {
      _logError('_onFetchProducts', e, stackTrace);
      emit(
        ProductError(
          'Unable to load products. Please check your connection and try again.',
        ),
      );
    }
  }

  Future<void> _onCreateProduct(
    CreateProduct event,
    Emitter<ProductState> emit,
  ) async {
    emit(ProductLoading());

    developer.log(
      '=== CREATE PRODUCT === Images: ${event.images.length}',
      name: 'ProductBloc',
    );

    try {
      // Build product data
      final productData = Map<String, dynamic>.from(event.data);

      // Upload images if any and get their URLs
      if (event.images.isNotEmpty) {
        developer.log(
          'Uploading ${event.images.length} images...',
          name: 'ProductBloc',
        );

        final imageUrls = await repository.uploadImages(event.images);

        developer.log(
          'Got ${imageUrls.length} image URLs',
          name: 'ProductBloc',
        );

        // Add images to product data using src URLs (RECOMMENDED approach)
        if (imageUrls.isNotEmpty) {
          productData['images'] = imageUrls.map((url) => {'src': url}).toList();
        }
      }

      developer.log(
        'Creating product with images: ${productData['images']}',
        name: 'ProductBloc',
      );

      final created = await repository.createProduct(productData);
      final name = (productData['name'] ?? created['name'] ?? '').toString();
      _audit.record(
        AuditEvent.product(
          action: 'created',
          id: created['id']?.toString(),
          name: name,
          summary: 'Created product $name',
          details: {'fields': productData.keys.toList()},
        ),
      );
      emit(ProductOperationSuccess('Product created successfully.'));
      add(const FetchProducts());
    } catch (e, stackTrace) {
      _logError('_onCreateProduct', e, stackTrace);

      String userMessage = 'Failed to create product. Please try again.';
      final errorStr = e.toString().toLowerCase();

      if (errorStr.contains('socket') || errorStr.contains('connection')) {
        userMessage =
            'Cannot connect to server. Please check your internet connection.';
      } else if (errorStr.contains('unauthorized') ||
          errorStr.contains('401')) {
        userMessage =
            'Authentication failed. Please check your API credentials.';
      } else if (errorStr.contains('not found') || errorStr.contains('404')) {
        userMessage = 'Server not found. Please verify your WooCommerce URL.';
      } else if (errorStr.contains('timeout')) {
        userMessage = 'Request timed out. Please try again.';
      }

      emit(ProductError(userMessage));
    }
  }

  Future<void> _onUpdateProduct(
    UpdateProduct event,
    Emitter<ProductState> emit,
  ) async {
    emit(ProductLoading());
    try {
      final productData = Map<String, dynamic>.from(event.data);

      // This handler used to ignore newImages and keptImages entirely, so an
      // edit reported success while photo changes were silently dropped.
      //
      // WooCommerce treats `images` as the complete list — whatever is sent
      // replaces what the product had. So it is sent only when the images
      // actually changed, and then it must include the ones being kept.
      // newImages is checked too, so a caller that forgets imagesChanged can't
      // reintroduce the original bug.
      if (event.imagesChanged || event.newImages.isNotEmpty) {
        final uploaded =
            event.newImages.isEmpty
                ? const <String>[]
                : await repository.uploadImages(event.newImages);

        // The upload skips files it can't read and any non-201 response, so it
        // can return fewer URLs than it was given. Saving anyway would drop
        // photos the admin believes they added — refuse instead.
        if (uploaded.length < event.newImages.length) {
          final failed = event.newImages.length - uploaded.length;
          emit(
            ProductError(
              '$failed image${failed == 1 ? '' : 's'} failed to upload, so '
              'nothing was saved. Please try again.',
            ),
          );
          return;
        }

        productData['images'] = [
          ...event.keptImages,
          // Same shape the create path uses for freshly uploaded media.
          ...uploaded.map((url) => {'src': url}),
        ];
      }

      final updated = await repository.updateProduct(event.id, productData);
      final name = (productData['name'] ?? updated['name'] ?? '').toString();
      _audit.record(
        AuditEvent.product(
          action: 'updated',
          id: '${event.id}',
          name: name,
          summary:
              name.isEmpty
                  ? 'Edited product #${event.id}'
                  : 'Edited product $name',
          details: {'fields': productData.keys.toList()},
        ),
      );
      emit(ProductOperationSuccess('Product updated successfully.'));
      add(const FetchProducts());
    } catch (e, stackTrace) {
      _logError('_onUpdateProduct', e, stackTrace);
      emit(ProductError('Failed to update product. Please try again.'));
    }
  }

  Future<void> _onDeleteProduct(
    DeleteProduct event,
    Emitter<ProductState> emit,
  ) async {
    emit(ProductLoading());
    try {
      await repository.deleteProduct(event.id);
      final name = event.name ?? '';
      _audit.record(
        AuditEvent.product(
          action: 'deleted',
          id: '${event.id}',
          name: name,
          summary:
              name.isEmpty
                  ? 'Deleted product #${event.id}'
                  : 'Deleted product $name',
        ),
      );
      emit(ProductOperationSuccess('Product deleted successfully.'));
      add(const FetchProducts());
    } catch (e, stackTrace) {
      _logError('_onDeleteProduct', e, stackTrace);
      emit(ProductError('Failed to delete product. Please try again.'));
    }
  }
}
