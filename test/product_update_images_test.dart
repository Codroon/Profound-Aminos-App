import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:woo_management_app/features/products/bloc/product_bloc.dart';
import 'package:woo_management_app/features/products/bloc/product_event.dart';
import 'package:woo_management_app/features/products/bloc/product_state.dart';
import 'package:woo_management_app/features/products/repository/product_repository.dart';

/// Records what the bloc sends, instead of talking to WooCommerce.
class _FakeRepo implements ProductRepository {
  Map<String, dynamic>? updatedWith;
  List<File>? uploaded;
  List<String> uploadReturns = [];

  @override
  Future<Map<String, dynamic>> updateProduct(
    int id,
    Map<String, dynamic> data,
  ) async {
    updatedWith = data;
    return {'id': id};
  }

  @override
  Future<List<String>> uploadImages(List<File> images) async {
    uploaded = images;
    return uploadReturns;
  }

  @override
  Future<List<dynamic>> getProducts({
    required int page,
    required int perPage,
    String? searchTerm,
  }) async => [];

  @override
  Future<Map<String, dynamic>> createProduct(Map<String, dynamic> data) async =>
      {};

  @override
  Future<void> deleteProduct(int id) async {}

  @override
  Future<void> clearProductsCache() async {}
}

/// Dispatches [event] and waits for the bloc to finish with it.
Future<ProductState> _settle(ProductBloc bloc, ProductEvent event) {
  final done = bloc.stream.firstWhere(
    (s) => s is ProductOperationSuccess || s is ProductError,
  );
  bloc.add(event);
  return done;
}

/// Editing a product used to report success while silently dropping every
/// image change. These pin the replacement behaviour, which writes to the live
/// store — so the edge cases matter.
void main() {
  late _FakeRepo repo;
  late ProductBloc bloc;
  const base = {'name': 'GLP/GIP-Tz'};

  setUp(() {
    repo = _FakeRepo();
    bloc = ProductBloc(repository: repo);
  });

  tearDown(() => bloc.close());

  test('untouched images: the images field is left out entirely', () async {
    await _settle(
      bloc,
      const UpdateProduct(
        1,
        base,
        keptImages: [
          {'id': 10},
        ],
      ),
    );
    expect(
      repo.updatedWith,
      isNot(contains('images')),
      reason: 'sending it would rewrite the gallery for no reason',
    );
    expect(repo.uploaded, isNull);
  });

  test('removing an image sends the survivors by media id', () async {
    await _settle(
      bloc,
      const UpdateProduct(
        1,
        base,
        keptImages: [
          {'id': 10},
        ],
        imagesChanged: true,
      ),
    );
    expect(repo.updatedWith!['images'], [
      {'id': 10},
    ]);
    expect(repo.uploaded, isNull, reason: 'nothing new to upload');
  });

  test(
    'adding an image uploads it and appends it after the kept ones',
    () async {
      repo.uploadReturns = ['https://store/new.jpg'];
      await _settle(
        bloc,
        UpdateProduct(
          1,
          base,
          newImages: [File('new.jpg')],
          keptImages: const [
            {'id': 10},
            {'id': 11},
          ],
          imagesChanged: true,
        ),
      );
      expect(repo.updatedWith!['images'], [
        {'id': 10},
        {'id': 11},
        {'src': 'https://store/new.jpg'},
      ]);
    },
  );

  test(
    'removing every image sends an empty list, which clears the gallery',
    () async {
      await _settle(bloc, const UpdateProduct(1, base, imagesChanged: true));
      expect(repo.updatedWith!['images'], isEmpty);
      expect(repo.updatedWith!.containsKey('images'), isTrue);
    },
  );

  test('a partial upload failure saves nothing', () async {
    repo.uploadReturns = ['https://store/a.jpg']; // 1 of 2 made it
    final end = await _settle(
      bloc,
      UpdateProduct(
        1,
        base,
        newImages: [File('a.jpg'), File('b.jpg')],
        imagesChanged: true,
      ),
    );
    expect(end, isA<ProductError>());
    expect((end as ProductError).message, contains('1 image failed'));
    expect(
      repo.updatedWith,
      isNull,
      reason: 'the admin would lose a photo they believe they added',
    );
  });

  test(
    'new images are uploaded even if the caller forgets imagesChanged',
    () async {
      repo.uploadReturns = ['https://store/new.jpg'];
      await _settle(bloc, UpdateProduct(1, base, newImages: [File('new.jpg')]));
      expect(repo.uploaded, hasLength(1));
      expect(repo.updatedWith!['images'], [
        {'src': 'https://store/new.jpg'},
      ]);
    },
  );

  test(
    'a legacy-cached image without a media id falls back to its URL',
    () async {
      await _settle(
        bloc,
        const UpdateProduct(
          1,
          base,
          keptImages: [
            {'id': 10},
            {'src': 'https://store/legacy.jpg'},
          ],
          imagesChanged: true,
        ),
      );
      expect(repo.updatedWith!['images'], [
        {'id': 10},
        {'src': 'https://store/legacy.jpg'},
      ]);
    },
  );
}
